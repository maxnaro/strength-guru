# Self-hosting Strength Guru

The Flutter web app and Dart API share one origin. Training data lives in SQLite on the server; the browser keeps an IndexedDB replica and a durable queue for offline set logging. Program editing and AI require connectivity. Each account has its own training database and browser replica. Sign-in uses OpenID Connect (OIDC). The first successful sign-in for each eligible identity creates a private account.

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

The proxy must preserve the app's security and cache headers. Keep `/api/v1` and the web frontend on the same origin. The Dart static handler serves `index.html` for extensionless app routes, while missing compiled assets and unknown `/api/` URLs remain 404. The app serves static files already compressed with Brotli or gzip, so let the proxy pass `Accept-Encoding` and `ETag` through unchanged. Do not let it rewrite or minify HTML or JavaScript: updates check file hashes and would never install. Disable buffering/compression for `/api/v1/jobs/*/events`; allow at least a 10-minute stream timeout. Allow backup uploads up to 64 MiB. Terminate trusted HTTPS even on the VPN: service workers and persistent browser features require a secure origin.

On iPhone, open the private HTTPS URL in Safari and use **Share → Add to Home Screen**. Open it online once and allow the application cache to finish installing before relying on offline startup. Choose light or dark before adding the app: iOS takes the launch image at that moment. The first visit requires the server. Later launches show the training data on the device first and check the session in the background, so a weak connection does not hold up the start. They can also open the last verified account offline until its seven-day session expires. Reconnect to sign in or switch accounts. Signing out closes workouts across browser tabs. Pending edits stay on the device for the same account to sync after signing in again. Use separate browser profiles if other users can directly access your browser storage. iOS may remove website data; the server remains the durable copy of synchronized records.

## Back up

Keep two kinds of backup.

**Each account's training data.** Sign in and choose **Profile → Backup**. The file holds that account's plans, exercises, logged sets and settings. It holds no sign-in accounts or invitations, and no body weight entries or appearance settings, which stay on the device. Every account needs its own backup.

**The whole server.** This covers all accounts and the sign-in registry. Stop the app and archive its volume:

```sh
docker compose stop app
docker compose run --rm --no-deps -T --entrypoint tar app -C /data -cf - . > strength-guru-data.tar
docker compose start app
```

Keep the archive private and off the server. To put it back, stop the app and replace the volume's contents. This deletes everything recorded since the archive was made.

```sh
docker compose stop app
docker compose run --rm --no-deps -T --entrypoint sh app -c 'cd /data && find . -mindepth 1 -delete && tar -xf -' < strength-guru-data.tar
docker compose start app
```

## Restore

Choose **Profile → Restore**, select the backup file, review the program, session and set counts, then confirm. It replaces the signed-in account's training data only. To move to a new server, sign in there and restore each account's own file. Saved AI jobs are not restored, and queued ones are cancelled.

To bring in data from a legacy native app, export a SQLite backup there and restore it the same way. Schema v8 is supported. Older backups must first be opened and re-exported with a legacy version that supports schema v8.

Backup synchronizes the current browser first and refuses to export while it has pending edits. A server backup contains synchronized records; unsynchronized edits on other devices remain on those devices. Use the sync status strip to export pending changes as JSON, retry syncing, or resolve conflicts. “Keep my edit” explicitly overwrites a conflicting current version; “Use server version” discards that local operation after confirmation. Deleted references and dataset replacements may require exporting and discarding the retained operation.

Copy recovery snapshots off the server periodically. Do not copy only an active SQLite file while ignoring its WAL.

## Import workout history

In the app, open **Profile → Import workout history** and choose a CSV export from Hevy (Profile → Settings → Export & Import Data) or Strong (Profile → Settings → Export Data). The web app needs a server connection and no pending changes to import. Column headings must be in English. Hevy dates must look like `28 Mar 2025, 17:29` and Strong dates like `2025-03-28 17:29:00`. Rows with other dates or invalid values are listed with their line numbers and left out.

Before importing you can change the weight unit, choose how each exercise name matches your exercise list, and check the totals. Strong exports often do not state a unit, so you must choose kg or lb. Pounds are converted to kilograms. RPE becomes reps in reserve as 10 − RPE, rounded down. Warmup sets are left out unless you include them, because the logger cannot mark them. Rows without reps, such as cardio and timed holds, are skipped, as are rest timer and note rows.

Each app and calendar year becomes one inactive block, for example `Hevy history 2025`, starting on the Monday on or before 1 January. Workouts on the same day share one session. Imported sets count in block reports, records and previous-set suggestions. The blocks have no planned exercises. The calendar marks trained days, and opening one lists its sets without editing controls.

