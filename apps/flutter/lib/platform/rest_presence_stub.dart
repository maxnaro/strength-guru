import 'rest_presence.dart';

RestPresence createRestPresence() => const _NoRestPresence();

class _NoRestPresence implements RestPresence {
  const _NoRestPresence();

  @override
  Future<void> keepAwake() async {}

  @override
  Future<void> release() async {}

  @override
  void prepareSound() {}

  @override
  void playEnd() {}

  @override
  void stopSound() {}
}
