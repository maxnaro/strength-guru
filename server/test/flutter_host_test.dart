import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:strength_guru_server/application.dart';
import 'package:test/test.dart';

void main() {
  test('mounts Flutter separately with correct asset responses', () async {
    final scratch = await Directory.systemTemp.createTemp('flutter-host-');
    addTearDown(() => scratch.delete(recursive: true));
    final svelte = await Directory('${scratch.path}/svelte').create();
    final flutter = await Directory('${scratch.path}/flutter').create();
    await File('${svelte.path}/index.html').writeAsString('Svelte shell');
    await File('${flutter.path}/index.html').writeAsString('Flutter shell');
    await File('${flutter.path}/sqlite3.wasm').writeAsBytes([0, 97, 115, 109]);

    const origin = 'https://strength.example';
    final handler = accountApplication(
      origin: origin,
      webRoot: svelte.path,
      flutterWebRoot: flutter.path,
    );
    Future<Response> get(String path) async =>
        handler(Request('GET', Uri.parse('$origin$path')));

    expect(await (await get('/')).readAsString(), 'Svelte shell');
    expect(await (await get('/flutter/')).readAsString(), 'Flutter shell');
    expect((await get('/flutter')).headers['location'], '/flutter/');
    final wasm = await get('/flutter/sqlite3.wasm');
    expect(wasm.statusCode, 200);
    expect(wasm.headers['content-type'], 'application/wasm');
    expect((await get('/flutter/missing.js')).statusCode, 404);

    final disabled = accountApplication(origin: origin, webRoot: svelte.path);
    final unavailable = await disabled(
      Request('GET', Uri.parse('$origin/flutter/')),
    );
    expect(unavailable.statusCode, 404);
    expect(safeReturnPath('/flutter/'), '/flutter/');
    expect(safeReturnPath('/flutter-other/'), '/');
  });
}