You can import a newer export of the same history later. A set is recognised within its workout and exercise by its weight, reps and RPE, either as written in the export or converted to kilograms, so switching the unit of the source app does not by itself duplicate sets. A changed warmup marker, unit, exercise match or warmup option does not either. Sets you edited here stay edited, and sets you deleted stay deleted. Deleting a whole history block forgets this, so the next import restores it.

Imported sets are never rewritten. After the import, the app lists the sets that differ from what was imported and were left alone, and the sets it did not import because it could not tell whether they were new or changed. Those sets are not added to the block.

History blocks keep the dates of the workouts, so you cannot add, remove, move, clear or duplicate their weeks and days, or set their current week. You can rename, delete, activate or duplicate a history block, but not share it as a plan file. Deleting the active plan never activates a history block.

Known limits:

- Changed sets count as edits only when the warmups and the working sets of an exercise each have as many changed rows as missing ones. Otherwise all the changed rows are left out, including any new ones among them. A warmup that was never imported can cause this.
- With warmups left out, new or changed sets are left out when a warmup has the same values as a set imported earlier as a working set. Include warmups to import them.
- A set deleted in the source app and replaced by another in the same exercise and workout looks like an edit, so the replacement is listed but not added.
- While an export has a row that cannot be read, or a set without reps, changed rows in that exercise and workout are left out. A row whose date or exercise cannot be read has this effect on every workout in the file.
- Renaming an exercise in Hevy or Strong, or changing a workout's start time, makes its sets count as new.
- You can replace a unit the file states only when the whole file states the same one.
- A file separated by semicolons reads commas as decimal marks. If it also has numbers with decimal points, those rows are reported instead of imported.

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

Generation, CSV interpretation, advisory fixes and plan revisions run as persistent jobs. You can leave the screen or close the app while they run. The app shows a notice when a job finishes, or the next time you open it on the device that started the job. Find saved jobs and results under **Profile → Saved jobs**. Cancellation closes the active inference connection. Completed stages are checkpointed so server restart can resume work.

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

Read the [release notes](release-notes-1.0.0.md) and [back up](#back-up) before updating. The server and web app ship in one image, so one update covers both.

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


Flutter web lives in `apps/flutter/`. The Dart API serves its static build at
the same origin. The build uses Node 24.22.3 to bundle the browser replica
and the Python `brotli` module (`python3-brotli` on Ubuntu) to compress assets.

```sh
cd apps/flutter
npm ci
npm test
npm run build:replica -- "$PWD/build/replica"
REPLICA_BRIDGE="$PWD/build/replica/replica-bridge.js" ./tool/build_web.sh
cd ../../server
dart pub get --enforce-lockfile
dart analyze
dart test
```

Use Dart 3.14.0 for server checks. The Docker build downloads Flutter 3.50.4 and verifies its checksum; use the same version for local builds.

### Automated browser checks

With the web build in `apps/flutter/build/web` and the server dependencies installed:

```sh
cd apps/flutter
npx playwright install chromium
npm run test:browser
# Install the corresponding browser before running either command.
TEST_BROWSER=firefox npm run test:browser
TEST_BROWSER=webkit npm run test:browser
```

The runner starts Dart with a seeded temporary training directory, disposable
OIDC provider and disabled inference. Set `DART_BIN` if Dart is outside
`PATH`, `TEST_PORT` to change the default port 18765, or `TEST_WEB_ROOT` to
serve a different Flutter build. CI shares one Flutter build across Chromium,
Firefox and WebKit, splits each browser's tests into three shards, and retains
browser results. It installs the Flutter release pinned in the `Dockerfile`
directly on the runner. The Docker image itself is built only when publishing
from `main`.

### Updates and local data

Keep the same public origin when upgrading so existing browser replicas remain
available. Apply the waiting update from the sync panel after reviewing queued
changes. The worker at `/sw.js` replaces the app asset cache on activation.
It stores the app shell and the one renderer that browser uses, and an update
downloads only files whose content changed. The first update to this version
and updates to a new Flutter engine download every renderer once. The license page and archived-data recovery load
their files when first opened, so open them online.
IndexedDB and OPFS remain available. First installation needs a successful
online launch before offline startup works.

On a physical iPhone, check Safari and Home Screen launches, the keyboard and
safe areas, offline reload and synchronization of a set after termination and
reconnection.

### Recover a skipped image publish

If a main commit has no **Web and API** run, check the full squash commit message for CI skip directives copied from earlier commits. Remove those directives from future squash messages. Dependabot merges start this run themselves, but one that merges more than five minutes after its checks finish needs the command below. To publish the current main revision, run `gh workflow run test.yml --ref main` and wait for **Publish to Docker Hub** to succeed. Apply the published image with your existing Compose configuration. Check the running revision with `docker inspect --format '{{ index .Config.Labels "org.opencontainers.image.revision" }}' "$(docker compose ps -q app)"`.
