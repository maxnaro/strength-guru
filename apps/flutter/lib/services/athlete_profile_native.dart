import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../db/account_database_name.dart';
import 'athlete_profile.dart';

AthleteProfileStore localAthleteProfileStore(String? accountId) {
  final name = accountId == null
      ? 'strength_guru'
      : accountDatabaseName(accountId);
  Future<File> file() async {
    final directory = await getApplicationDocumentsDirectory();
    return File('${directory.path}/$name-athlete-profile.json');
  }

  return AthleteProfileStore(
    readValue: () async {
      final profile = await file();
      if (!await profile.exists()) return null;
      return jsonDecode(await profile.readAsString());
    },
    writeValue: (value) async {
      final profile = await file();
      await profile.parent.create(recursive: true);
      final temporaryDirectory = await profile.parent.createTemp(
        'athlete-profile-',
      );
      try {
        final temporaryFile = File('${temporaryDirectory.path}/profile.json');
        await temporaryFile.writeAsString(jsonEncode(value), flush: true);
        await temporaryFile.rename(profile.path);
      } finally {
        await temporaryDirectory.delete(recursive: true);
      }
    },
  );
}
