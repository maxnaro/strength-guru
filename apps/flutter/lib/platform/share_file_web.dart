import 'dart:typed_data';

import 'download.dart';

Future<void> shareFile(Uint8List bytes, String name, String mime) =>
    downloadBytes(bytes, name, mime);
