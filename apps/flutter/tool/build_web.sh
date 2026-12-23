#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
python3 -c 'import brotli'
flutter pub get --enforce-lockfile
python3 tool/verify_assets.py
dart compile js -O4 web/drift_worker.dart -o web/drift_worker.dart.js
flutter build web --wasm --no-web-resources-cdn --pwa-strategy=none --base-href /
cp "${REPLICA_BRIDGE:?Set REPLICA_BRIDGE to the built replica-bridge.js}" build/web/replica-bridge.js
mkdir -p build/web/licenses
cp LICENSE assets/fonts/*-OFL.txt build/web/licenses/
python3 tool/prepare_web.py
