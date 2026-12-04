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

  test(
    'serves Flutter at the root and confines legacy assets to /legacy',
    () async {
      final scratch = await Directory.systemTemp.createTemp('flutter-staging-');
      addTearDown(() => scratch.delete(recursive: true));
      final flutter = await Directory('${scratch.path}/flutter').create();
      final legacy = await Directory('${scratch.path}/legacy').create();
      await File('${flutter.path}/index.html').writeAsString('Flutter shell');
      await File(
        '${flutter.path}/sqlite3.wasm',
      ).writeAsBytes([0, 97, 115, 109]);
      await File('${flutter.path}/sw.js').writeAsString('Flutter worker');
      await File('${legacy.path}/index.html').writeAsString('Legacy shell');
      await File('${legacy.path}/sw.js').writeAsString('Legacy worker');
      final chunk = File('${legacy.path}/_app/immutable/start.js');
      await chunk.create(recursive: true);
      await chunk.writeAsString('Legacy chunk');

      const origin = 'https://strength.example';
      final handler = accountApplication(
        origin: origin,
        webRoot: flutter.path,
        legacyWebRoot: legacy.path,
      );
      Future<Response> get(String path) =>
          Future.value(handler(Request('GET', Uri.parse('$origin$path'))));

      expect(await (await get('/')).readAsString(), 'Flutter shell');
      expect(
        await (await get('/history/test')).readAsString(),
        'Flutter shell',
      );
      expect(await (await get('/legacy/plan')).readAsString(), 'Legacy shell');
      expect((await get('/legacy?a=1')).headers['location'], '/legacy/?a=1');
      expect(await (await get('/invite')).readAsString(), 'Flutter shell');
      expect(
        await (await get('/legacy/invite')).readAsString(),
        'Legacy shell',
      );
      expect(
        (await get('/sqlite3.wasm')).headers['content-type'],
        'application/wasm',
      );
      expect(await (await get('/sw.js')).readAsString(), 'Flutter worker');
      expect(
        await (await get('/legacy/sw.js')).readAsString(),
        'Legacy worker',
      );
      expect((await get('/legacy/sw.js')).headers['cache-control'], 'no-cache');
      expect(
        (await get('/legacy/_app/immutable/start.js')).headers['cache-control'],
        'public, max-age=31536000, immutable',
      );

      for (final path in [
        '/api',
        '/api/unknown',
        '/guide/invalid',
        '/legacy/missing.js',
        '/_app/immutable/start.js',
        '/flutter/',
      ]) {
        expect((await get(path)).statusCode, 404, reason: path);
      }
      expect(safeReturnPath('/legacy/'), '/legacy/');
      expect(
        safeReturnPath('/legacy/plan/review?week=2'),
        '/legacy/plan/review?week=2',
      );
      expect(safeReturnPath('/legacy/admin'), '/');
    },
  );

  test(
    'negotiates Flutter gzip assets with original MIME and validators',
    () async {
      final scratch = await Directory.systemTemp.createTemp('flutter-gzip-');
      addTearDown(() => scratch.delete(recursive: true));
      await File('${scratch.path}/index.html').writeAsString('Flutter shell');
      await File(
        '${scratch.path}/precache.json',
      ).writeAsString('["/main.wasm"]');
      final original = List.generate(512, (i) => i % 4);
      final compressed = gzip.encode(original);
      await File('${scratch.path}/main.wasm').writeAsBytes(original);
      await File('${scratch.path}/main.wasm.gz').writeAsBytes(compressed);
      final handler = accountApplication(
        origin: 'https://strength.example',
        webRoot: scratch.path,
        flutterWebRoot: scratch.path,
      );
      Future<Response> get(String path, Map<String, String> headers) =>
          Future.value(
            handler(
              Request(
                'GET',
                Uri.parse('https://strength.example$path'),
                headers: headers,
              ),
            ),
          );

      for (final path in ['/main.wasm', '/flutter/main.wasm']) {
        final response = await get(path, {'accept-encoding': 'br, gzip;q=0.8'});
        expect(response.statusCode, 200);
        expect(response.headers['content-type'], 'application/wasm');
        expect(response.headers['content-encoding'], 'gzip');
        expect(response.headers['vary'], 'Accept-Encoding');
        expect(
          await response.read().expand((chunk) => chunk).toList(),
          compressed,
        );
        final revalidated = await get(path, {
          'accept-encoding': 'gzip',
          'if-none-match': response.headers['etag']!,
        });
        expect(revalidated.statusCode, 304);
        expect(revalidated.headers['vary'], 'Accept-Encoding');
        final plain = await get(path, {'accept-encoding': '*;q=1, gzip;q=0'});
        expect(plain.headers['content-encoding'], isNull);
        expect(plain.headers['vary'], 'Accept-Encoding');
        expect(plain.headers['etag'], isNot(response.headers['etag']));
        expect(await plain.read().expand((chunk) => chunk).toList(), original);
      }
      expect(
        (await get('/missing.wasm', {'accept-encoding': 'gzip'})).statusCode,
        404,
      );
    },
  );
}
