FROM node:24.22.3-bookworm-slim@sha256:dc26ae92c9fb15cf6b1d63e20f0944b2efe0f115b20e00be48fb23fceb061c54 AS frontend-source
ARG GIT_SHA=unknown
ENV GIT_SHA=$GIT_SHA
WORKDIR /source/frontend
COPY frontend/package.json frontend/package-lock.json ./
RUN npm ci
COPY frontend ./

FROM frontend-source AS build
RUN npm run check && npm test && npm run build

FROM build AS legacy-build
RUN SG_WEB_BASE=/legacy npm run build

FROM frontend-source AS replica-bridge-build
RUN npm exec -- svelte-kit sync \
 && node scripts/build-replica.mjs /source/replica

FROM dart:3.14.0@sha256:c78970229c8944bd6076caf4e5977ef569ba66750d301a2149f63b41a6725cec AS server-build
WORKDIR /source
COPY packages ./packages
COPY server ./server
WORKDIR /source/server
RUN dart pub get --enforce-lockfile \
 && dart build cli --target=bin/server.dart --output=build

FROM ghcr.io/cirruslabs/flutter@sha256:46691e311715845de03a3ba4753a475476936805b29431b1f00f1816981033f8 AS flutter-source
WORKDIR /source
COPY packages ./packages
COPY apps/flutter ./apps/flutter
WORKDIR /source/apps/flutter
COPY --from=replica-bridge-build /source/replica/replica-bridge.js /source/replica-bridge.js
ENV REPLICA_BRIDGE=/source/replica-bridge.js

FROM flutter-source AS flutter-build
RUN ./tool/build_web.sh

FROM flutter-source AS flutter-root-build
RUN ./tool/build_web.sh /

FROM ubuntu@sha256:fe81560990fae86dc4743202b2cb4d3df98d0bcf949173cecef15ce1127ef852 AS runtime
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends ca-certificates curl tzdata \
 && rm -rf /var/lib/apt/lists/* \
 && mkdir -p /data /app && chown -R 65532:65532 /data /app
WORKDIR /app
COPY --from=server-build --chown=65532:65532 /source/server/build/bundle/ ./
USER 65532:65532
ENV DATA_DIR=/data WEB_ROOT=/app/web PORT=8080 TZ=Europe/London
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s CMD curl -fsS http://127.0.0.1:8080/api/v1/health || exit 1
CMD ["/app/bin/server"]

FROM runtime AS svelte-runtime
COPY --from=build --chown=65532:65532 /source/frontend/build/ /app/web/

FROM svelte-runtime AS comparison
COPY --from=flutter-build --chown=65532:65532 /source/apps/flutter/build/web/ /app/flutter/
ENV FLUTTER_WEB_ROOT=/app/flutter

FROM runtime AS flutter-staging
COPY --from=flutter-root-build --chown=65532:65532 /source/apps/flutter/build/web/ /app/web/
COPY --from=legacy-build --chown=65532:65532 /source/frontend/build/ /app/legacy/
ENV LEGACY_WEB_ROOT=/app/legacy

FROM svelte-runtime AS production
