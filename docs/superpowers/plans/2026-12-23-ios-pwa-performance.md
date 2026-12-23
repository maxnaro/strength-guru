# iPhone Home Screen Performance Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Faster cold and repeat launches, smaller updates and less idle work for the web app installed on an iPhone.

**Architecture:** The build emits hashed precache groups and Brotli sidecars. The worker installs the shell and one renderer group, copying unchanged files from the previous cache. The app opens from the stored session and verifies in the background.

**Tech Stack:** Flutter 3.50.4 web, Dart 3.14 shelf server, TypeScript replica (vitest), Playwright.

**Spec:** docs/superpowers/specs/2026-12-23-ios-pwa-performance-design.md

## Global Constraints

- No code comments beyond the style already in a touched file; descriptive names, short functions, simplest implementation, reuse what exists.
- No new runtime dependencies.
- The app must open offline after one completed online launch, in Chromium, Firefox and WebKit.
- Never show an account's data after sign-out, after a 401, or past the session deadline.
- `/sw.js` stays the worker URL with scope `/`. Unknown assets and `/api/` paths stay 404.
- Conventional commits. No `Co-authored-by` or other agent attribution.
- Tasks 1, 2 and 3 touch disjoint files and may run in parallel worktrees.

## Review Focus

- Update from the currently deployed worker, whose cache has no hash list: installs fully, then works offline.
- Files fail midway through install: the old worker and cache stay in service.
- Stored session revoked on the server: data closes when the background check returns 401.
- Stalled network on launch: training data still appears promptly.
- Renderer file requested that was not precached: fetched and kept for later offline use.

---

### Task 1: Static asset delivery (server)

**Files:** Modify `server/lib/application.dart`; Test `server/test/flutter_host_test.dart`.

**Interfaces:** Consumes sidecars `<file>.br` and `<file>.gz` next to the original. Produces HTTP `content-encoding: br|gzip`, `vary: Accept-Encoding`, strong content-hash ETags.

- [ ] Failing tests: `br` chosen over `gzip` when both are acceptable and the sidecar exists; `br;q=0` and a missing `.br` fall back to gzip, then identity; range requests stay identity; ETag is unchanged when only the modification time changes, changes with content, and differs per encoding; `If-None-Match` gives 304 with `vary`.
- [ ] Generalize `_acceptsGzip` to any encoding name. Use shelf_static `generateETag` with a SHA-256 memoized by path, size and modification time. A 304 must not depend on `If-Modified-Since` when `If-None-Match` is present.
- [ ] Extend the compressible types to every type the build emits sidecars for (`js mjs wasm ttf otf json html svg css frag` plus extensionless `NOTICES`). Keep each original MIME type. The `/` and deep-link HTML shell also negotiates.
- [ ] Never serve `.br`/`.gz` sidecars differently from today on direct request. Keep `cache-control: no-cache`.
- [ ] `dart analyze && dart test`; commit.

### Task 2: Build output, service worker and launch images

**Files:** Modify `apps/flutter/tool/prepare_web.py`, `apps/flutter/tool/build_web.sh`, `Dockerfile`, `apps/flutter/web/sw.js`, `apps/flutter/web/index.html`; Create `apps/flutter/web/splash/*.png`, `apps/flutter/tool/browser/generate-splash.mjs`, `apps/flutter/tool/browser/tests/flutter-offline-cache.spec.ts`.

**Interfaces:** Produces `/precache.json`: `{"shell": {"/path": "<sha256 hex>"}, "renderers": {"canvaskit": {...}, "canvaskit-chromium": {...}, "skwasm": {...}, "skwasm-heavy": {...}}}`. Each renderer group is complete: engine files plus the matching `main.dart.*`. The server only checks that this file exists.

- [ ] Sidecars: Brotli quality 11 and gzip 9 for compressible files over 1 KiB, computed in parallel; Brotli comes from the Ubuntu `python3-brotli` package.
- [ ] Leave out of every group, but still serve: `NOTICES`, licenses, favicon, install icons, manifest artwork, splash images, unused renderers (`wimp`, `webparagraph`), `flutter.js`, `drift_worker.dart.js`. Verify by reading the code that nothing left out is needed at startup or for offline logging. Such files are cached when first requested.
- [ ] Before registering, the page stores the same-origin paths it loaded (`performance.getEntriesByType('resource')`) under a separate cache that activation does not delete. Install picks every renderer group whose engine files were loaded, or all groups when nothing matches.
- [ ] Install compares hashes with the hash list stored in the previous `sg-flutter-root-*` cache, copies matching responses and downloads the rest with `cache: 'no-cache'`. A failed file fails the install and leaves the old worker in service. No hash list means a full download.
- [ ] Fetch keeps cache-first behavior. Successful same-origin static responses that were not precached are stored; API, guide, range and error responses, and `sw.js`/`precache.json`, are not.
- [ ] Call `registration.update()` when the app becomes visible, at most once an hour. The update still waits for the user.
- [ ] Launch images: portrait, light and dark, matching the `#loading` artwork position and colors, for 320×568@2, 375×667@2, 414×736@3, 375×812@3, 414×896@2, 414×896@3, 390×844@3, 393×852@3, 402×874@3, 420×912@3, 428×926@3, 430×932@3, 440×956@3. The page inserts `apple-touch-startup-image` links for the active theme and updates them with it.
- [ ] Playwright spec: only the used renderer is cached; offline reload opens the app; an update with one changed file requests only changed files; an old-format cache upgrades.
- [ ] Commit in logical parts.

### Task 3: Startup and idle work in the app

**Files:** Modify `apps/flutter/lib/services/account_session.dart`, `apps/flutter/lib/platform/lifecycle*.dart`, `apps/flutter/replica/lib/data/index.ts`; Test `apps/flutter/replica/lib/data/index.test.ts`, `apps/flutter/test/account_session_test.dart`, `apps/flutter/tool/browser/tests/flutter-startup.spec.ts`.

**Interfaces:** `AccountSession` keeps its public API; add only an optional injectable HTTP client/browser store if the unit tests need one.

- [ ] Failing tests: a stored valid session gives a `connection` and `checking == false` before the network answers; an expired one does not; pending logout and invitation entry do not; a later 401 closes the account; a different account from the server replaces it; the same account keeps the same `AccountConnection`.
- [ ] Open from the stored session in the constructor, then refresh.
- [ ] Skip the 15 s session and sync timers while the document is hidden. The existing visibility handlers already refresh on return.
- [ ] Replica: `finalizeAccepted` without accepted entries, and a pull that changes nothing, do not write IndexedDB or broadcast. State still reports connected. Tests count writes.
- [ ] Playwright spec: with `auth/session` and `sync` stalled, a repeat launch shows the workout; with a revoked session it returns to sign-in.
- [ ] Commit in logical parts.

### Task 4: Measure and document

**Files:** Modify `docs/self-hosting.md`, `docs/release-notes-1.0.0.md`.

- [ ] Compare baseline and branch: transferred bytes, precache size, repeat launch, stalled launch.
- [ ] Document proxy compression, first install, updates and what remains unverified on a physical iPhone. Commit.
