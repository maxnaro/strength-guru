#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
base=${1:-/flutter/}
case "$base" in
  /|/flutter/) ;;
  *) echo "Unsupported web base: $base" >&2; exit 1 ;;
esac
flutter pub get --enforce-lockfile
python3 tool/verify_assets.py
dart compile js -O4 web/drift_worker.dart -o web/drift_worker.dart.js
flutter build web --wasm --no-web-resources-cdn --pwa-strategy=none --base-href "$base" --dart-define "SG_WEB_BASE=$base"
cp "${REPLICA_BRIDGE:?Set REPLICA_BRIDGE to the built replica-bridge.js}" build/web/replica-bridge.js
mkdir -p build/web/licenses
cp LICENSE assets/fonts/*-OFL.txt build/web/licenses/
python3 tool/prepare_web.py "$base"
