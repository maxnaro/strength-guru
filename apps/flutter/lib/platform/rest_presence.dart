import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'rest_presence_stub.dart'
    if (dart.library.js_interop) 'rest_presence_web.dart';

abstract class RestPresence {
  Future<void> keepAwake();
  Future<void> release();
  void prepareSound();
  void playEnd();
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
}

class WakeHold<Lock extends Object> {
  WakeHold({required this.request, required this.release});

  final Future<Lock> Function() request;
  final Future<void> Function(Lock) release;
  Lock? _held;
  int _turn = 0;

  Future<void> hold() async {
    final turn = ++_turn;
    await _quietly(() async {
      final lock = await request();
      final unwanted = turn == _turn ? _held : lock;
      if (turn == _turn) _held = lock;
      if (unwanted != null) await release(unwanted);
    });
  }

  Future<void> drop() async {
    _turn++;
    final held = _held;
    _held = null;
    if (held != null) await _quietly(() => release(held));
  }
}

Future<void> _quietly(FutureOr<void> Function() act) async {
  try {
    await act();
  } catch (_) {
    return;
  }
}
