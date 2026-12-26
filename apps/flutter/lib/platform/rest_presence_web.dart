import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'lifecycle.dart';
import 'rest_presence.dart';

RestPresence createRestPresence() => _BrowserRestPresence();

const _resumeLimit = Duration(seconds: 1);
const _noteSeconds = 0.3;
const _peakVolume = 0.12;
const _silence = 0.0001;

class _BrowserRestPresence implements RestPresence {
  final _screen = WakeHold<web.WakeLockSentinel>(
    request: () async {
      if (appHidden()) throw StateError('The page is hidden.');
      return web.window.navigator.wakeLock.request('screen').toDart;
    },
    release: (lock) => lock.release().toDart,
    onReleased: (lock, released) =>
        lock.onrelease = ((web.Event _) => released()).toJS,
  );
  late final _tone = EndTone(
    resume: _resumeAudio,
    play: _playNotes,
    suspend: () async => _audio?.suspend().toDart,
  );
  web.AudioContext? _audio;

  @override
  Future<void> keepAwake() => _screen.hold();

  @override
  Future<void> release() => _screen.drop();

  @override
  void prepareSound() => unawaited(_tone.prepare());

  @override
  void playEnd() => unawaited(_tone.playOnce());

  @override
  void stopSound() => unawaited(_tone.stop());

  Future<void> _resumeAudio() =>
      (_audio ??= web.AudioContext()).resume().toDart.timeout(_resumeLimit);

  void _playNotes() {
    _playNote(_audio!, frequency: 660, delay: 0);
    _playNote(_audio!, frequency: 880, delay: 0.18);
  }

  void _playNote(
    web.AudioContext audio, {
    required double frequency,
    required double delay,
  }) {
    final start = audio.currentTime + delay;
    final volume = audio.createGain();
    volume.gain
      ..setValueAtTime(_silence, start)
      ..linearRampToValueAtTime(_peakVolume, start + 0.02)
      ..exponentialRampToValueAtTime(_silence, start + _noteSeconds);
    volume.connect(audio.destination);
    final note = audio.createOscillator()..frequency.value = frequency;
    note.connect(volume);
    note
      ..start(start)
      ..stop(start + _noteSeconds);
  }
}
