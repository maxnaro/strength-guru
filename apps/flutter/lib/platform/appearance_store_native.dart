import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../theme/appearance_settings.dart';

class AppearanceStore {
  Future<File> _file() async =>
      File('${(await getApplicationSupportDirectory()).path}/appearance.json');

  SGAppearance get initial => const SGAppearance();

  Future<SGAppearance?> restore() async {
    try {
      final file = await _file();
      if (!await file.exists()) return null;
      final json = jsonDecode(await file.readAsString());
      if (json is! Map<String, dynamic>) return null;
      return SGAppearance.read((key) => json[key] as String?);
    } catch (_) {
      return null;
    }
  }

  Future<void> write(SGAppearance appearance) async {
    final values = <String, String?>{};
    appearance.write((key, value) => values[key] = value);
    await (await _file()).writeAsString(jsonEncode(values));
  }

  void dispose() {}
}
