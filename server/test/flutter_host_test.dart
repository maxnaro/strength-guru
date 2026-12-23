import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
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

  test('prefers brotli and falls back to gzip, then identity', () async {
    final site = await _site({
      'main.js': 'identity',
      'main.js.br': 'brotli',
      'main.js.gz': 'gzipped',
      'flutter.js': 'identity',
      'flutter.js.gz': 'gzipped',
      'version.json': 'identity',
    });

    for (final (path, accept, encoding, body) in [
      ('/main.js', 'gzip, br', 'br', 'brotli'),
      ('/main.js', 'gzip, br;q=0.1', 'br', 'brotli'),
      ('/main.js', '*', 'br', 'brotli'),
      ('/main.js', 'gzip, br;q=0', 'gzip', 'gzipped'),
      ('/main.js', 'br;q=0, gzip;q=0', null, 'identity'),
      ('/main.js', '', null, 'identity'),
      ('/flutter.js', 'br, gzip', 'gzip', 'gzipped'),
      ('/version.json', 'br, gzip', null, 'identity'),
    ]) {
      final response = await site.get(path, {'accept-encoding': accept});
      final reason = '$path with "$accept"';
      expect(response.headers['content-encoding'], encoding, reason: reason);
      expect(response.headers['vary'], 'Accept-Encoding', reason: reason);
      expect(await response.readAsString(), body, reason: reason);
    }
    final ranged = await site.get('/main.js', {
      'accept-encoding': 'br, gzip',
      'range': 'bytes=0-3',
    });
    expect(ranged.statusCode, 206);
    expect(ranged.headers['content-encoding'], isNull);
    expect(ranged.headers['vary'], 'Accept-Encoding');
    expect(await ranged.readAsString(), 'iden');
  });

  test('negotiates every precompressed type with its own MIME type', () async {
    const names = [
      'a.js',
      'a.mjs',
      'a.wasm',
      'a.ttf',
      'a.otf',
      'a.json',
      'a.html',
      'a.svg',
      'a.css',
      'a.frag',
      'assets/NOTICES',
    ];
    final site = await _site({
      for (final name in names) ...{name: 'identity', '$name.br': 'brotli'},
    });

    for (final name in names) {
      final plain = await site.get('/$name');
      final brotli = await site.get('/$name', {'accept-encoding': 'br'});
      expect(brotli.headers['content-encoding'], 'br', reason: name);
      expect(
        brotli.headers['content-type'],
        plain.headers['content-type'],
        reason: name,
      );
      expect(await brotli.readAsString(), 'brotli', reason: name);
    }
    final sidecar = await site.get('/a.js.br', {'accept-encoding': 'br'});
    expect(sidecar.headers['content-encoding'], isNull);
    expect(sidecar.headers['vary'], isNull);
    for (final missing in ['/missing.js', '/a.missing.json', '/b.js.br']) {
      final response = await site.get(missing, {'accept-encoding': 'br'});
      expect(response.statusCode, 404, reason: missing);
    }
  });

  test('negotiates the shell for the root and deep links', () async {
    final site = await _site({
      'index.html': 'identity',
      'index.html.br': 'brotli',
    });

    for (final path in ['/', '/plan', '/settings/invitations']) {
      final response = await site.get(path, {'accept-encoding': 'br'});
      expect(response.headers['content-encoding'], 'br', reason: path);
      expect(response.headers['content-type'], 'text/html', reason: path);
      expect(response.headers['vary'], 'Accept-Encoding', reason: path);
      expect(response.headers['cache-control'], 'no-cache', reason: path);
      expect(await response.readAsString(), 'brotli', reason: path);
      final revalidated = await site.get(path, {
        'accept-encoding': 'br',
        'if-none-match': response.headers['etag']!,
      });
      expect(revalidated.statusCode, 304, reason: path);
    }
  });

  test('derives strong ETags from content, not modification times', () async {
    final site = await _site({
      'main.js': 'identity',
      'main.js.br': 'brotli',
      'main.js.gz': 'gzipped',
    });
    Future<String> etag(String accept) async => (await site.get('/main.js', {
      'accept-encoding': accept,
    })).headers['etag']!;

    final identity = await etag('');
    final brotli = await etag('br');
    final gzipped = await etag('gzip');
    expect({identity, brotli, gzipped}, hasLength(3));
    expect(identity, matches(RegExp(r'^"[0-9a-f]{64}"$')));

    await site.file('main.js.br').setLastModified(DateTime(2001));
    expect(await etag('br'), brotli);
    final revalidated = await site.get('/main.js', {
      'accept-encoding': 'br',
      'if-none-match': brotli,
    });
    expect(revalidated.statusCode, 304);
    expect(revalidated.headers['vary'], 'Accept-Encoding');

    await site.file('main.js.br').writeAsString('BROTLI');
    await site.file('main.js.br').setLastModified(DateTime(2002));
    expect(await etag('br'), isNot(brotli));
    final stale = await site.get('/main.js', {
      'accept-encoding': 'br',
      'if-none-match': brotli,
      'if-modified-since': HttpDate.format(DateTime(2100)),
    });
    expect(stale.statusCode, 200);
    expect(await stale.readAsString(), 'BROTLI');
  });

  test('keeps encodings intact over HTTP with automatic compression', () async {
    final shell = 'shell ' * 1000;
    final site = await _site({
      'index.html': shell,
      'manifest.json': '{}',
      'main.js': 'identity',
      'main.js.br': 'brotli',
    });
    final server = await shelf_io.serve(site.handler, 'localhost', 0);
    server.autoCompress = true;
    addTearDown(() => server.close(force: true));
    final client = HttpClient()..autoUncompress = false;
    addTearDown(() => client.close(force: true));
    Future<(HttpClientResponse, String)> send(
      String method,
      String path,
    ) async {
      final request = await client.open(method, 'localhost', server.port, path);
      request.headers.set('accept-encoding', 'gzip, br');
      final response = await request.close();
      return (response, await latin1.decodeStream(response));
    }

    for (final (path, encoding, body) in [
      ('/main.js', 'br', 'brotli'),
      ('/', null, shell),
      ('/manifest.json', null, '{}'),
    ]) {
      final (response, received) = await send('GET', path);
      expect(response.headers['content-encoding']?.join(), encoding);
      expect(received, body, reason: path);
      final (head, empty) = await send('HEAD', path);
      expect(head.statusCode, 200, reason: path);
      expect(head.headers['content-encoding']?.join(), encoding);
      expect(head.contentLength, body.length, reason: path);
      expect(empty, isEmpty, reason: path);
    }
  });
}

Future<_Site> _site(Map<String, String> files) async {
  final root = await Directory.systemTemp.createTemp('flutter-site-');
  addTearDown(() => root.delete(recursive: true));
  for (final MapEntry(:key, :value) in {
    'precache.json': '[]',
    ...files,
  }.entries) {
    final file = File('${root.path}/$key');
    await file.create(recursive: true);
    await file.writeAsString(value);
  }
  return _Site(root);
}

class _Site {
  _Site(this.root)
    : handler = accountApplication(
        origin: 'https://strength.example',
        webRoot: root.path,
      );

  final Directory root;
  final Handler handler;

  File file(String name) => File('${root.path}/$name');

  Future<Response> get(
    String path, [
    Map<String, String> headers = const {},
  ]) async => handler(
    Request(
      'GET',
      Uri.parse('https://strength.example$path'),
      headers: headers,
    ),
  );
}
