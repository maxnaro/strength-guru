# Self-hosting Strength Guru

The SvelteKit static web app and Dart API share one origin. The browser renders semantic HTML. Training data lives in SQLite on the server; the browser keeps an IndexedDB replica and a durable queue for offline set logging. Program editing and AI require connectivity. Each account has its own training database and browser replica. Sign-in uses OpenID Connect (OIDC). The first successful sign-in for each eligible identity creates a private account.

## Start

Requirements: Linux x86-64 and Docker Engine with Compose. The default setup runs workout tracking with AI disabled.

```sh
cp .env.example .env
# Set APP_ORIGIN and the OIDC settings described below.
docker compose up --pull always -d
docker compose logs -f app
```

Register a confidential web client at your OIDC provider. Enable authorization code flow with S256 PKCE and RS256-signed ID tokens. Set the exact callback URI to `<APP_ORIGIN>/api/v1/auth/callback` and assign eligible users to the client in your provider.

- Set `APP_ORIGIN` to the browser-facing HTTPS origin with no trailing slash.
- Set `OIDC_ISSUER` to the provider's discovery issuer and set `OIDC_CLIENT_ID` and `OIDC_CLIENT_SECRET` from the client registration. Keep the secret out of version control.
- Set `OIDC_OWNER_SUBJECT` to your account's immutable `sub` claim for this client. Obtain it from your provider's administration tools. Email addresses and usernames are separate claims.

Manage eligibility at your OIDC provider. Users can sign in directly, and the owner can also open the sync status strip and select **Account** to share a sign-in link. Each link expires after seven days and the first eligible recipient who redeems it gets a private account. Revoke an unused link from the same screen. Users return through the regular sign-in button. Strength Guru sign-out ends its app session. Use your provider's account chooser or sign out there to select another identity.

Forward your private HTTPS origin to `http://127.0.0.1:8080`. Only this loopback port is published; inference has no published port. If your proxy is itself containerized, connect it to the app's Docker network and forward to `app:8080`. Keep that network private. Retain the same hostname: browser data and its offline queue are scoped to the origin.

The proxy must preserve the app's security and cache headers. Keep `/api/v1` and the web frontend on the same origin. The Dart static handler serves `index.html` for extensionless app routes, while missing compiled assets and unknown `/api/` URLs remain 404. Disable buffering/compression for `/api/v1/jobs/*/events`; allow at least a 10-minute stream timeout. Allow backup uploads up to 64 MiB. Terminate trusted HTTPS even on the VPN: service workers and persistent browser features require a secure origin.

On iPhone, open the private HTTPS URL in Safari and use **Share → Add to Home Screen**. Open it online once and allow the application cache to finish installing before relying on offline startup. The first visit requires the server. Later launches can open the last verified account offline until its seven-day session expires. Reconnect to sign in or switch accounts. Signing out closes workouts across browser tabs. Pending edits stay on the device for the same account to sync after signing in again. Use separate browser profiles if other users can directly access your browser storage. iOS may remove website data; the server remains the durable copy of synchronized records.

## Import and backup

Export a SQLite backup from a legacy native app that supports schema v8. In the web app's About sheet choose Restore, select the file, review the program/session/set counts, then confirm. Schema v8 is supported. Older backups must first be opened and re-exported with a legacy version that supports schema v8.

Restore preserves training IDs, set targets, ordering and history, discards obsolete AI settings, and saves a recovery snapshot in `/data/backups` before replacing data. It changes the dataset generation. Other devices with pending edits retain those edits for export rather than applying them to the restored database.

Backup synchronizes the current browser first and refuses to export while it has pending edits. A server backup contains synchronized records; unsynchronized edits on other devices remain on those devices. Use the sync status strip to export pending changes as JSON, retry syncing, or resolve conflicts. “Keep my edit” explicitly overwrites a conflicting current version; “Use server version” discards that local operation after confirmation. Deleted references and dataset replacements may require exporting and discarding the retained operation.

Copy recovery snapshots off the server periodically. Stop the app before copying the entire training volume manually, or use the application backup endpoint for a consistent live snapshot. Do not copy only an active SQLite file while ignoring its WAL.

## AI and GPU checks

To enable AI, install an NVIDIA driver and configure NVIDIA Container Toolkit for Docker. The inference configuration targets an RTX 2070 with 8 GB VRAM.

