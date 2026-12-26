import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:strength_guru_core/sync/client.dart';
import 'package:strength_guru_core/sync/protocol.dart';

import '../models/workout_route.dart';
import '../platform/account_browser.dart';
import '../platform/lifecycle.dart';
import '../platform/workout_location.dart';
import 'api.dart';

const _sessionKey = 'strength-guru-account-session';
const _logoutKey = 'strength-guru-logout-pending';

class _VerifiedSession {
  _VerifiedSession(this.session, this.verifiedAt) {
    final serverExpiry = DateTime.parse(session['expiresAt'] as String);
    final offlineExpiry = verifiedAt.add(const Duration(days: 7));
    deadline = serverExpiry.isBefore(offlineExpiry)
        ? serverExpiry
        : offlineExpiry;
    if (id.isEmpty) throw const FormatException('Missing account ID.');
  }

  final Map<String, dynamic> session;
  final DateTime verifiedAt;
  late final DateTime deadline;

  String get id => session['accountId'] as String;
  bool get valid => DateTime.now().isBefore(deadline);

  String encode() => jsonEncode({
    'session': session,
    'verifiedAt': verifiedAt.millisecondsSinceEpoch,
  });

  static _VerifiedSession? decode(String? value) {
    if (value == null) return null;
    try {
      final data = jsonDecode(value) as Map<String, dynamic>;
      return _VerifiedSession(
        data['session'] as Map<String, dynamic>,
        DateTime.fromMillisecondsSinceEpoch(data['verifiedAt'] as int),
      );
    } catch (_) {
      return null;
    }
  }
}

class AccountConnection {
  AccountConnection._(this._session, this.invalidate) {
    api = ApiClient(
      apiOrigin,
      accountId: id,
      assertActive: () {
        if (!_closed && !_session.valid) invalidate();
        if (_closed) throw StateError('Sign in to Strength Guru.');
      },
      onSessionInvalidated: invalidate,
    );
  }

  _VerifiedSession _session;
  late final ApiClient api;
  final VoidCallback invalidate;
  bool _closed = false;

  String get id => _session.id;
  bool get isOwner => _session.session['owner'] == true;

  void _close() {
    _closed = true;
    api.close();
  }
}

class AccountSession extends ChangeNotifier {
  AccountSession({
    ApiClient? auth,
    AccountBrowser Function(void Function({String? signedOut}) changed)
        openBrowser =
        AccountBrowser.new,
    Uri? entry,
  }) : _auth = auth ?? ApiClient(apiOrigin),
       _entry = entry ?? workoutLocation() {
    _browser = openBrowser(_crossTabChange);
    error = switch (_entry.queryParameters['authError']) {
      'invitation_required' =>
        'An invitation is required to create an account.',
      'invalid_invitation' =>
        'This invitation has expired or has already been used.',
      final String _ => 'Sign-in failed. Please try again.',
      null => null,
    };
    _stopConnectivity = watchOnlineOrVisible(() => unawaited(refresh()));
    _periodic = Timer.periodic(const Duration(seconds: 15), (_) {
      _retried = false;
      if (!appHidden()) unawaited(refresh());
    });
    _logoutAccount = _browser.read(_logoutKey);
    if (_logoutAccount != null) {
      checking = false;
      unawaited(signOut());
    } else {
      _openStoredSession();
      unawaited(refresh());
    }
  }

  final ApiClient _auth;
  final Uri _entry;
  late final AccountBrowser _browser;
  late final void Function() _stopConnectivity;
  late final Timer _periodic;
  Timer? _expiry;
  int _version = 0;
  bool _refreshing = false;
  bool _signingOut = false;
  bool _disposed = false;
  bool _retried = false;
  String? _logoutAccount;
  AccountConnection? connection;
  bool checking = true;
  bool busy = false;
  String? error;
  bool get logoutPending => _logoutAccount != null;
  bool get isInvitation => _entry.path == '/invite';

  String? get inviteToken {
    if (!isInvitation) return null;
    final fragment = _entry.fragment;
    final token = fragment.startsWith('token=')
        ? Uri.tryParse('?$fragment')?.queryParameters['token']
        : fragment;
    return token == null || token.isEmpty ? null : token;
  }

  void openTraining() => _browser.navigate('/');

  void _openStoredSession() {
    if (isInvitation || error != null) return;
    final stored = _VerifiedSession.decode(_browser.read(_sessionKey));
    if (stored == null || !stored.valid) return;
    _useSession(stored);
    checking = false;
  }

