#!/usr/bin/env python3
"""Finalize offline assets after flutter build web. No runtime CDN dependency."""
import gzip
import hashlib
import json
import re
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import brotli

root = Path('build/web')
sidecars = ('.br', '.gz')
compressible = {'.js', '.mjs', '.wasm', '.ttf', '.otf', '.json', '.html', '.svg', '.css', '.frag'}
served_on_request = {
    'assets/NOTICES', 'favicon.ico', 'apple-touch-icon.png', 'android-icon-192.png', 'android-icon-512.png',
    'app-icon.svg', 'flutter.js', 'flutter_service_worker.js', 'drift_worker.dart.js',
}
served_on_request_folders = ('canvaskit/', 'licenses/', 'splash/')
dart2js = ['main.dart.js']
dart2wasm = ['main.dart.mjs', 'main.dart.wasm']
renderer_files = {
    'canvaskit': ['canvaskit/canvaskit.js', 'canvaskit/canvaskit.wasm', *dart2js],
    'canvaskit-chromium': ['canvaskit/chromium/canvaskit.js', 'canvaskit/chromium/canvaskit.wasm', *dart2js],
    'skwasm': ['canvaskit/skwasm.js', 'canvaskit/skwasm.wasm', *dart2wasm],
    'skwasm-heavy': ['canvaskit/skwasm_heavy.js', 'canvaskit/skwasm_heavy.wasm', *dart2wasm],
}


def is_shell(name):
    return (name not in served_on_request
            and name not in dart2js + dart2wasm
            and not name.startswith(served_on_request_folders))


def write_sidecars(path):
    data = path.read_bytes()
    if len(data) <= 1024 or not (path.suffix in compressible or path.name == 'NOTICES'):
        return
    for suffix, compressed in (
        ('.br', brotli.compress(data, quality=11)),
        ('.gz', gzip.compress(data, compresslevel=9, mtime=0)),
    ):
        if len(compressed) < len(data):
            path.with_name(path.name + suffix).write_bytes(compressed)


for path in [path for path in root.rglob('*') if path.name.endswith(sidecars)]:
    path.unlink()
files = sorted(
    path for path in root.rglob('*')
    if path.is_file()
    and not any(part.startswith('.') for part in path.relative_to(root).parts)
    and path.name not in {'sw.js', 'precache.json'}
    and not path.name.endswith(('.map', '.dart', '.deps', '.symbols'))
)
with ThreadPoolExecutor() as pool:
    list(pool.map(write_sidecars, files))

hashes = {path.relative_to(root).as_posix(): hashlib.sha256(path.read_bytes()).hexdigest() for path in files}
engine = re.search(r'"engineRevision":\s*"([0-9a-f]+)"', (root / 'flutter_bootstrap.js').read_text()).group(1)
precache = json.dumps({
    'engine': engine,
    'shell': {'/' + name: hashes[name] for name in hashes if is_shell(name)},
    'renderers': {
        renderer: {'/' + name: hashes[name] for name in names}
        for renderer, names in renderer_files.items()
    },
})
worker = Path('web/sw.js').read_text()
build = hashlib.sha256((json.dumps(hashes) + precache + worker).encode()).hexdigest()[:16]
(root / 'precache.json').write_text(precache)
(root / 'sw.js').write_text(
    worker.replace("'__BUILD_ID__'", f"'{build}'")
    .replace("'__PRECACHE_HASH__'", f"'{hashlib.sha256(precache.encode()).hexdigest()}'"))
print(f'Prepared {len(files)} assets, build {build}')
