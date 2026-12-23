# iPhone Home Screen performance design

## Intent

Make Strength Guru fast and dependable when installed to an iPhone Home Screen: quick cold launch, instant repeat launch on poor gym reception, small updates, little background work.

## What happens today (measured on 89243d5)

- Flutter 3.50.4 does not enable its WebAssembly build on WebKit, so an iPhone runs `main.dart.js` with the full CanvasKit. The service worker nevertheless precaches every renderer: 46 files, 41.0 MB raw. An iPhone needs about 13 MB of that.
- Every deployment changes file modification times, and the ETags are derived from them. Each update downloads everything again.
- Assets are gzip only. iOS supports Brotli over HTTPS.
- A repeat launch waits for `GET /api/v1/auth/session` before showing training data, up to 15 s on a stalled connection, although the last verified session is stored and trusted offline.
- Every 15 s sync writes IndexedDB and notifies listeners even when nothing changed, and timers run while the app is hidden.
- There are no iOS launch images.

## Goals

- Precache only the shell and the renderer the browser actually used.
- Reuse unchanged files across updates, identified by content hash.
- Brotli sidecars and content-based ETags.
- Show local training data immediately from the stored valid session, verify it in the background.
- No idle storage writes, no polling while hidden, prompt checks for app updates on resume.
- iOS launch images that match the selected light or dark theme.

## Non-goals

- Forcing the WebAssembly renderer on WebKit. Upstream has it off in 3.50.4 and it cannot be verified here on a physical iPhone.
- Changing `Cross-Origin-Embedder-Policy`. It would only help the WebAssembly renderer and could break the exercise video page.
- Changing sync semantics, the seven-day offline window or sign-out behavior.

## Anti-goals

- An installed app that no longer opens offline.
- Showing one account's data after a different account signs in, or after sign-out.

## Approaches

1. **Recorded renderer set (chosen).** The page records the files it loaded; the worker precaches the shell plus the renderer group containing them. Falls back to every group when nothing is recorded. Follows whatever Flutter's loader decides.
2. Repeat Flutter's browser detection in the worker. Breaks silently when Flutter changes it.
3. Cache on first use only. Smallest, but the first offline launch can fail.
