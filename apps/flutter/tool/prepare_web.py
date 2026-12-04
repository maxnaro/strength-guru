#!/usr/bin/env python3
"""Finalize offline assets after flutter build web. No runtime CDN dependency."""
import gzip
import hashlib
import json
from pathlib import Path

root = Path('build/web')

files = sorted(
    path for path in root.rglob('*')
    if path.is_file()
    and not any(part.startswith('.') for part in path.relative_to(root).parts)
    and path.name not in {'sw.js', 'precache.json'}
    and not path.name.endswith(('.gz', '.map', '.dart', '.deps', '.symbols'))
)
digest = hashlib.sha256()
for path in files:
    digest.update(str(path.relative_to(root)).encode())
    data = path.read_bytes()
    digest.update(data)
    if len(data) >= 32_768 and path.suffix in {'.js', '.mjs', '.wasm', '.ttf', '.otf'}:
        compressed = gzip.compress(data, mtime=0)
        if len(compressed) < len(data):
            path.with_suffix(path.suffix + '.gz').write_bytes(compressed)
(root / 'precache.json').write_text(json.dumps(['/' + p.relative_to(root).as_posix() for p in files]))
(root / 'sw.js').write_text(Path('web/sw.js').read_text().replace('__BUILD_ID__', digest.hexdigest()[:16]))
print(f'Prepared {len(files)} offline assets, build {digest.hexdigest()[:16]}')
