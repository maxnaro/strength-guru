import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:strength_guru_server/application.dart';
import 'package:test/test.dart';

void main() {
  test('serves Flutter assets and deep links at the root', () async {
    final scratch = await Directory.systemTemp.createTemp('flutter-host-');
    addTearDown(() => scratch.delete(recursive: true));
    await File('${scratch.path}/index.html').writeAsString('Flutter shell');
    await File('${scratch.path}/sqlite3.wasm').writeAsBytes([0, 97, 115, 109]);
    await File('${scratch.path}/sw.js').writeAsString('Flutter worker');

    const origin = 'https://strength.example';
    final handler = accountApplication(origin: origin, webRoot: scratch.path);
    Future<Response> get(String path) async =>
        handler(Request('GET', Uri.parse('$origin$path')));

    for (final path in ['/', '/plan', '/settings/invitations', '/invite']) {
      expect(await (await get(path)).readAsString(), 'Flutter shell');
    }
    final wasm = await get('/sqlite3.wasm');
    expect(wasm.statusCode, 200);
    expect(wasm.headers['content-type'], 'application/wasm');
    expect(wasm.headers['cross-origin-opener-policy'], 'same-origin');
    expect(wasm.headers['cross-origin-embedder-policy'], 'credentialless');
    final worker = await get('/sw.js');
    expect(await worker.readAsString(), 'Flutter worker');
    expect(worker.headers['cache-control'], 'no-cache');

    for (final path in [
      '/api',
      '/api/unknown',
      '/guide/invalid',
      '/missing.js',
    ]) {
      expect((await get(path)).statusCode, 404, reason: path);
    }
  });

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

      final response = await get('/main.wasm', {
        'accept-encoding': 'br, gzip;q=0.8',
      });
      expect(response.statusCode, 200);
      expect(response.headers['content-type'], 'application/wasm');
      expect(response.headers['content-encoding'], 'gzip');
      expect(response.headers['vary'], 'Accept-Encoding');
      expect(
        await response.read().expand((chunk) => chunk).toList(),
        compressed,
      );
      final revalidated = await get('/main.wasm', {
        'accept-encoding': 'gzip',
        'if-none-match': response.headers['etag']!,
      });
      expect(revalidated.statusCode, 304);
      expect(revalidated.headers['vary'], 'Accept-Encoding');
      final plain = await get('/main.wasm', {
        'accept-encoding': '*;q=1, gzip;q=0',
      });
      expect(plain.headers['content-encoding'], isNull);
      expect(plain.headers['vary'], 'Accept-Encoding');
      expect(plain.headers['etag'], isNot(response.headers['etag']));
      expect(await plain.read().expand((chunk) => chunk).toList(), original);
      expect(
        (await get('/missing.wasm', {'accept-encoding': 'gzip'})).statusCode,
        404,
      );
    },
  );
}
