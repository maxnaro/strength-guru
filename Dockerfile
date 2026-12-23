FROM node:24.22.3-bookworm-slim@sha256:dc26ae92c9fb15cf6b1d63e20f0944b2efe0f115b20e00be48fb23fceb061c54 AS replica-bridge-build
WORKDIR /source/apps/flutter
COPY apps/flutter/package.json apps/flutter/package-lock.json ./
RUN npm ci
COPY apps/flutter/replica ./replica
RUN npm test && npm run build:replica -- /source/replica

FROM dart:3.14.0@sha256:c78970229c8944bd6076caf4e5977ef569ba66750d301a2149f63b41a6725cec AS server-build
WORKDIR /source
COPY packages ./packages
COPY server ./server
WORKDIR /source/server
RUN dart pub get --enforce-lockfile \
 && dart build cli --target=bin/server.dart --output=build

FROM ubuntu@sha256:fe81560990fae86dc4743202b2cb4d3df98d0bcf949173cecef15ce1127ef852 AS flutter-sdk
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends ca-certificates curl git python3 python3-brotli unzip xz-utils \
 && rm -rf /var/lib/apt/lists/*
ARG FLUTTER_VERSION=3.50.4
ARG FLUTTER_SHA256=42e2c5ae1fb14b1653570b17d5f7b30d11cc3fb412d03e695ef8150bb8abf468
RUN curl -fsSLo /tmp/flutter.tar.xz "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz" \
 && echo "$FLUTTER_SHA256  /tmp/flutter.tar.xz" | sha256sum -c - \
 && tar -xJf /tmp/flutter.tar.xz --no-same-owner -C /opt \
 && rm /tmp/flutter.tar.xz
ENV PATH=/opt/flutter/bin:$PATH
RUN git config --global --add safe.directory /opt/flutter \
 && flutter --disable-analytics \
 && flutter --version

FROM flutter-sdk AS flutter-source
WORKDIR /source
COPY packages ./packages
COPY apps/flutter ./apps/flutter
WORKDIR /source/apps/flutter
COPY --from=replica-bridge-build /source/replica/replica-bridge.js /source/replica-bridge.js
ENV REPLICA_BRIDGE=/source/replica-bridge.js

FROM flutter-source AS flutter-build
RUN ./tool/build_web.sh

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

FROM runtime AS production
ARG GIT_SHA
LABEL org.opencontainers.image.revision=$GIT_SHA
COPY --from=flutter-build --chown=65532:65532 /source/apps/flutter/build/web/ /app/web/
