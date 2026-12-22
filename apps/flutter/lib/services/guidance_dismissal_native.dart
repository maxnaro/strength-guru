import 'guidance_dismissal.dart';
import 'on_device_json_native.dart';

GuidanceDismissalStore localGuidanceDismissalStore(String? accountId) {
  final stored = onDeviceJson(accountId, 'dismissed-guidance');
  return GuidanceDismissalStore(
    readValue: stored.read,
    writeValue: stored.write,
  );
}
