import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../platform/share_file.dart';

final planFilePickerProvider = Provider<Future<Uint8List?> Function()>(
  (ref) => () async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    return result?.files.single.readAsBytes();
  },
);

final planFileSharerProvider = Provider<Future<void> Function(Uint8List)>(
  (ref) =>
      (bytes) =>
          shareFile(bytes, 'strength-guru-plan.json', 'application/json'),
);
