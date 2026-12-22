import 'athlete_profile.dart';
import 'on_device_json_native.dart';

AthleteProfileStore localAthleteProfileStore(String? accountId) {
  final stored = onDeviceJson(accountId, 'athlete-profile');
  return AthleteProfileStore(readValue: stored.read, writeValue: stored.write);
}
