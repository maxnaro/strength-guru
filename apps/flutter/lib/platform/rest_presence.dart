import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'rest_presence_stub.dart'
    if (dart.library.js_interop) 'rest_presence_web.dart';

abstract class RestPresence {
  Future<void> keepAwake();
  Future<void> release();
  void prepareSound();
  void playEnd();
  void stopSound();
}

final restPresenceProvider = Provider<RestPresence>(
  (_) => createRestPresence(),
);

final quietRestPresenceProvider = Provider<RestPresence>(
  (ref) => _QuietRestPresence(ref.watch(restPresenceProvider)),
);

class _QuietRestPresence implements RestPresence {
  const _QuietRestPresence(this._presence);

  final RestPresence _presence;

  @override
  Future<void> keepAwake() => _quietly(_presence.keepAwake);

  @override
  Future<void> release() => _quietly(_presence.release);

  @override
  void prepareSound() => _quietly(_presence.prepareSound);

  @override
  void playEnd() => _quietly(_presence.playEnd);

  @override
  void stopSound() => _quietly(_presence.stopSound);
}

class WakeHold<Lock extends Object> {
  WakeHold({
    required this.request,
    required this.release,
    required this.onReleased,
  });

  final Future<Lock> Function() request;
  final Future<void> Function(Lock) release;
  final void Function(Lock, void Function() released) onReleased;
  Lock? _held;
  int _turn = 0;
  int? _requestedTurn;

  Future<void> hold() async {
    if (_held != null || _requestedTurn == _turn) return;
    final turn = ++_turn;
    _requestedTurn = turn;
    await _quietly(() => _request(turn));
    if (_requestedTurn == turn) _requestedTurn = null;
  }

  Future<void> _request(int turn) async {
    final lock = await request();
    if (turn != _turn) return release(lock);
    _held = lock;
    onReleased(lock, () {
      if (!identical(_held, lock)) return;
      _held = null;
      unawaited(hold());
    });
  }

  Future<void> drop() async {
    _turn++;
    final held = _held;
    _held = null;
    if (held != null) await _quietly(() => release(held));
  }
}

class EndTone {
  EndTone({required this.resume, required this.play, required this.suspend});

  static const length = Duration(milliseconds: 1500);

  final Future<void> Function() resume;
  final void Function() play;
  final Future<void> Function() suspend;

  bool _expected = false;
  int _playing = 0;

  Future<void> prepare() async {
    _expected = true;
    await _quietly(resume);
  }

  Future<void> playOnce() async {
    _expected = false;
    _playing++;
    await _quietly(() async {
      await resume();
      play();
      await Future<void>.delayed(length);
    });
    _playing--;
    await _suspendWhenIdle();
  }

  Future<void> stop() async {
    _expected = false;
    await _suspendWhenIdle();
  }

  Future<void> _suspendWhenIdle() async {
    if (!_expected && _playing == 0) await _quietly(suspend);
  }
}

Future<void> _quietly(FutureOr<void> Function() act) async {
  try {
    await act();
  } catch (_) {
    return;
  }
}
