import 'on_device_json_native.dart';
import 'rest_timer.dart';

RestTimerStore localRestTimerStore(String? accountId) {
  final stored = onDeviceJson(accountId, 'rest-timer');
  return RestTimerStore(
    readValue: stored.read,
    writeValue: (value) => stored.write(value ?? const {}),
  );
}
