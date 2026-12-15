import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/athlete_profile.dart';
import '../providers.dart';
import 'api.dart';
import 'athlete_profile_native.dart'
    if (dart.library.js_interop) 'athlete_profile_web.dart';

export '../models/athlete_profile.dart';

class AthleteProfileStore {
  const AthleteProfileStore({
    required this.readValue,
    required this.writeValue,
  });

  final Future<Object?> Function() readValue;
  final Future<void> Function(Map<String, Object?>) writeValue;

  Future<AthleteProfile> read() async =>
      AthleteProfile.fromJson(await readValue());

  Future<void> write(AthleteProfile profile) => writeValue(profile.toJson());
}

final athleteProfileStoreProvider = Provider<AthleteProfileStore>((ref) {
  final sync = ref.watch(syncClientProvider);
  if (sync != null) {
    const key = 'athlete-profile';
    return AthleteProfileStore(
      readValue: () => sync.readDraft(key),
      writeValue: (value) => sync.writeDraft(key, value),
    );
  }

  return localAthleteProfileStore(ref.watch(accountIdProvider));
});
