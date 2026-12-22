import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../db/account_database_name.dart';

typedef OnDeviceJson = ({
  Future<Object?> Function() read,
  Future<void> Function(Object) write,
});

OnDeviceJson onDeviceJson(
  String? accountId,
  String suffix, {
  String? folder,
}) {
  final name = accountId == null
      ? 'strength_guru'
      : accountDatabaseName(accountId);
  Future<File> file() async {
    final directory = await getApplicationDocumentsDirectory();
    return File(
      [directory.path, ?folder, '$name-$suffix.json'].join('/'),
    );
  }

  return (
    read: () async {
      final stored = await file();
      if (!await stored.exists()) return null;
      return jsonDecode(await stored.readAsString());
    },
    write: (value) async {
      final stored = await file();
      await stored.parent.create(recursive: true);
      final temporaryDirectory = await stored.parent.createTemp('$suffix-');
      try {
        final temporaryFile = File('${temporaryDirectory.path}/value.json');
        await temporaryFile.writeAsString(jsonEncode(value), flush: true);
        await temporaryFile.rename(stored.path);
      } finally {
        await temporaryDirectory.delete(recursive: true);
      }
    },
  );
}