```sh
docker compose -f compose.yaml -f compose.inference.yaml up --pull always -d
docker compose -f compose.yaml -f compose.inference.yaml logs -f app inference model-download
```

The first AI startup downloads the pinned 4.98 GB GGUF model and verifies its SHA-256. Interrupted downloads resume. The app starts while the model loads.

To return to app-only mode, run `docker compose up --pull always -d --remove-orphans`. This removes the inference and model-download containers and retains the named training and model volumes. Queued AI jobs wait until inference is enabled and ready.

The bundled model is `gemma-4-E4B-it-Q4_K_M.gguf`. It runs with an 8,192-token context and one inference slot. At startup llama.cpp fits GPU layer offload to available memory, targeting 2,048 MiB of free VRAM. Set `INFERENCE_VRAM_HEADROOM_MIB` in `.env` and recreate the inference container to change that target. With less VRAM available at startup, more layers can run on the CPU and generation can take longer. Offload is set at startup, so size the headroom for applications that may start later.

New program jobs validate the weekly schedule and each session before saving the draft. Session requests use compact week targets and try without model thinking first. If session validation fails, the retry enables thinking and explains what needs correction. Server logs include inference stage timings, retry attempts, and token counts when the endpoint provides them.

Generation, CSV interpretation and advisory fixes run as persistent jobs. Reopen jobs and completed results through **Sync → AI jobs and saved results** after navigating away or reopening Safari. Cancellation closes the active inference connection. Completed stages are checkpointed so server restart can resume work.

Program generation and advisory fixes use a snapshot of the account's exercise catalog. The model receives exercise names and muscle groups and can propose a new exercise when the catalog lacks a suitable match.

