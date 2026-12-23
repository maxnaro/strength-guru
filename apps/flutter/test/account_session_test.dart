import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:strength_guru/platform/account_browser.dart';
import 'package:strength_guru/services/account_session.dart';
import 'package:strength_guru_core/sync/client.dart';

const sessionKey = 'strength-guru-account-session';
const logoutKey = 'strength-guru-logout-pending';

class MemoryBrowser implements AccountBrowser {
  final values = <String, String>{};
  final signedOut = <String>[];

  @override
  String? read(String key) => values[key];

  @override
  void write(String key, String? value) {
    value == null ? values.remove(key) : values[key] = value;
  }

  @override
  void notifySignOut(String id) => signedOut.add(id);

  @override
  void applyTheme(String mode) {}

  @override
  void navigate(String url) {}

  @override
  void dispose() {}
}

Map<String, Object> account(String id) => {
  'accountId': id,
  'owner': false,
  'expiresAt': DateTime.now().add(const Duration(days: 30)).toIso8601String(),
};

void main() {
  late MemoryBrowser browser;
  late Completer<http.Response> answer;

  setUp(() {
    browser = MemoryBrowser();
    answer = Completer();
  });

  void store(String id, {Duration age = Duration.zero}) {
    browser.values[sessionKey] = jsonEncode({
      'session': account(id),
      'verifiedAt': DateTime.now().subtract(age).millisecondsSinceEpoch,
    });
  }

  AccountSession open({String entry = '/'}) {
    final session = AccountSession(
      auth: ApiClient(
        Uri.parse('http://strength.test'),
        client: MockClient((_) => answer.future),
      ),
      openBrowser: (_) => browser,
      entry: Uri.parse(entry),
    );
    addTearDown(session.dispose);
    return session;
  }

  Future<void> respond(int status, Object body) {
    answer.complete(http.Response(jsonEncode(body), status));
    return pumpEventQueue();
  }

  test('opens a stored session before the server answers', () {
    store('first');
    final session = open();
    expect(session.connection?.id, 'first');
    expect(session.checking, isFalse);
  });

  test('waits for the server when the stored session has expired', () {
    store('first', age: const Duration(days: 8));
    final session = open();
    expect(session.connection, isNull);
    expect(session.checking, isTrue);
  });

  test('does not open a stored session while sign-out is pending', () async {
    store('first');
    browser.values[logoutKey] = 'first';
    final session = open();
    expect(session.connection, isNull);
    await pumpEventQueue();
    expect(session.connection, isNull);
  });

  test('waits for the server on an invitation', () {
    store('first');
    final session = open(entry: '/invite#token');
    expect(session.connection, isNull);
    expect(session.checking, isTrue);
  });

  test('keeps the sign-in error of a failed sign-in', () async {
    store('first');
    final session = open(entry: '/?authError=invalid_invitation');
    expect(session.connection, isNull);
    expect(session.checking, isTrue);
    await respond(401, {'code': 'unauthorized'});
    expect(session.error, contains('invitation has expired'));
  });

  test('closes the account when the server rejects the session', () async {
    store('first');
    final session = open();
    await respond(401, {'code': 'unauthorized'});
    expect(session.connection, isNull);
    expect(session.checking, isFalse);
    expect(browser.values[sessionKey], isNull);
    expect(browser.signedOut, ['first']);
  });

  test('replaces the account when the server names another one', () async {
    store('first');
    final session = open();
    final stored = session.connection;
    await respond(200, account('second'));
    expect(session.connection, isNot(same(stored)));
    expect(session.connection?.id, 'second');
  });

  test('keeps the connection when the server confirms the account', () async {
    store('first');
    final session = open();
    final stored = session.connection;
    await respond(200, account('first'));
    expect(session.connection, same(stored));
  });

  test('stays open when the server fails', () async {
    store('first');
    final session = open();
    final stored = session.connection;
    await respond(500, {'code': 'server_error'});
    expect(session.connection, same(stored));
    expect(session.error, isNull);
  });

  test('stays open when the server times out', () async {
    store('first');
    final session = open();
    final stored = session.connection;
    await pumpEventQueue();
    answer.completeError(TimeoutException('stalled'));
    await pumpEventQueue();
    expect(session.connection, same(stored));
  });
}
