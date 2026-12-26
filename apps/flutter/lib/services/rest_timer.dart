import 'dart:async';
import 'dart:math' show max;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../platform/rest_presence.dart';
import '../providers.dart';
import 'api.dart';
import 'app_visibility.dart';
import 'rest_settings.dart';
import 'rest_timer_native.dart'
    if (dart.library.js_interop) 'rest_timer_web.dart';

@immutable
class RestTimer {
  const RestTimer({
    required this.day,
    required this.endsAt,
    required this.totalSeconds,
  });

  final DayKey day;
  final DateTime endsAt;
  final int totalSeconds;

  static RestTimer? fromJson(Object? stored) => switch (stored) {
    {
      'mesoId': final String mesoId,
      'weekIdx': final int weekIdx,
      'dayIdx': final int dayIdx,
      'endsAt': final int endsAt,
      'totalSeconds': final int totalSeconds,
    }
        when totalSeconds > 0 =>
      RestTimer(
        day: DayKey(mesoId, weekIdx, dayIdx),
        endsAt: DateTime.fromMillisecondsSinceEpoch(endsAt),
        totalSeconds: totalSeconds,
      ),
    _ => null,
  };

  Map<String, Object> toJson() => {
    'mesoId': day.mesoId,
    'weekIdx': day.weekIdx,
    'dayIdx': day.dayIdx,
    'endsAt': endsAt.millisecondsSinceEpoch,
    'totalSeconds': totalSeconds,
  };

  int secondsLeft(DateTime now) =>
      max(0, (endsAt.difference(now).inMilliseconds / 1000).ceil());

  bool isRunning(DateTime now) {
    final left = secondsLeft(now);
    return left > 0 && left <= totalSeconds;
  }

  bool isSameRest(RestTimer? other) =>
      other != null &&
      day == other.day &&
      endsAt.millisecondsSinceEpoch == other.endsAt.millisecondsSinceEpoch;

  Duration untilNextSecond(DateTime now) =>
      endsAt.difference(now) - Duration(seconds: secondsLeft(now) - 1);
}

class RestTimerStore {
  const RestTimerStore({required this.readValue, required this.writeValue});

  final Future<Object?> Function() readValue;
  final Future<void> Function(Object?) writeValue;

  Future<RestTimer?> read() async => RestTimer.fromJson(await readValue());

  Future<void> write(RestTimer? timer) => writeValue(timer?.toJson());
}

final restTimerStoreProvider = Provider<RestTimerStore>((ref) {
  final sync = ref.watch(syncClientProvider);
  if (sync != null) {
    const key = 'rest-timer';
    return RestTimerStore(
      readValue: () => sync.readDraft(key),
      writeValue: (value) => sync.writeDraft(key, value),
    );
  }

  return localRestTimerStore(ref.watch(accountIdProvider));
});

const _storageLimit = Duration(seconds: 2);
const _soundLimit = Duration(seconds: 2);

final restClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

class RestTimerController extends AsyncNotifier<RestTimer?> {
  Timer? _nextSecond;
  bool _changedWhileLoading = false;
  int _restsStarted = 0;
  Future<void> _lastWrite = Future.value();

  int get restsStarted => _restsStarted;

  DateTime get _now => ref.read(restClockProvider)();

  @override
  Future<RestTimer?> build() async {
    _changedWhileLoading = false;
    ref.onDispose(() => _nextSecond?.cancel());
    ref.listen(appVisibleProvider, (_, visible) {
      if (visible) _dropMissedRest();
    });
    final stored = await _readStored();
    if (!ref.mounted) return null;
    if (_changedWhileLoading) return state.value;
    if (stored == null || !stored.isRunning(_now)) return null;
    _countDown(stored);
    return stored;
  }

  Future<void> start(DayKey day, int seconds) {
    _restsStarted++;
    return _replace(
      RestTimer(
        day: day,
        endsAt: _now.add(Duration(seconds: seconds)),
        totalSeconds: seconds,
      ),
    );
  }

  Future<void> clear() => _replace(null);

  Future<void> _replace(RestTimer? timer) {
    _show(timer);
    return _queueWrite((store) => store.write(timer));
  }

  void _dropMissedRest() {
    final timer = state.value;
    if (timer != null && timer.secondsLeft(_now) == 0) {
      unawaited(_expire(timer));
    }
  }

  void _finish(RestTimer timer) {
    final onTime = _now.difference(timer.endsAt) < _soundLimit;
    if (onTime && ref.read(appVisibleProvider)) {
      ref.read(restEndSoundProvider)?.playEnd();
    }
    unawaited(_expire(timer));
  }

  Future<void> _expire(RestTimer timer) {
    _show(null);
    return _queueWrite((store) async {
      if (timer.isSameRest(await store.read())) await store.write(null);
    });
  }

  void _show(RestTimer? timer) {
    _changedWhileLoading = true;
    if (timer == null) ref.read(quietRestPresenceProvider).stopSound();
    state = AsyncData(timer);
    _countDown(timer);
  }

  void _countDown(RestTimer? timer) {
    _nextSecond?.cancel();
    if (timer == null) return;
    _nextSecond = Timer(timer.untilNextSecond(_now), () {
      if (timer.secondsLeft(_now) == 0) {
        _finish(timer);
      } else {
        ref.notifyListeners();
        _countDown(timer);
      }
    });
  }

  Future<RestTimer?> _readStored() async {
    try {
      return await ref.watch(restTimerStoreProvider).read();
    } catch (_) {
      return null;
    }
  }

  Future<void> _queueWrite(Future<void> Function(RestTimerStore) write) =>
      _lastWrite = _writeAfter(_lastWrite, write);

  Future<void> _writeAfter(
    Future<void> previous,
    Future<void> Function(RestTimerStore) write,
  ) async {
    try {
      final store = ref.read(restTimerStoreProvider);
      await previous;
      await write(store).timeout(_storageLimit);
    } catch (_) {
      return;
    }
  }
}

final restTimerProvider =
    AsyncNotifierProvider<RestTimerController, RestTimer?>(
      RestTimerController.new,
    );

final restEndSoundProvider = Provider<RestPresence?>((ref) {
  final settings = ref.watch(restSettingsProvider).value;
  final audible = settings != null && settings.enabled && settings.sound;
  return audible ? ref.watch(quietRestPresenceProvider) : null;
});

class RestPresenceKeeper extends Notifier<void> {
  bool _awake = false;
  int _restsSeen = 0;

  @override
  void build() {
    final presence = ref.watch(quietRestPresenceProvider);
    void update() => _update(presence);
    ref.listen(restEndSoundProvider, (_, _) {});
    ref.listen(restTimerProvider, (_, _) => update());
    ref.listen(appVisibleProvider, (_, _) => update());
    ref.listen(tabIndexProvider, (_, _) => update());
    ref.onDispose(() => _setAwake(presence, false));
    update();
  }

  void _update(RestPresence presence) {
    final rests = ref.read(restTimerProvider.notifier).restsStarted;
    final newRest = rests != _restsSeen;
    _restsSeen = rests;
    _setAwake(
      presence,
      ref.read(appVisibleProvider) &&
          ref.read(tabIndexProvider) == 0 &&
          ref.read(restTimerProvider).value != null,
      askAgain: newRest,
    );
  }

  void _setAwake(RestPresence presence, bool awake, {bool askAgain = false}) {
    if (awake == _awake && !(awake && askAgain)) return;
    _awake = awake;
    unawaited(awake ? presence.keepAwake() : presence.release());
  }
}

final restPresenceKeeperProvider = NotifierProvider<RestPresenceKeeper, void>(
  RestPresenceKeeper.new,
);