For new program generation, the server queries [Europe PMC](https://europepmc.org/RestfulWebService) for resistance-training reviews and gives the local model up to two excerpts as reference material. The request uses a preset query for the selected training goal. Your description, training history and account data stay local. If the host cannot reach Europe PMC over HTTPS or the lookup takes more than twelve seconds, program generation proceeds with its existing prompts.

```sh
nvidia-smi
docker compose -f compose.yaml -f compose.inference.yaml logs inference
curl -fsS http://127.0.0.1:8080/api/v1/health
```

Check the inference logs for CUDA device selection and GPU layer allocation, and monitor VRAM during a full program generation with the other GPU workloads active. Record prompt processing speed, generated tokens/second and total job duration.

To compare both generation paths with synthetic programs, run the benchmark from `server/` with a private connection to the llama.cpp endpoint. It reports job durations, per-stage metrics and plan checks as CSV. Run it during an idle period because it uses the same inference slot as the application.

```sh
dart run tool/benchmark-inference.dart --url http://127.0.0.1:18080 --rounds 3
```

For the E4B tuning pilot, run the same command against stock and tuned endpoints with these additional options. Use separate CSV and JSONL output paths for each run.

```sh
dart run tool/benchmark-inference.dart --url http://127.0.0.1:18080 \
  --generation new --rounds 1 --cases ../tool/gemma-pilot/data/heldout.jsonl \
  --mode knowledge --artifacts /tmp/stock-knowledge.jsonl > /tmp/stock-knowledge.csv
```

Repeat with `--mode production --research-cache /tmp/gemma-pilot-research.json` and fresh artifact paths. Share that cache across stock and tuned runs so each goal uses identical Europe PMC excerpts. Knowledge mode omits the coaching guidance and excerpts. Use the CSV to compare completion, retries, truncation, and latency. Sample peak VRAM on the RTX 2070 during each run.

Run `dart run tool/benchmark-inference.dart --url http://127.0.0.1:18080 --mode regression` against both endpoints to check CSV import fidelity and advisory repair.

Blind the JSONL plans and advisories before scoring. Give each scenario 0, 1, or 2 points per criterion for a material failure, partial success, or success. Score requested constraint adherence, progression over the whole block, fatigue management, sport specificity, and critique accuracy. For critique, compare findings with an independent review of the actual generated plan. Count failed generations and missed critical findings separately. Require a higher paired knowledge score, zero new critical failures, and no regressions in production completion, CSV fidelity, fixes, or GPU headroom before promotion.

Review exercise catalog reuse alongside constraint adherence. An exact catalog name and group should be reused when suitable. A new exercise is appropriate when the available entries cannot satisfy the request.

The runtime image/model revisions and checksum are pinned in the Dockerfile, Compose file and downloader. Update them together only after rerunning import/generation and memory checks. The API's inference URL/model are deployment configuration, not browser settings.

## Updates and rollback

Before upgrading from a single-profile release, sync each device when possible and export any pending edits as a fallback. Back up the whole stopped training volume. Configure the existing profile's owner as `OIDC_OWNER_SUBJECT` and keep the same app origin. The server adopts the original database and backup directory for that account. Other users start with their own exercise catalog and empty history.

Apply the browser update and close any remaining tabs or installed app windows running the old version. Relaunch online and sign in as the owner. When offered, import the old browser queue and drafts after confirming the data belongs to you. If the datasets differ, export the retained work for recovery. Keep the original browser site data through this step.

The volume now also holds the identity registry and the other accounts' databases. Save the entire stopped volume for disaster recovery. An in-app backup captures the signed-in account's training database. Before reverting to a single-profile release, save the upgraded volume separately and restore the original pre-upgrade volume.


```sh
docker compose up --pull always -d
```

For a GPU-enabled deployment, use the two-file startup command above for updates.

Browser updates wait until explicitly applied through the sync panel; finish syncing before reloading. The API uses `/api/v1`. Back up before deploying schema changes. For rollback, set `APP_IMAGE=macksmacks/strength-guru:sha-<full-commit-sha>` in `.env`, rerun the startup command for your setup, and restore the matching pre-upgrade backup. Keep the original native backup until you have verified the imported records.

## Publishing to Docker Hub

Create the public `macksmacks/strength-guru` repository on Docker Hub. In GitHub Actions, set the repository variable `DOCKERHUB_USERNAME` and the repository secret `DOCKERHUB_TOKEN` to a Docker Hub access token with push permission. The **Web and API** workflow publishes after both checks pass on `main`. Run it manually on `main` to retry or publish a commit whose push did not trigger Actions.

## Development and verification

To build and run the app from the checked-out source, use the local image explicitly.

```sh
docker build -t strength-guru:local .
APP_IMAGE=strength-guru:local docker compose up --pull never -d
```


The production frontend lives in `frontend/`, using Node 24.22.3, Svelte 5, SvelteKit 3, TypeScript and the static adapter. Its `index.html` fallback is served by the existing Dart API process. No Node process runs in the production container.

```sh
cd frontend
npm ci
npm run check
npm test
npm run build
cd ../server
dart pub get --enforce-lockfile
dart run tool/browser_fixtures.dart --check
dart analyze
dart test
```

Use Dart 3.14.0 for server checks. `server/tool/browser_fixtures.dart` generates the checked-in browser calculation fixtures by invoking the shared Dart progression queries against an in-memory database and the existing rep calculation functions. Review and regenerate those fixtures deliberately when domain behavior changes.

For frontend development, start the API with disposable data and a matching `APP_ORIGIN`, then run `npm run dev` from `frontend/`. Vite proxies `/api` and `/guide` to port 18765. Production builds are served by Dart from `frontend/build`; `npm run preview` alone has no API.

### Automated browser checks

```sh
cd frontend
npx playwright install chromium
npm run build
npm run test:browser
npm run test:perf
# Optional other engines after installing their browsers/dependencies:
TEST_BROWSER=firefox npm run test:browser
TEST_BROWSER=webkit npm run test:browser
```

The Playwright runner starts the real Dart server on loopback port 18765 with a temporary training directory and disabled inference. Its disposable OIDC provider uses the next port, 18766 by default. It refuses to reuse an existing server and deletes its temporary data on exit. It never connects to the deployed training profile. Set `DART_BIN` if Dart is outside `PATH`, `PLAYWRIGHT_BROWSERS_PATH` for an isolated browser cache, or `TEST_PORT` to use a different free port.

The suite covers direct route loads, semantic controls and accessibility, offline cache startup, queued logging across page closure/reload, reconnect deduplication, concurrent tabs, lost acknowledgements, origin rejection, missing-asset 404s and dialogs. Browser traces/screenshots are retained on failure. `npm run test:perf` seeds 103 weeks of history in a disposable dataset (4,635 sets), then repeats the performance scenario five times and writes a median/p95 summary under `test-results/performance/`. Performance checks emulate a mobile viewport at 10 Mbps and 50 ms latency, recording cold/cached readiness, actual DOM feedback time for 20 local saves, and raw/gzip/Brotli artifact sizes. Results are written to Playwright's test output with an offline screenshot. `frontend/build/build-metrics.json` also records build artifact sizes; compressed sizes are estimates, not a promise of the proxy's transfer encoding.

CI runs frontend checks and builds the static site once, then shares that build with parallel Chromium, Firefox and WebKit jobs. Each job installs its own browser and Ubuntu dependencies and uploads its results. The Chromium job also runs the seeded performance checks. Dart API checks, including the shared calculation fixture check, run alongside the frontend jobs. Deploy the private server with Docker Compose.

### Service worker and release checks

The built service worker remains at `/sw.js` with scope `/`, replacing the earlier Flutter worker at the same URL. App updates wait for explicit application in the sync panel; queued changes must be resolved first. Activation removes previous Strength Guru asset caches while leaving IndexedDB and OPFS untouched. The new browser replica uses a separate IndexedDB database, `strength-guru-replica`. This cutover assumes existing training data is already synchronized to the server; it does not import unsynchronized legacy Drift replicas. Keep the same public origin and export any legacy pending work before upgrading a browser that still contains it.

Retain `no-cache` for HTML, the worker and manifests. Content-hashed `/_app/immutable/` assets may use long-lived immutable caching. The worker excludes API and external guide routes from asset caching. First installation must finish online before offline startup can work.

Physical-device release checks remain necessary: iOS 18+ Safari and Home Screen mode, keyboard and safe areas, theme appearance, cached offline reload, full browser/app termination with an offline set, and reconnection without duplicate logging. Check scrolling and edit dialogs on a small device and a desktop. Record real RTX 2070 inference memory and generation timings separately; browser tests disable inference.

Acceptance targets: interactive Today screen within 5 seconds cold / 2 seconds cached at 10 Mbps and 50 ms RTT, with p95 local-save feedback below 100 ms. Chromium emulation measurements do not establish iPhone performance.

Measured local results and remaining release checks are recorded in [the frontend parity evidence](frontend-parity.md).

### Flutter cutover rehearsal

Build the staging image to serve Flutter at `/` and Svelte at `/legacy/`.
Rehearse with a disposable volume and a private HTTPS origin registered with
your OIDC provider.

```sh
docker build --target flutter-staging -t strength-guru:flutter-staging .
APP_IMAGE=strength-guru:flutter-staging docker compose up --pull never -d app
```

Start by running the pinned Svelte release on the rehearsal origin. With Svelte
open, log a set offline. Reconnect without clearing site data, switch the host
to the staging image, and apply the waiting update in the sync panel. Verify the
set appears in Flutter and synchronizes once. Repeat with a set saved in Flutter,
then switch back to the pinned Svelte image on the same volume and apply its
browser update. Confirm the set in Svelte. During staging, `/legacy/` can open
the shared account replica directly.

If you used the opt-in A/B image, open Flutter's sync panel and choose
**Recover comparison data** in the same browser profile and account. Saved job
IDs can be recovered into Flutter. Export any remaining workout commands. To
sync the archived workout queue, reopen the prior comparison image at the same
origin and use its original `/flutter/` client. After it syncs, return to the
staged image and verify the sets in Flutter.

Repeat the worker update and offline launch in Safari and Home Screen mode on a
physical iPhone. Record the result before switching the production image.

### Mobile frontend comparison

Build the opt-in image from the same commit for both frontends.

```sh
docker build --target comparison -t strength-guru:comparison .
APP_IMAGE=strength-guru:comparison docker compose up --pull never -d app
```

Rehearse on a separate Compose project and training volume with a private
HTTPS hostname and an OIDC client registered for that hostname. Sign in,
bookmark `/` for SvelteKit and `/flutter/` for Flutter, and open each online
once to initialize its local replica and install its service worker.

Log a set in one client, wait for sync, and verify it in the other. Repeat
with an edit and with an offline set that survives closing and reopening the
browser. Confirm that reconnecting records the set once. Check the keyboard,
scrolling, and past sessions on the phone before using the live account.

Before deploying the comparison image on the live hostname, sync pending
edits and back up the training volume. Apply the SvelteKit app update before
opening Flutter. Both clients use the same server account. Switch after
syncing when you want the last edits to appear in the other client. For
rollback, sync or export Flutter’s pending edits, use the SvelteKit bookmark,
and redeploy the previous image against the same volume.

Compare four similar workouts in SvelteKit, Flutter, Flutter, SvelteKit order
on the same phone. Note startup time, taps or mistakes, keyboard friction, and
which client you would choose for the next workout.
