# Strength Guru 1.0.0 release notes

Strength Guru 1.0.0 is for lifters who run their own server: plan a block, log it at the gym, also with no signal, and see what to do next. AI stays optional.

## What is new

This list compares against commit `55c6d00`, the last published build before the 1.0.0 work.

### Getting started

- A new account picks a goal and training days, then a starter plan, a programme CSV, an AI draft, a history import or a blank block. The AI and CSV choices are disabled, with the reason, when AI is not running.
- 14 original starter plans for two to five days a week, covering strength, size and mixed goals, including a dumbbell-only and a body-weight plan. Preview weekly sets per muscle, progression, deload weeks and equipment before copying.

### Bringing your history

- Import a Hevy or Strong CSV export from **Profile → Import workout history**. You see workouts, sets, exercise matches, units and unreadable rows before anything is saved.
- Each app and year becomes a separate, inactive history block. Imported sets count in records, block reports and previous-set suggestions.
- Importing the same or a newer export again does not duplicate sets. Read the [limits of history import](self-hosting.md#import-workout-history) first.

### Training

- Load suggestions can be dismissed for one exercise in one session, use the last set before a deload, and say when your best set has not moved over three regular sessions.
- The weekly review can flag building fatigue and offer a deload. You preview it, accept it, and can undo it until the week has a completed set.
- Optional body weight makes load estimates for dips, pull-ups and chin-ups account for your own weight. It stays in the browser on that device: it is not synced, backed up or sent to AI. Signing out deletes it, after a confirmation. Export it first to keep it. See the [draft privacy review](body-weight-privacy.md).

### AI in the background

- You can leave any AI job running and keep using the app. A small bar says when a plan, import, fix or revision is ready, or if it failed. If you closed the app, the bar appears the next time you open it on the device that started the job.
- **Profile → Saved jobs** shows live status, and a failed job can be retried from there.

### Sharing

- **Share plan** writes a block to a file holding the schedule, exercise names, set targets and deload weeks, without logged sets, weights, dates or account details. **Import shared plan** previews it and creates an independent copy.

### Fixes and polish

- Copying or importing a plan keeps its deload weeks.
- Block report adherence no longer counts future sessions as missed, equal estimated 1RM values share a record, and an open report updates when sets change. See [training metrics](training-metrics.md).
- The calendar marks a day only when it has a completed set. Dumbbell loads say "per hand", an unsaved edit survives switching exercises, and touch targets are larger on narrow phones.
- Flutter is updated to 3.50.4, which fixes a renderer bug that could freeze Chrome on the loading logo.
- The light and dark button left the workout screen. The setting is in **Profile → Appearance**.
- The web app starts from the data on the device and checks the session in the background. It downloads and stores less, fetches only changed files in an update, and stops polling while hidden. On iPhone, it has launch images for light and dark mode.
- Short animations on page changes, saved sets and charts. They are off when your system asks for reduced motion.

## Upgrading

The database schema is unchanged (version 8), so there is no migration. The server and the web app ship in one image and are updated together. Do not mix versions.

1. On each device, open the app online and let pending changes sync. Export anything that will not sync.
2. Write down the revision you run now:
   ```sh
   docker inspect --format '{{ index .Config.Labels "org.opencontainers.image.revision" }}' "$(docker compose ps -q app)"
   ```
3. [Back up](self-hosting.md#back-up): an in-app backup for each account, and a copy of the whole stopped volume.
4. Run `docker compose up --pull always -d`. With AI enabled, use the two-file command in the [self-hosting guide](self-hosting.md#ai-and-gpu-checks).
5. On each device, choose **Apply app update** in the sync panel, then close other tabs and installed windows of the app.

A device that was offline during the upgrade keeps its unsent sets and sends them after it reconnects. A tab still running the old web app can keep logging against the new server. It shows history blocks as ordinary blocks, and the server refuses edits that would move their dates. Such a refused edit stays in the sync panel until you discard it.

## Rolling back

Set `APP_IMAGE=macksmacks/strength-guru:sha-<revision you wrote down>` in `.env` and run the startup command again. For commit `55c6d00` the tag is `sha-55c6d0022eca82843ea946eece1b96660d0d20b7`.

Because the schema is the same, the old server opens the upgraded data and also restores 1.0.0 backups. Every row is kept, including history blocks, deload weeks and settings it does not use. The old version differs in these ways:

- History blocks are ordinary blocks to it. It lets you move, clear or delete their days and weeks, which changes the dates of imported workouts. Leave them alone.
- A deload you accepted stays in the plan, but cannot be undone there.
- There is no history import, fatigue deload, starter plans, plan sharing or body weight. Body weight entries stay on the device.
- A browser still running the 1.0.0 web app against the old server can log sets normally. Accepting or undoing a deload is refused. An attempted history import is refused and stays pending, blocking plan edits until you discard it in the sync panel. A plan copied in this state loses its deload weeks and week-specific exercise changes, and two entries for the same exercise become one, sharing logged sets. Apply the app update before copying plans.

To return to the state before the upgrade instead, restore the volume copy from step 3. Everything logged since the upgrade is then lost. Restoring an in-app backup replaces only the signed-in account, and devices with unsent changes keep them for export without applying them.

## Supported platforms

| Platform | Status |
| --- | --- |
| Server | Docker image for Linux x86-64 |
| Web in Chromium | Tested automatically, with an emulated iPhone 16 screen and a desktop window |
| Web in WebKit | Tested automatically, with an emulated iPhone 16 screen and a desktop window |
| Web in Firefox | Tested automatically in a desktop window |
| Physical phones, Safari on iOS, Home Screen install | Not verified |
| Native iOS and Android builds | Not verified, and not part of this release |

Automated tests run browser engines on Linux. They are not tests of Safari or Chrome on a phone. The web app needs HTTPS, or `localhost`, and a current browser.

## Known limitations

- The [phone checklist](release-checklist-1.0.0.md) was not completed before release. First workout timing, Home Screen install, offline restart, reconnecting, backup and app update have not been checked on a physical phone.
- Editing plans, importing, restoring and AI need a connection. Only logging works offline.
- Offline use needs one earlier online launch and lasts until the seven-day session expires.
- History import was tested with synthetic files, not with real Hevy or Strong exports. It reads English column headings only.
- In the web app, a refused deload accept or undo shows a general "Could not save the change" message, not the reason.
- AI-generated plans do not mark their deload weeks.
- AI notices appear only inside the app, not as phone notifications. Jobs saved before upgrading are not announced; find them in Saved jobs. A weekly interpretation is lost if the app closes before it finishes.
- AI needs your own NVIDIA GPU server. Nothing else depends on it.
- Body weight is per device. Clearing browser data or signing out deletes it.
- Fatigue guidance and plateau notes need three comparable weeks or sessions, and are training hints, not medical advice.
- There is no Apple Health or Apple Watch support.
- Speed and animation smoothness have not been measured on a physical phone.

## How the upgrade was checked

A synthetic two-account installation was created with the server at `55c6d00` and then opened with the new server: every table was unchanged. Old and new backups were restored across both versions, and the browser's sync code was run with unsent changes across the change of server. `server/test/upgrade_test.dart` repeats the parts that need only the new server. No Docker image upgrade and no real browser was part of this check.