  Future<void> refresh() async {
    if (_disposed || _refreshing || _signingOut || logoutPending) return;
    _refreshing = true;
    final check = _version;
    final cachedBeforeRequest = _browser.read(_sessionKey);
    try {
      final data = await _auth.json('GET', 'auth/session');
      if (check != _version || _browser.read(_logoutKey) != null) return;
      final session = _VerifiedSession(data, DateTime.now());
      if (!session.valid) {
        _invalidate();
        return;
      }
      // A newer tab may have replaced the account while this request was open.
      final latest = _browser.read(_sessionKey);
      if (latest != cachedBeforeRequest &&
          _VerifiedSession.decode(latest)?.id != session.id) {
        _crossTabChange();
        return;
      }
      _browser.write(_sessionKey, session.encode());
      _useSession(session);
    } on ProtocolException catch (failure) {
      if (check != _version) return;
      if (failure.status == 401) {
        final before = _VerifiedSession.decode(cachedBeforeRequest)?.id;
        final latest = _VerifiedSession.decode(_browser.read(_sessionKey))?.id;
        if (latest != null && latest != before) {
          _crossTabChange();
        } else {
          _invalidate(before);
        }
      } else if (connection == null) {
        error = failure.message;
      }
    } catch (failure) {
      if (check != _version) return;
      if (failure is http.ClientException || failure is TimeoutException) {
        final session = _VerifiedSession.decode(_browser.read(_sessionKey));
        if (session != null && session.valid) _useSession(session);
      } else if (connection == null) {
        error = 'Could not verify your session.';
      }
    } finally {
      _refreshing = false;
      if (!_disposed) {
        if (check == _version) {
          checking = false;
          notifyListeners();
        } else if (checking) {
          unawaited(refresh());
        }
      }
    }
  }

  void _useSession(_VerifiedSession session) {
    if (connection?.id != session.id) {
      _closeAccount();
      late final AccountConnection next;
      next = AccountConnection._(session, () {
        if (connection != next) return;
        _invalidate();
        _retryOnce();
      });
      connection = next;
    }
    connection!._session = session;
    error = null;
    _expiry?.cancel();
    _expiry = Timer(session.deadline.difference(DateTime.now()), () {
      _invalidate();
      unawaited(refresh());
    });
  }

  void _retryOnce() {
    if (_retried || _disposed || logoutPending) return;
    _retried = true;
    checking = true;
    notifyListeners();
    unawaited(refresh());
  }

  void _closeAccount() {
    _expiry?.cancel();
    connection?._close();
    connection = null;
  }

  void _invalidate([String? id]) {
    final cached = _VerifiedSession.decode(_browser.read(_sessionKey));
    id ??= connection?.id ?? cached?.id;
    _version++;
    _closeAccount();
    if (cached == null || id == null || cached.id == id) {
      _browser.write(_sessionKey, null);
      if (id != null) _browser.notifySignOut(id);
    }
    checking = false;
    notifyListeners();
  }

  void _crossTabChange({String? signedOut}) {
    final cached = _VerifiedSession.decode(_browser.read(_sessionKey));
    final id = connection?.id;
    _logoutAccount =
        _browser.read(_logoutKey) ?? (_signingOut ? _logoutAccount : null);
    final signedOutCurrent = signedOut != null && signedOut == id;
    if (!logoutPending && !signedOutCurrent && cached?.id == id) {
      if (cached != null && cached.valid) _useSession(cached);
      if (id == null) notifyListeners();
      return;
    }
    _version++;
    _closeAccount();
    checking = !logoutPending && !signedOutCurrent && cached?.valid == true;
    notifyListeners();
    if (checking) unawaited(refresh());
  }

  Future<void> signIn() async {
    final invite = inviteToken;
    if (busy || logoutPending || (isInvitation && invite == null)) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      final current = workoutLocation();
      final url = restoredWorkoutLocation()
          ? WorkoutRoute(current).reopenDestination ?? current
          : current;
      final returnTo = kIsWeb && !isInvitation
          ? url.path +
                (url.hasQuery && !url.queryParameters.containsKey('authError')
                    ? '?${url.query}'
                    : '')
          : '/';
      final result = await _auth.json(
        'POST',
        'auth/login',
        body: {'returnTo': returnTo, 'invite': ?invite},
      );
      if (!_disposed) _browser.navigate(result['authorizationUrl'] as String);
    } catch (_) {
      if (_disposed) return;
      error = 'Could not start sign-in. Try again.';
      busy = false;
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    final id = connection?.id ?? _logoutAccount;
    if (id == null || _signingOut) return;
    _signingOut = true;
    busy = true;
    error = null;
    _logoutAccount = id;
    _browser.write(_logoutKey, id);
    _invalidate(id);
    final api = ApiClient(apiOrigin, accountId: id);
    try {
      await api.json('POST', 'auth/logout', body: {});
      _finishLogout(id);
    } on ProtocolException catch (failure) {
      if (failure.status == 401 || failure.code == 'account_changed') {
        _finishLogout(id);
      } else {
        error = 'Could not sign out on the server. Reconnect and retry.';
      }
    } catch (_) {
      error = 'Could not sign out on the server. Reconnect and retry.';
    } finally {
      api.close();
      busy = false;
      _signingOut = false;
      if (!_disposed) notifyListeners();
    }
  }

  void _finishLogout(String id) {
    if (_browser.read(_logoutKey) == id) _browser.write(_logoutKey, null);
    _logoutAccount = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _version++;
    _periodic.cancel();
    _stopConnectivity();
    _closeAccount();
    _auth.close();
    _browser.dispose();
    super.dispose();
  }
}
