import 'body_weight.dart';
import 'on_device_json_native.dart';

BodyWeightStore localBodyWeightStore(String? accountId) {
  final stored = onDeviceJson(accountId, 'body-weight', folder: 'private');
  return BodyWeightStore(readValue: stored.read, writeValue: stored.write);
}
