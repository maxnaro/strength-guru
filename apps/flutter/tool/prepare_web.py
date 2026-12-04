#!/usr/bin/env python3
"""Finalize offline assets after flutter build web. No runtime CDN dependency."""
import gzip
import hashlib
import json
import sys
from pathlib import Path

root = Path('build/web')
base = sys.argv[1]
manifest_path = root / 'manifest.json'
manifest = json.loads(manifest_path.read_text())
for key in ('id', 'start_url', 'scope'):
    manifest[key] = base
if base == '/':
    manifest['name'] = manifest['short_name'] = 'Strength Guru'
manifest_path.write_text(json.dumps(manifest))

files = sorted(p for p in root.rglob('*') if p.is_file() and p.name not in {'sw.js', 'precache.json'} and not p.name.endswith(('.gz', '.map', '.dart', '.deps', '.symbols')))
digest = hashlib.sha256()
for path in files:
    digest.update(str(path.relative_to(root)).encode())
    data = path.read_bytes()
    digest.update(data)
    if len(data) >= 32_768 and path.suffix in {'.js', '.mjs', '.wasm', '.ttf', '.otf'}:
        compressed = gzip.compress(data, mtime=0)
        if len(compressed) < len(data):
            path.with_suffix(path.suffix + '.gz').write_bytes(compressed)
(root / 'precache.json').write_text(json.dumps([base + p.relative_to(root).as_posix() for p in files]))
(root / 'sw.js').write_text(Path('web/sw.js').read_text().replace('__BUILD_ID__', digest.hexdigest()[:16]))
print(f'Prepared {len(files)} offline assets, build {digest.hexdigest()[:16]}')
