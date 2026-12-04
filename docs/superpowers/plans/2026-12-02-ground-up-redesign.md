# Ground-up Frontend Redesign Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the whole SvelteKit UI with the sharp, utilitarian "paper and ink" app described in the spec. The app opens on today's session, ready to log. The data layer is unchanged.

**Architecture:** New UI lives in `src/lib/ui` (primitives), `src/lib/screens` (screen components) and `src/routes` (one route per screen). It talks to the existing `Training` store, `AccountConnection` and `accountApi` through one app context. New pure logic goes in new `src/lib/domain/*.ts` modules with Vitest tests: session view, history analytics, and the plan model with its adapters. Old components are deleted at the end.

**Tech Stack:** SvelteKit 3.4, Svelte 5.59, Vite 8, Vitest 5, Playwright 1.58, `@axe-core/playwright`, `idb`. The Dart server serves the static build.

**Spec:** `docs/superpowers/specs/2026-12-02-ground-up-redesign-design.md`. Read it before any task. It holds every visual value, every screen layout and the decisions listed under "Resolved after the builder check".

## Global Constraints

- Every element has `border-radius: 0`. No pills, chips, gradients or soft shadows. The only shadow is B5's `2px 2px 0` in ink.
- Fonts:
  - Barlow 400/500/600 for body text.
  - Barlow Condensed 500/600/700 for titles, exercise names, buttons, labels and all table and input numerals. Titles, names, buttons and labels are UPPERCASE.
  - `font-variant-numeric: tabular-nums` on `body`.
- Light tokens: paper `#f4f2ec`, ink `#1a1a1a`, dim `#6a675f`, rule `#cfcbc0`, tint `#e9e6dd`, field `#ffffff`, signal `#e84800`.
- Dark tokens: paper `#141311`, ink `#ece8de`, dim `#8f8a7e`, rule `#2e2c27`, tint `#1d1c19`, field `#1d1c19`, signal `#ff4f00`.
- Signal orange is used only for target ticks and warning markers. Never for text, never decoration.
- Primary button: full-width ink fill, paper text, Barlow Condensed caps 18px. At most one per screen.
- Secondary button (B5): 1.5px ink outline, transparent fill, `box-shadow: 2px 2px 0 var(--ink)`, 40px tall, caps label. This is the only secondary button style in the app.
- Touch targets are at least 44px. WCAG A/AA in both themes.
- Theme: `data-theme` on `<html>`, localStorage key `sg-theme` with values `light | dark | auto`. The default is `auto`. Keep updating `meta[name=theme-color]` (paper colour).
- Phone gutter 14px. Desktop content max width 640px, centred. No sidebars.
- Program commands need a connection and an empty outbox. Show the thrown message, don't hide it.
- Logging commands (`getOrCreateSessionLog`, `upsertSetEntry`) are optimistic. Local-save feedback must stay p95 < 100ms.
- Do not change `src/lib/data/*`. In `src/lib/domain/training.ts`, the only allowed change is exporting `volumeLimits` (Task 7).
- Commits use conventional commits, with no agent attribution trailers.

## Review Focus

1. **Editing a plan while workout sets are still queued.** Program commands throw "Resolve pending workout changes before editing programs." The editor must show that message and leave the plan unchanged. Test: Task 9, `plan-edit.spec.ts` "blocks plan edits while sets are pending".
2. **An exercise with no target and no history.** It falls back to 3 sets prefilled weight 0, reps 8, RIR 2 *(my call for the missing-target defaults)*, with no NaN values. Test: Task 3, `session.test.ts` "defaults when no target and no history".
3. **Opening the app before the block starts or after it ends** (`todayKey` returns null). The app shows the starts-soon or complete state with a link to the nearest session, and no crash or blank page. Test: Task 4, `session.spec.ts` "shows block complete when today is past the block".
4. **History for an exercise logged in one session only, or only in deload weeks.** Change % is null and shows as "—", and the chart shows one point or the "No data in range" text. Test: Task 10, `history.test.ts` "single session and deload-only".
5. **Returning from Swap or Guide with unsaved set inputs.** The typed weight and reps are still there, on the same set. Test: Task 13, `swap.spec.ts` "keeps unsaved inputs across guide".

---

## File Structure

```
frontend/static/
  fonts/Barlow-{400,500,600}.woff2, BarlowCondensed-{500,600,700}.woff2   (new; remove InstrumentSans, FragmentMono)
  licenses/Barlow-OFL.txt                                                  (new; remove the two old OFL files)
  logo.svg, app-icon.svg (replaced), manifest.json (colours)
frontend/src/
  app.css                          tokens, @font-face, base element styles (rewritten)
  app.html                         theme bootstrap script (modified)
  lib/app/context.ts               AppContext: training, account, session, api, run, error, aiAvailable
  lib/app/theme.ts                 getTheme/setTheme/applyTheme
  lib/app/jobs.ts                  AI job start/poll/resume (moved from TrainingApp)
  lib/domain/session.ts (+test)    session view, prefill, first open set
  lib/domain/history.ts (+test)    per-exercise sessions, series, index rows
  lib/domain/plan-model.ts (+test) PlanView, fromDraft/fromReplica, setsPerMuscle
  lib/domain/plan-adapters.ts (+test) DraftEditor, ReplicaEditor (PlanEditor interface)
  lib/ui/   Button, Segmented, ScreenHeader, LinkRow, WarnBar, Logo, Spark, Chart, Field, Confirm
  lib/screens/session/   Session, ExerciseBlock, SetTable, CalendarDrop, SyncIndicator, Menu
  lib/screens/plan/      PlanEditor, MuscleCheck, DaySwitcher, ExerciseRow, WeekTable, PlanSection, Warnings
  lib/screens/history/   HistoryIndex, ExerciseHistory
  lib/screens/new/       NewPlan, Describe, Import
  lib/screens/           Plans, Swap, Guide, Settings, Invitations, Sync, Gate (sign-in/empty/loading/legacy)
  routes/+layout.svelte (+layout.ts)   account gate, context provider, desktop top bar
  routes/+page.svelte                  session
  routes/{plan,plan/review,plans,new,new/describe,new/import,history,history/[exercise],swap,guide,settings,settings/invitations,sync,invite}/+page.svelte
  routes/{today,log,meso,generate,import}/+page.ts   redirects
server/lib/application.dart        safeReturn prefix allowlist
frontend/tests/                    helpers.ts updated; specs rewritten per task
```

Deleted in Task 17: `src/lib/components/*` (AccountShell, AppShell, GenerateView, Icon, ImportView, LogView, MesoView, Plate, SetRow, Sheet, Stepper, TodayView, TrainingApp, material-icons.ts), `static/icon.png` *(only once the logo SVG has replaced it everywhere, including the `/icon.png` test check)*, `docs/redesign/`.

---

### Task 1: Visual foundation (tokens, fonts, logo, primitives)

**Files:**
- Create: `frontend/static/fonts/Barlow-400.woff2`, `Barlow-500.woff2`, `Barlow-600.woff2`, `BarlowCondensed-500.woff2`, `BarlowCondensed-600.woff2`, `BarlowCondensed-700.woff2`, `frontend/static/licenses/Barlow-OFL.txt`, `frontend/static/logo.svg`
- Modify: `frontend/src/app.css` (rewrite), `frontend/src/app.html`, `frontend/static/app-icon.svg`, `frontend/static/manifest.json`
- Create: `frontend/src/lib/app/theme.ts`, `frontend/src/lib/app/theme.test.ts`, `frontend/src/lib/ui/{Button,Segmented,ScreenHeader,LinkRow,WarnBar,Logo,Field,Confirm}.svelte`

**Interfaces:**
- Produces:
  - `type Theme = "light" | "dark" | "auto"`
  - `getTheme(): Theme` reads `sg-theme`. A missing or invalid value gives `"auto"`, and the read is wrapped in try/catch.
  - `setTheme(t: Theme): void` stores the value and applies it.
  - `applyTheme(t: Theme): void` sets `document.documentElement.dataset.theme` to `light` or `dark`, resolving `auto` through `matchMedia("(prefers-color-scheme: dark)")`, and updates `meta[name=theme-color]` to the paper token.
  - CSS custom properties `--paper --ink --dim --rule --tint --field --signal`.
  - Components:
    - `<Button variant="primary" | "secondary" type? disabled? onclick>`. Secondary is the B5 style.
    - `<Segmented options={{value, label}[]} bind:value label>`, a radiogroup.
    - `<ScreenHeader back?={href} title sub? right? snippet>`.
    - `<LinkRow href? onclick? label detail? chevron?>`, a full-width tappable row.
    - `<WarnBar>` (snippet).
    - `<Logo size={number} wordmark?={boolean}>`, inline SVG coloured `currentColor`.
    - `<Field label bind:value type inputmode? min? max? step?>`.
    - `<Confirm open title message confirmLabel onconfirm oncancel>`, using a native `<dialog>`.

- [ ] **Step 1: Write the failing test** `frontend/src/lib/app/theme.test.ts`:
  - `getTheme()` returns `"auto"` when storage is empty.
  - It returns `"auto"` when storage holds `"blue"`.
  - It returns `"dark"` after `setTheme("dark")`.
  - `applyTheme("auto")` with a mocked dark `matchMedia` sets `dataset.theme === "dark"`.

  Use Vitest's `jsdom` environment via `// @vitest-environment jsdom` *(add `jsdom` as a devDependency if it's not present)*.
- [ ] **Step 2: Run** `cd frontend && npx vitest run src/lib/app/theme.test.ts`. Expected: FAIL, module not found.
- [ ] **Step 3: Implement `theme.ts`.** Add the inline bootstrap in `app.html` `<head>` that runs the same logic before paint (read `sg-theme`, resolve auto, set `data-theme`).
- [ ] **Step 4: Run the test again.** Expected: PASS.
- [ ] **Step 5: Fonts.** Download Barlow and Barlow Condensed from the upstream OFL release (github.com/jpt/barlow, `fonts/woff2`). Use the latin subset if available; otherwise the full woff2 files are fine. Copy the OFL text to `static/licenses/Barlow-OFL.txt`.
- [ ] **Step 6: Rewrite `app.css`.**
  - `@font-face` for the six files.
  - Tokens under `:root, [data-theme=light]` and `[data-theme=dark]`, with the values from Global Constraints.
  - `* { border-radius: 0 }`.
  - Base styles for `body` (paper background, ink text, Barlow 15px/1.3), `h1` (Barlow Condensed 700 caps 24px), `h2` (Barlow Condensed 700 caps 19px), `table`, `th` (12px caps dim), `td` (Barlow Condensed 600 18px), `input` and `select` (1.5px ink border, field background, Barlow Condensed 600 18px, min-height 36px), `:focus-visible` (2px ink outline, offset 2px), and `.sr-only`.
  - No component-specific classes in `app.css`.
- [ ] **Step 7: Logo.**
  - **Source:** `static/icon.png`, the owner's new logo (1026×1398 RGBA). The outside and the handle hole are transparent, the kettlebell body is opaque black, and the "STRENGTH GURU" letters are opaque white.
  - **Trace** to a single-path `static/logo.svg`, viewBox `0 0 1026 1398`, with the body as `fill="currentColor"`, using `fill-rule="evenodd"`. The letters and the handle hole must be **holes** in the path, so the background shows through. That way the same SVG reads correctly on paper (ink body) and in dark mode (paper-coloured body).
    - To get the bitmap: threshold the alpha channel to get the body plus letters, then subtract the white letter pixels, for example `python3 -I` with PIL.
    - Then run `potrace -s --flat`. If potrace is unavailable, ask the owner for the vector source.
  - `Logo.svelte` inlines that path.
  - `app-icon.svg` becomes a 512×512 paper `#f4f2ec` square, with no rounding and the logo path centred at about 70% height in ink.
  - In `manifest.json`, set `background_color` and `theme_color` to `#f4f2ec`.
  - Keep `icon.png` until Task 17. `browser.spec.ts` requests `/icon.png`; point that check at `/logo.svg` in Task 17 before deleting the PNG.
- [ ] **Step 8: Build the primitives** listed in Interfaces. Each uses only the tokens. Button secondary: `border:1.5px solid var(--ink); box-shadow:2px 2px 0 var(--ink); height:40px; padding:0 14px;`; `:active` translates by 2px and drops the shadow.
- [ ] **Step 9: Run** `npm run check`. Expected: 0 errors. (The old components still compile; their look will be broken until they're replaced. That's expected on this branch.)
- [ ] **Step 10: Commit.** `git commit -m "feat(frontend): add paper-and-ink tokens, Barlow fonts, logo and UI primitives"`

### Task 2: App context, layout gate and route shell

**Files:**
- Create: `frontend/src/lib/app/context.ts`, `frontend/src/lib/screens/Gate.svelte`, `frontend/src/lib/screens/session/Menu.svelte`
- Modify: `frontend/src/routes/+layout.svelte`, `frontend/src/routes/+layout.ts`
- Test: `frontend/tests/helpers.ts`, `frontend/tests/auth.spec.ts`, `frontend/tests/account-switch.spec.ts`

**Interfaces:**
- Consumes: `AccountConnection`, `accountApi`, `cachedSession`, `rememberSession`, `AccountSession` from `$lib/data/account`; `Training` from `$lib/data`; `adoptLegacyDrafts`, `legacyDrafts`, `accountDrafts` from `$lib/domain/drafts`. Reuse the session, sign-in, sign-out, invite-fragment and legacy logic from `AccountShell.svelte` (move it; don't rewrite it).
- Produces:
  ```ts
  interface AppContext {
    training: Training; account: AccountConnection; session: AccountSession;
    api<T = any>(path: string, method?: string, body?: unknown): Promise<T>;   // accountApi wrapper
    run(fn: () => Promise<unknown>): Promise<boolean>;  // sets error store on throw, returns success
    error: Writable<string>;                            // shown in a role=alert bar with "Dismiss error"
    aiAvailable: Readable<boolean>;                     // ai/status polling: 15s while visible+online, false on offline
    drafts: ReturnType<typeof accountDrafts>;
    signOut(): Promise<void>;
  }
  setAppContext(ctx: AppContext): void; getAppContext(): AppContext;   // Svelte setContext/getContext, key "sg-app"
  ```
  - `Menu.svelte` props `{open: boolean, onclose: () => void}`. The ink panel slides in from the right, with `<Logo size={40} wordmark>` at the top. Links: New plan `/new`, Edit plan `/plan`, Plans `/plans`, History `/history`, Settings `/settings`. Each link has a one-line description (copy from the spec's ≡ menu section).
  - Gate states, all rendered by `Gate.svelte` as L3 screens (logo 150px, wordmark, message, one primary button):
    - checking session ("Checking your session…")
    - signed out ("Sign in")
    - invite incomplete ("This invitation link is incomplete.")
    - accept invite ("Sign in to accept your invitation.")
    - legacy adoptable (Adopt / "Continue without importing")
    - loading ("Opening your training data…")
    - load error (Retry)
  - Desktop (min-width 720px): a top bar shows `<Logo size={24} wordmark>` at the left and the menu links as text on the right. The phone hides the bar; screens show ≡ instead.
- [ ] **Step 1: Update `tests/helpers.ts`.**
  - `ready(page, path = "/")` → `goto(path)`, then expect `[data-sync-state="synced"]` to be attached, then expect `main h1` to be visible.
  - `monday(page)` → `goto("/?w=0&d=0")` and expect `main h1` to contain "Mon".
  - Keep `replica()` and `offlineReady()` unchanged.
- [ ] **Step 2: Update `auth.spec.ts` and `account-switch.spec.ts`.**
  - Buttons stay "Sign in" and "Sign out".
  - "Account" button → the `/settings` link "Sign out".
  - "Import previous app data" heading → the "Adopt" button on the legacy gate.
  - "No active mesocycle." → "No active plan."
  - The "Sync and pending changes" dialog → the `/sync` page heading "Sync".
- [ ] **Step 3: Run** `npm run build && npx playwright test tests/auth.spec.ts`. Expected: FAIL.
- [ ] **Step 4: Implement** `context.ts`, the layout (the gate, then `setAppContext`, `training.initialize()` on mount, the error bar, the desktop bar) and `Gate.svelte`.
- [ ] **Step 5: Run** `npx playwright test tests/auth.spec.ts tests/account-switch.spec.ts`. Expected: PASS for the gate flows. Steps that need later screens are marked `test.fixme` with the task number that restores them.
- [ ] **Step 6: Commit.** `git commit -m "feat(frontend): add app context, sign-in gate, menu and desktop bar"`

### Task 3: Session domain (pure)

**Files:**
- Create: `frontend/src/lib/domain/session.ts`, `frontend/src/lib/domain/session.test.ts`

**Interfaces:**
- Consumes: `plan`, `target`, `entries`, `session`, `todayKey`, `truth`, `list`, `days`, `label` from `./training`.
- Produces:
  ```ts
  type Prefill = { weight: number; reps: number; rir: number };
  type SetView = { index: number; entry: Row | null; done: boolean; prefill: Prefill; targetReps: number | null; targetRir: number | null };
  type SessionExercise = { exercise: Row; slotId: string; sets: SetView[]; done: number; total: number };
  sessionView(t: Tables, meso: Row, week: number, day: number, extra: Record<string, number>): SessionExercise[];
  firstOpenSet(view: SessionExercise[]): { slotId: string; index: number } | null;
  previousSetIndex(t: Tables): Map<string, Row>;   // exercise_id -> latest done set_index 0 entry by logged_at
  dayTitle(t: Tables, meso: Row, day: number): string;   // label || days[day]
  nearestSession(t: Tables, meso: Row): { week: number; day: number } | null;   // first non-rest day in block, or last
  ```
  - Prefill order, per the existing SetRow logic: `entry ?? recent(same slot, lower index, done) ?? previous(exercise) ?? target`. Weight falls back to 0. Reps fall back to `target.reps[i] ?? 8`, and RIR to `target.rir[i] ?? 2`.
  - Set count = `target(...)?.reps.length ?? 3`, plus `extra[slotId] ?? 0`.
- [ ] **Step 1: Write failing tests.** Build a fixture Tables in the test with one meso, two slots, targets and entries. Cases:
  - `"prefills from entry, then earlier set, then previous session, then target"`, with four assertions on exact values.
  - `"defaults when no target and no history"`: total 3, prefill `{weight:0, reps:8, rir:2}`.
  - `"extra sets append"`: `extra={s1:1}` gives total = targets + 1.
  - `"firstOpenSet skips done sets and completed exercises"`.
  - `"firstOpenSet null when all done"`.
  - `"nearestSession returns first training day"`.
- [ ] **Step 2: Run** `npx vitest run src/lib/domain/session.test.ts`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `npx vitest run src/lib/domain/session.test.ts`. Expected: PASS.
- [ ] **Step 5: Commit.** `git commit -m "feat(frontend): add session view selectors"`

### Task 4: Session screen (home)

**Files:**
- Create: `frontend/src/lib/screens/session/{Session,ExerciseBlock,SetTable,CalendarDrop,SyncIndicator}.svelte`
- Modify: `frontend/src/routes/+page.svelte`, `frontend/src/routes/+page.ts`
- Create: `frontend/src/routes/{today,log,meso}/+page.ts` (redirects)
- Test: `frontend/tests/session.spec.ts` (new), plus updates to `browser.spec.ts`, `restart.spec.ts`, `storage-integrity.spec.ts`, `performance.spec.ts`, `online-retry.spec.ts` for the logging selectors

**Interfaces:**
- Consumes: `getAppContext()` (Task 2); `sessionView`, `firstOpenSet`, `dayTitle`, `nearestSession` (Task 3); `Button`, `Menu`.
- Produces:
  - URL params `/?w=<week>&d=<day>&set=<slotId>:<index>`. The meso is the active one (or `?meso=<id>`).
  - Unsaved inputs are stored in a module-level `Map<string, Prefill>` in `Session.svelte`'s `<script module>`, keyed `"<mesoId>:<w>:<d>:<slotId>:<index>"`, so they survive navigating to `/swap` and `/guide` (Task 13).
  - Accessible names:
    - inputs: `aria-label` "Weight (kg)", "Reps", "RIR"
    - log button: "Log set N"
    - logged-row edit button: "Edit saved set N"
    - row header: "Set N"
    - day buttons: "Previous day", "Next day"
    - calendar toggle: "Open calendar"
    - action buttons: "Swap", "Guide", "+ Set"
  - `SyncIndicator` is always rendered as `<a href="/sync" data-sync-state="synced" | "pending" | "offline" | "conflict">`.
    - Visible text only when not synced: "Offline · N", "N pending" or "N to review".
    - When synced it has an sr-only "Synced" and no visible text.
    - State is derived from `$training`: `conflicts.length` → conflict, `pending > 0` → pending (offline if not connected), not connected → offline.
- [ ] **Step 1: Write `tests/session.spec.ts`:**
  - `"opens on today with first open set ready"`: after `ready()`, the "Log set 1" button is visible and the Weight (kg) input is prefilled.
  - `"logs a set and advances"`: fill Reps 7, click Log set 1. Row "Set 1" shows 7, and "Log set 2" is visible.
  - `"edits a saved set"`.
  - `"next and previous day"`.
  - `"calendar jumps to a day and shows a check after logging"`.
  - `"shows block complete when today is past the block"`: use `page.clock.setFixedTime` beyond start_date + num_weeks*7 days, expect the text "Block complete" and a link to the nearest session.
  - `"redirects old paths"`: `/today`, `/log?week=0&day=0` and `/meso` land on `/`, keeping the week/day query.
- [ ] **Step 2: Run** `npm run build && npx playwright test tests/session.spec.ts`. Expected: FAIL.
- [ ] **Step 3: Implement the screens.** Layout and copy are in the spec's "Session (home, `/`)" section.
  - **Header:** plan name and "W<n> ▾" (the calendar toggle), then ≡ and `SyncIndicator`.
  - **Day line:** ‹ "<Mon> · <label>" ›. This is the page `h1`.
  - **Exercises:** one `ExerciseBlock` per exercise. Only the open one shows `SetTable`, the primary Log button and the B5 row: Swap and Guide on the left, + Set on the right.
  - **Logging:** `getOrCreateSessionLog` then `upsertSetEntry`, with the payloads from the existing `saveSet` (copy `TrainingApp.svelte` lines 374-395). After logging, clear `set=`, so `firstOpenSet` picks the next set. An exercise is complete when `done === total`; it collapses and the next exercise opens.
  - **Validation:** weight 0–500 step 2.5, reps integer 1–50, RIR select 0–5. Invalid input shows `role=alert` with the existing message text.
  - **CalendarDrop:** a week list for every week of the block. Each row shows the day, the label (or Rest), and ✓ when any set is done. Today's row is inverted. Tapping a row sets `w`/`d` and closes the list.
  - **States:** rest day ("Rest" plus a link to the next training day); `todayKey` null (spec copy "Starts <date>" / "Block complete" plus a link to `nearestSession`); no active meso (Gate-style L3 screen "No active plan." with a primary "New plan" button to `/new`).
- [ ] **Step 4: Update the logging selectors** in `browser.spec.ts`, `restart.spec.ts`, `storage-integrity.spec.ts`, `performance.spec.ts` and `online-retry.spec.ts` to the accessible names above. Remove the Rep Calculator and Plate calculator steps from `browser.spec.ts`; that feature is cut.
- [ ] **Step 5: Run** `npx playwright test tests/session.spec.ts tests/restart.spec.ts tests/storage-integrity.spec.ts`. Expected: PASS.
- [ ] **Step 6: Run** `npm run test:perf`. Expected: local-save p95 < 100ms and cold readiness < 5000ms.
- [ ] **Step 7: Commit.** `git commit -m "feat(frontend): rebuild the session screen as the home page"`

### Task 5: Sync screen

**Files:**
- Create: `frontend/src/lib/screens/Sync.svelte`, `frontend/src/routes/sync/+page.svelte`
- Test: `frontend/tests/browser.spec.ts` (conflict and pending sections)

**Interfaces:**
- Consumes: `$training.{connected, pending, conflicts, error}`, plus `training.sync()`, `training.exportPending()`, `training.keepLocal(id)` and `training.discard(id)`.
- Produces:
  - Page `h1` "Sync".
  - Status line: "Online" or "Offline", plus "N changes waiting".
  - The "Waiting to send" list comes from `JSON.parse(await training.exportPending())`. Each row shows the type in readable form (e.g. "Set · Zercher Squat 100×8") and the time.
  - Buttons:
    - "Retry now" calls `sync()`.
    - "Export pending" downloads `strength-guru-pending.json`.
    - Per conflict, a `WarnBar` describing it, plus B5 buttons "Keep this device" (`keepLocal`) and "Keep other" (`discard`).
      - "Keep this device" is disabled for the codes `program_changed`, `dataset_changed`, `deleted_reference` and `result_unconfirmed`.
      - For `result_unconfirmed`, "Keep other" reads "Acknowledge saved result".
      - Discarding goes through `Confirm`.
- [ ] **Step 1: Update the browser.spec conflict test.** "Use server version" → "Keep other". Navigate via `[data-sync-state="conflict"]`.
- [ ] **Step 2: Run it.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `npx playwright test tests/browser.spec.ts -g "conflict|pending"`. Expected: PASS.
- [ ] **Step 5: Commit.** `git commit -m "feat(frontend): add sync status page with conflict review"`

### Task 6: Plans list and Duplicate/Blank creation

**Files:**
- Create: `frontend/src/lib/screens/Plans.svelte`, `frontend/src/routes/plans/+page.svelte`
- Test: `frontend/tests/program-workflows.spec.ts` (mesocycle lifecycle part)

**Interfaces:**
- Consumes: commands `activateMeso {id}`, `renameMeso {id, name, newName}`, `duplicateMeso {id, name, newName}`, `deleteMeso {id}`, `createMeso {name}`.
- Produces:
  - A reusable `NameDialog` inside `Plans.svelte`, exported as `<NameDialog open title value onsave>`. Task 11 uses it for Duplicate and Blank.
  - Plans rows in U2 style: name, "N weeks", and "Active" for the active plan. Tapping a row activates that plan.
  - Each row has a "⋯" (aria-label "Manage <name>") that reveals Rename, Duplicate and Delete as B5 buttons. Delete goes through `Confirm`.
- [ ] **Step 1: Rewrite the lifecycle test in `program-workflows.spec.ts`** (create, rename, duplicate, activate, delete) against `/plans`. The dialog title "Mesocycles" → page `h1` "Plans".
- [ ] **Step 2: Run it.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run it.** Expected: PASS.
- [ ] **Step 5: Commit.** `git commit -m "feat(frontend): add plans list"`

### Task 7: Plan model (pure)

**Files:**
- Create: `frontend/src/lib/domain/plan-model.ts`, `frontend/src/lib/domain/plan-model.test.ts`
- Modify: `frontend/src/lib/domain/training.ts`. Extract the `mev`/`mrv` maps used inside `validateVolume` into `export function volumeLimits(experience: string, goal: string): Record<string, {min: number; max: number}>`, and make `validateVolume` call it. Behaviour must not change; the existing `selectors.test.ts` must still pass.

**Interfaces:**
- Consumes: `plan`, `program`, `target`, `label`, `list`, `truth`, `exportPlan`, `normalizePlan`, `volumeLimits`.
- Produces:
  ```ts
  type WeekTarget = { weekIdx: number; reps: number[]; rir: number[] };
  type PlanExercise = { key: string; exerciseId: string | null; name: string; group: string; weeks: WeekTarget[] };  // key = slotId (replica) or "d<day>e<index>" (draft)
  type PlanDay = { dayIdx: number; label: string; exercises: PlanExercise[] };   // rest day = exercises.length 0
  type PlanView = { name: string; numWeeks: number; deloadWeeks: number[]; currentWeek: number | null; days: PlanDay[]; experience: string; goal: string };
  fromDraft(review: Row): PlanView;                       // normalizePlan shape
  fromReplica(t: Tables, meso: Row): PlanView;            // uses plan() for week 0 per day so day overrides apply; weeks[] from target() for every week
  setsPerMuscle(p: PlanView, weekIdx = 0): { muscle: string; sets: number; min: number; max: number; flag: "low" | "high" | null }[];
  weeklySets(e: PlanExercise, numWeeks: number): number[];   // reps.length per week; 0 where missing
  ```
- [ ] **Step 1: Write failing tests:**
  - `"fromDraft maps days, exercises and week targets"`
  - `"fromReplica applies day override for week 0"`
  - `"setsPerMuscle sums sets per group and flags low/high against volumeLimits"`, with exact numbers from the fixture
  - `"weeklySets has one entry per week, zeros where no target"`
  - `"volumeLimits matches previous validateVolume thresholds"`: the existing `validateVolume` output for a fixture is unchanged
- [ ] **Step 2: Run** `npx vitest run src/lib/domain/plan-model.test.ts src/lib/domain/selectors.test.ts`. Expected: FAIL (new), PASS (existing).
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run both test files.** Expected: PASS.
- [ ] **Step 5: Commit.** `git commit -m "feat(frontend): add plan view model and per-muscle volume"`

### Task 8: Plan editor adapters (pure + commands)

**Files:**
- Create: `frontend/src/lib/domain/plan-adapters.ts`, `frontend/src/lib/domain/plan-adapters.test.ts`

**Interfaces:**
- Consumes: `PlanView`, `fromDraft`, `fromReplica` (Task 7); `progression`, `importTarget`; `findOrCreateExerciseByName`; and the command payloads listed in the spec builder-check section and below.
- Produces:
  ```ts
  interface PlanEditor {
    readonly kind: "draft" | "replica";
    view(): PlanView;
    rename(name: string): Promise<void>;
    setNumWeeks(n: number): Promise<void>;
    toggleDeload(weekIdx: number): Promise<void>;
    deleteWeek(weekIdx: number): Promise<void>;
    setCurrentWeek?(weekIdx: number): Promise<void>;             // replica only
    renameDay(dayIdx: number, label: string | null): Promise<void>;
    swapDays(a: number, b: number): Promise<void>;
    duplicateDay(from: number, to: number): Promise<void>;
    clearDay(dayIdx: number): Promise<void>;
    addExercise(dayIdx: number, exercise: { name: string; group: string }): Promise<void>;
    removeExercise(dayIdx: number, key: string): Promise<void>;
    moveExercise(dayIdx: number, key: string, toIndex: number): Promise<void>;
    setTarget(dayIdx: number, key: string, weekIdx: number, reps: number[], rir: number[], scope: "week" | "forward"): Promise<void>;
    fillDown(dayIdx: number, key: string, fromWeek: number): Promise<void>;   // copies fromWeek's target to every later week
    applyProgression(dayIdx: number, key: string, sets: { startReps: number; endReps: number; startRir: number; endRir: number }[]): Promise<void>;
    swapExerciseAllWeeks?(dayIdx: number, key: string, exercise: Row): Promise<void>;   // replica only, "program" scope
  }
  class DraftEditor implements PlanEditor { constructor(review: Row, onChange: (review: Row) => void) }
  class ReplicaEditor implements PlanEditor { constructor(t: () => Tables, meso: () => Row, command: (type: string, payload: unknown) => Promise<any>) }
  ```
  - **ReplicaEditor command mapping.** Copy the payloads exactly from `TrainingApp.svelte`; the line numbers are given so they can be checked:

    | Method | Command | Payload |
    |---|---|---|
    | rename | `renameMeso` | `{id, name, newName}` |
    | setNumWeeks | `setMesoNumWeeks` | `{id, numWeeks}` |
    | toggleDeload | `toggleDeloadWeek` | `{mesoId, weekIdx}` |
    | deleteWeek | `deleteWeek` | `{mesoId, weekIdx}` |
    | setCurrentWeek | `setMesoCurrentWeek` | `{id, targetWeekIdx}` |
    | renameDay | `upsertProgramDay` | `{mesoId, dayIdx, label}` |
    | swapDays / duplicateDay | `swapDays` / `duplicateDay` | `{mesoId, fromIdx, toIdx, dayA, dayB}` (C:1497) |
    | clearDay | `clearProgramDay` | `{mesoId, dayIdx}` |
    | addExercise | `findOrCreateExerciseByName {name, group}` → `createExerciseSlot {mesoId, exerciseId}` → `setDayOverride {mesoId, weekIdx: -1, dayIdx, slotIds}` | (C:502-523) |
    | removeExercise / moveExercise | `setDayOverride` (weekIdx -1) | new slotIds order |
    | setTarget, week | `upsertWeekTarget` | `{mesoId, weekIdx, slotId, reps, rir}` |
    | setTarget, forward | `applyWeekTargetForward` | `{mesoId, fromWeekIdx: weekIdx, numWeeks, slotId, reps, rir}` |
    | applyProgression | `applyExerciseProgression` | `{mesoId, numWeeks, slotId, sets, deloadWeeks}` |
    | swapExerciseAllWeeks | the `swapExercise` "program" scope sequence | (C:537-590) |

    `fillDown` calls `setTarget(..., "forward")` with the source week's values.
  - **DraftEditor** mutates the review object (the `normalizePlan` shape `{name, numWeeks, days:[{dayIdx, label, exercises:[{name, muscleGroup, weekTargets:[{weekIdx, reps, rir}]}]}]}`) and calls `onChange` after every change.
    - `applyProgression` uses `progression()` with `deloadWeeks` from `review.deloadWeeks ?? []`.
    - `setNumWeeks` truncates or extends `weekTargets` by copying the last week.
  - Both editors propagate errors thrown by `command` unchanged.
- [ ] **Step 1: Write failing tests:**
  - DraftEditor:
    - `"draft setTarget week changes only that week"`
    - `"draft setTarget forward changes that week and later"`
    - `"draft swapDays swaps exercises and labels"`
    - `"draft setNumWeeks extends by copying last week"`
    - `"draft applyProgression matches progression()"`
    - `"draft calls onChange"`
  - ReplicaEditor, with a spy `command`, asserting the exact `(type, payload)` sequence for each method in the mapping table, e.g. `"replica addExercise issues findOrCreate, createExerciseSlot, setDayOverride"`.
  - `"replica propagates command errors"`: the spy throws "Resolve pending workout changes before editing programs.", and the test expects the same rejection.
- [ ] **Step 2: Run** `npx vitest run src/lib/domain/plan-adapters.test.ts`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run it.** Expected: PASS.
- [ ] **Step 5: Commit.** `git commit -m "feat(frontend): add draft and replica plan editors"`

### Task 9: Plan editor screen (`/plan`, `/plan/review`)

**Files:**
- Create: `frontend/src/lib/screens/plan/{PlanEditor,MuscleCheck,DaySwitcher,ExerciseRow,WeekTable,PlanSection,Warnings}.svelte`, `frontend/src/lib/ui/Spark.svelte`, `frontend/src/routes/plan/+page.svelte`, `frontend/src/routes/plan/review/+page.svelte`
- Test: `frontend/tests/plan-edit.spec.ts` (new), `program-workflows.spec.ts` (program editing parts)

**Interfaces:**
- Consumes: `PlanEditor`, `DraftEditor`, `ReplicaEditor` (Task 8); `setsPerMuscle`, `weeklySets` (Task 7); the review draft and job state from `$lib/app/jobs.ts` (Task 11 creates `jobs.ts`; this task uses `jobs.review` and `jobs.saveReview(review)` and `jobs.discard()` only — define those three in a stub `jobs.ts` here and fill the rest in Task 11).
- Produces:
  - `<PlanEditor editor={PlanEditor} mode="review" | "edit" warnings?={Row[]} onstart?={() => void} ondiscard?={() => void}>`.
  - `<Spark values={number[]} pale={number[]}>`: 9px bars, 2px gap, height 22px. Deload indices are drawn in `--rule`.
  - Labels:
    - expanded rows: `aria-expanded`
    - week table inputs: `aria-label="Week N sets"`, `"Week N reps"`, `"Week N RIR"`
    - buttons: "Fill down", "Apply progression", "Swap in all weeks" (replica only), "Remove exercise", "Move up", "Move down", "+ Exercise", "Swap days…", "Duplicate day…", "Clear day", "Rename day"
    - plan section: "Weeks", "Current week" (replica only), deload toggles "Deload week N", "Delete week N"
    - review bottom: "Discard" (B5) and "Start plan" (primary)
- [ ] **Step 1: Write `tests/plan-edit.spec.ts`:**
  - `"rows show name and spark only, tap expands week table"`
  - `"editing week 2 reps persists after reload"`
  - `"fill down copies to later weeks"`
  - `"sets per muscle shows flagged muscle text"`: assert the text "below target" next to a low muscle, not colour
  - `"blocks plan edits while sets are pending"`: go offline, log a set on `/`, open `/plan`, edit a cell, and expect `role=alert` with "Resolve pending workout changes before editing programs." The cell reverts to its original value.
  - `"progression arc applies"`
  - `"swap days and duplicate day"`
- [ ] **Step 2: Update `program-workflows.spec.ts`.** Replace the old program-editing steps ("Edit Monday program", "Week 1 target", "Progression arc", "Overwrite week overrides?", "Volume Check", `.timeline-*`) with `/plan` equivalents. Keep the overwrite confirmation: "this week onward" on a slot with later overrides opens a `Confirm` titled "Overwrite week overrides?".
- [ ] **Step 3: Run** `npm run build && npx playwright test tests/plan-edit.spec.ts`. Expected: FAIL.
- [ ] **Step 4: Implement.** The layout is in the spec's "Plan review and Edit plan" section.
  - Header: name, Rename, and meta "N weeks · N days · N exercises · W<n> deload".
  - `MuscleCheck`: ink bar plus a signal tick at `min`. The flag text reads "below target" or "above max".
  - `Warnings` (review only), then `PlanSection`, `DaySwitcher` (skips rest days), the D7 `ExerciseRow` list (one open at a time) and a sticky bottom bar in review mode.
  - Edit mode saves through the editor on blur or change. Errors go through `ctx.run`, and the view re-reads `editor.view()` afterwards.
- [ ] **Step 5: Run** `npx playwright test tests/plan-edit.spec.ts tests/program-workflows.spec.ts`. Expected: PASS, except the AI-review parts, which stay `fixme` until Task 11.
- [ ] **Step 6: Commit.** `git commit -m "feat(frontend): add unified plan editor for review and edit"`

### Task 10: History domain (pure)

**Files:**
- Create: `frontend/src/lib/domain/history.ts`, `frontend/src/lib/domain/history.test.ts`

**Interfaces:**
- Consumes: `estimate1Rm`, `list`, `truth`, `dateValue`.
- Produces:
  ```ts
  type HSet = { weight: number; reps: number; rir: number };
  type HSession = { sessionId: string; date: Date; mesoId: string; week: number; day: number; deload: boolean; sets: HSet[] };
  type Metric = "e1rm" | "heaviest" | "volume" | "sets";
  type Range = "9w" | "block" | "3m" | "1y" | "all";
  type Point = { x: Date; y: number; deload: boolean };
  exerciseSessions(t: Tables, exerciseId: string): HSession[];        // newest first; done sets only
  series(sessions: HSession[], metric: Metric, range: Range, now: Date, activeMeso?: Row): Point[];
  stats(points: Point[]): { now: number | null; best: number | null; changePct: number | null };
  historyIndex(t: Tables, range: Range, now: Date): { exerciseId: string; name: string; group: string; e1rm: number | null; changePct: number | null; stalled: boolean; spark: number[]; lastAt: Date }[];
  ```
  - **Deload:** `week ∈ list(meso.deload_weeks)` of the set's session's meso. A missing meso counts as not deload.
  - **e1rm:** per session, the max of `estimate1Rm(w, r, rir ?? 0, "epley")` over sets with `w > 0 && r > 0`. Deload sessions are excluded.
  - **heaviest:** a running max of the per-session max weight, as a step series including deloads.
  - **volume:** Σ w×r, and **sets:** a count. Both are grouped by Monday-start calendar week, with `deload` true if any session in that week is a deload.
  - **Range:** `9w`/`3m`/`1y` are relative to `now`. `block` covers sessions of `activeMeso`. `all` has no filter.
  - **changePct:** `(last − first) / first × 100`, rounded to 0 dp. Null when there are fewer than 2 points.
  - **stalled:** true when there are ≥ 3 calendar weeks of e1rm points in range and the max of the last 3 weeks ≤ the max before them.
  - **spark:** the last 9 e1rm points.
  - **historyIndex** sorts by `changePct` descending, with nulls last. The UI re-sorts by name or recent.
- [ ] **Step 1: Write failing tests** with fixture Tables covering two mesos, one deload week and one deleted meso:
  - `"e1rm excludes deload and zero-weight sets"`, with exact values, e.g. 100×8 @3 → `100*(1+11/30)` = 136.67
  - `"heaviest is a step series"`
  - `"volume groups by Monday week"`
  - `"changePct null with one point"`
  - `"single session and deload-only"`: a deload-only exercise gives an e1rm series of length 0 and `stats` returns all null
  - `"stalled after three flat weeks"`
  - `"merges across plans by exercise_id"`
  - `"missing meso treated as non-deload"`
- [ ] **Step 2: Run** `npx vitest run src/lib/domain/history.test.ts`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run it.** Expected: PASS.
- [ ] **Step 5: Commit.** `git commit -m "feat(frontend): add exercise history analytics"`

### Task 11: New plan, Describe, Import, AI jobs

**Files:**
- Create: `frontend/src/lib/app/jobs.ts` (fill out the Task 9 stub), `frontend/src/lib/screens/new/{NewPlan,Describe,Import}.svelte`, `frontend/src/routes/new/+page.svelte`, `frontend/src/routes/new/describe/+page.svelte`, `frontend/src/routes/new/import/+page.svelte`, `frontend/src/routes/{generate,import}/+page.ts` (redirects to `/new/describe` and `/new/import`)
- Test: `frontend/tests/online-retry.spec.ts`, `frontend/tests/program-workflows.spec.ts` (AI parts)

**Interfaces:**
- Consumes: `ctx.api`, `ctx.drafts`, `ctx.aiAvailable`, `$training.epoch`, `exportPlan`, `normalizePlan`, `NameDialog` (Task 6), and `PlanEditor`/`DraftEditor` (Tasks 8–9).
- Produces, in `jobs.ts`. Move this logic from `TrainingApp.svelte` lines 716–960 and keep the draft keys `request:<id>`, `review:<wid>`, `active:<wid>`, `generation:<tabId>` and the sessionStorage keys `sg-workflow:<acct>` and `sg-tab:<acct>`:
  ```ts
  type JobState = { status: "idle" | "sending" | "running" | "failed" | "review"; progress?: string; error?: string; review?: Row; kind?: "generate" | "csv" | "fix" };
  createJobs(ctx: AppContext): {
    state: Readable<JobState>;
    start(kind: "generate" | "csv" | "fix", input: Row): Promise<void>;
    retry(): Promise<void>; cancel(): Promise<void>;
    restore(): Promise<void>;            // restoreWorkflows
    saveReview(review: Row): Promise<void>; discard(): Promise<void>;
    importReview(): Promise<void>;       // importMesoFromPlan {data: review}, then clear drafts, goto("/")
    fix(advisories: Row[]): Promise<void>;
  }
  ```
  - The generate input is the existing shape, **with `basisMode` always `"inspiration"`**.
  - Polling `GET jobs/<id>` runs every 2s. Completion sets `review = normalizePlan(result)` and navigates to `/plan/review`.
- [ ] **Step 1: Update `online-retry.spec.ts`.**
  - "Generate Program →" → "Generate" on `/new/describe`.
  - Heading "Review training block" → `/plan/review` with the "Start plan" button.
  - "Import Block" → "Start plan".
  - URL `/meso` → `/`.
  - Keep the lost-ack no-duplicate assertion.
- [ ] **Step 2: Update the AI parts of `program-workflows.spec.ts`.** "Generate Program" and "Import CSV" go via `/new`. The "AI jobs" dialog → the `/new` resume row "Ready to review". The lock text "AI features are locked because server inference is unavailable." stays.
- [ ] **Step 3: Run** `npm run build && npx playwright test tests/online-retry.spec.ts`. Expected: FAIL.
- [ ] **Step 4: Implement.** Layout and copy are in the spec's "New plan (P2)" section.
  - **Duplicate:** `NameDialog` with default "<name> copy", then `duplicateMeso`, then `activateMeso` on the copy, then `goto("/plan")`. The current mapping from `C:632` duplicates without activating. Activating the copy is my call; otherwise `/plan` would show the old plan.
  - **Blank:** `NameDialog`, then `createMeso`, then `activateMeso`, then `/plan`.
  - **Resume row:** shown when `state.status` is `running`, `failed` or `review`.
  - **Describe:** the fields are description, "Base on" (None or a plan), experience, goal, days per week (1–7), weeks (1–16) and sport/context. Remove the Inspiration/Progress switch.
  - **Import:** file input (CSV), decoded as UTF-8 with a windows-1252 fallback.
  - **`/plan/review`:** binds `DraftEditor` to `state.review`, passes `review.advisories` as `warnings`, and wires Fix to `jobs.fix`.
- [ ] **Step 5: Run** `npx playwright test tests/online-retry.spec.ts tests/program-workflows.spec.ts`. Expected: PASS, with no `fixme` left in these files.
- [ ] **Step 6: Commit.** `git commit -m "feat(frontend): merge generate and import into New plan"`

### Task 12: History screens and chart

**Files:**
- Create: `frontend/src/lib/ui/Chart.svelte`, `frontend/src/lib/screens/history/{HistoryIndex,ExerciseHistory}.svelte`, `frontend/src/routes/history/+page.svelte`, `frontend/src/routes/history/[exercise]/+page.svelte`
- Test: `frontend/tests/history.spec.ts` (new); `browser.spec.ts` "Logged sessions" table → removed

**Interfaces:**
- Consumes: `historyIndex`, `exerciseSessions`, `series`, `stats` (Task 10); `Segmented`; `Spark`-like line (`Chart` with `kind="spark"`).
- Produces: `<Chart points={Point[]} kind="line" | "step" | "bar" | "spark" height={number} label={string}>`.
  - SVG with three recessive grid ticks: min, mid and max. Bars always start at zero.
  - 2px ink line with an 8px square marker on the last point. Deload bars are drawn in `--rule`.
  - x labels: first and last date.
  - Pointer and touch show a tooltip with the date and value. The nearest point is found by x. Hit targets are ≥ 24px.
  - `role="img"` with `aria-label` = label + "from <first> to <last>, now <value>".
  - With 0 points it renders the text "No data in range".
- [ ] **Step 1: Write `tests/history.spec.ts`:**
  - `"index lists logged exercise with e1RM"`: log a set, open `/history`, and the row shows the exercise name and "kg".
  - `"search filters"`
  - `"detail switches metric"`: open the row, click "Volume", and expect the `role=img` aria-label to start with "Volume".
  - `"session row opens that session"`
  - `"range selector changes points"`
- [ ] **Step 2: Run it.** Expected: FAIL.
- [ ] **Step 3: Implement** the layouts from the spec's History sections. The index sort control is a `Segmented` with Change, Name and Recent. The detail range is a `<select>` with "9 wk", "Block", "3 mo", "1 yr" and "All".
- [ ] **Step 4: Run** `npx playwright test tests/history.spec.ts`. Expected: PASS.
- [ ] **Step 5: Commit.** `git commit -m "feat(frontend): add exercise history index and detail charts"`

### Task 13: Swap and Guide

**Files:**
- Create: `frontend/src/lib/screens/{Swap,Guide}.svelte`, `frontend/src/routes/swap/+page.svelte`, `frontend/src/routes/guide/+page.svelte`
- Test: `frontend/tests/swap.spec.ts` (new)

**Interfaces:**
- Consumes: `exerciseSessions` (Task 10) for the "last W×R" text; commands from the existing `swapExercise` (C:537-590) for the scopes `session` and `forward`; `findOrCreateExerciseByName`; `GET guides?exercise=<name>` → `{videos:[{id,title}]}`; and the unsaved-input map from Task 4.
- Produces:
  - Routes `/swap?slot=<slotId>&w=&d=` and `/guide?slot=<slotId>&w=&d=`. Both return to `/?w=&d=&set=` with the same `set`.
  - Swap rows show the "last 90×8" text (best set of the most recent session), "never done", or "in today's session".
  - Swap scope `Segmented` "Replace for": "This session" (`session`) or "Rest of plan" (`forward`). The default is "This session".
  - The search box filters by name. "Add “<text>”" creates a custom exercise (same group) via `findOrCreateExerciseByName`.
  - Guide rows link to `/guide/<id>` (the existing server page) with `target="_blank"`, showing the title and ↗.
  - The last Guide row is the YouTube search link `https://www.youtube.com/results?search_query=<name>`.
  - The guide error text is "Could not load guides. You can still search YouTube."
- [ ] **Step 1: Write `tests/swap.spec.ts`:**
  - `"swap this session replaces exercise only today"`: week 2 is unchanged.
  - `"swap rest of plan replaces from this week"`.
  - `"keeps unsaved inputs across guide"`: type Weight 97.5, open Guide, go back, and expect Weight 97.5 on the same set.
  - `"guide lists videos and search link"`: stub `guides` with `page.route`.
- [ ] **Step 2: Run it.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `npx playwright test tests/swap.spec.ts`. Expected: PASS.
- [ ] **Step 5: Commit.** `git commit -m "feat(frontend): add swap picker and guide links"`

### Task 14: Settings, invitations, danger zone

**Files:**
- Create: `frontend/src/lib/screens/{Settings,Invitations}.svelte`, `frontend/src/routes/settings/+page.svelte`, `frontend/src/routes/settings/invitations/+page.svelte`
- Test: `frontend/tests/browser.spec.ts` (backup/restore), `account-switch.spec.ts` (invitations), new `settings.spec.ts`

**Interfaces:**
- Consumes:
  - `getTheme`, `setTheme`
  - `training.sync()`
  - Backup download: `account.fetch("/api/v1/backups")`, refusing if `pending`, saved as `strength-guru.sqlite`. Copy from TrainingApp's backup code.
  - Restore: `POST /api/v1/backups/inspect` (content-type `application/vnd.sqlite3`) → `{token, counts}` → a `Confirm` showing the counts → `training.restore(token)`.
  - Invitations: `GET/POST auth/invites`, revoke.
  - Commands `wipeAllData {}` and `forceReseed {}`.
  - `ctx.signOut`. The version and revision come from wherever `About` reads them today (`build-metrics.json` or `import.meta.env`; check the old About sheet).
- Produces: U2 rows with these accessible names:
  - "Theme" (opens a `Segmented` Light/Dark/Auto inline)
  - "Sync now"
  - "Save backup"
  - "Restore from file…" (hidden `input[type=file][accept*="sqlite"]`)
  - "Invitations" (owner only)
  - "Sign out"
  - Danger zone: "Wipe all data" and "Force reseed", each through a `Confirm` that names the loss ("Deletes every plan, session and logged set on the server.", "Replaces your exercise library and demo data with the seed.")
  - Footer "StrengthGuru <version> · <revision>"
- [ ] **Step 1: Write `settings.spec.ts`:**
  - `"theme auto follows system"`: `page.emulateMedia({colorScheme:"dark"})` and expect `html[data-theme=dark]`.
  - `"theme persists"`.
  - `"wipe requires confirmation"`: cancel leaves the data in place.
  - `"invitations hidden for non-owner"`.
- [ ] **Step 2: Update `browser.spec.ts` backup and restore** to use "Save backup" and "Restore from file…". "Restore this backup" stays as the Confirm button label.
- [ ] **Step 3: Run them.** Expected: FAIL.
- [ ] **Step 4: Implement.**
- [ ] **Step 5: Run** `npx playwright test tests/settings.spec.ts tests/browser.spec.ts tests/account-switch.spec.ts`. Expected: PASS, with no `fixme` left in any spec.
- [ ] **Step 6: Commit.** `git commit -m "feat(frontend): add settings with backup, invitations and danger zone"`

### Task 15: Server return-path allowlist

**Files:**
- Modify: `server/lib/application.dart` (the `safeReturn` set, about line 270)
- Test: the server's existing auth test file that covers `safeReturn` (find it with `grep -rn "safeReturn\|returnTo" server/test`)

**Interfaces:**
- Produces: `safeReturn` accepts a path if it equals one of `/`, `/today`, `/log`, `/meso`, `/import`, `/generate`, or starts with one of `/plan`, `/plans`, `/new`, `/history`, `/settings`, `/sync`, `/swap`, `/guide` followed by end-of-string, `/` or `?`. All the existing checks stay: leading `/`, no `//`, no backslash, no control characters, no authority or scheme.
- [ ] **Step 1: Add failing tests:**
  - `/history/abc` and `/settings/invitations` are accepted.
  - `/historyx` and `//evil` are rejected.
- [ ] **Step 2: Run** `cd server && dart test`. Expected: the new tests fail.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `dart test`. Expected: PASS.
- [ ] **Step 5: Commit.** `git commit -m "fix(server): allow return to nested app routes after sign-in"`

### Task 16: Accessibility and cross-screen checks

**Files:**
- Modify: `frontend/tests/browser.spec.ts` (axe section)

- [ ] **Step 1: Point the axe checks** at `/`, `/new`, `/plan`, `/history/<id>` and `/settings`, in both `light` and `dark` (`page.emulateMedia` plus the `auto` theme).
- [ ] **Step 2: Run** `npx playwright test tests/browser.spec.ts -g axe`. Fix any violations in the components. Expected: PASS with 0 violations.
- [ ] **Step 3: Run the whole suite:** `npm run check && npm test && npm run build && npx playwright test`. Expected: all pass.
- [ ] **Step 4: Commit.** `git commit -m "test(frontend): audit redesigned screens in both themes"`

### Task 17: Remove the old UI and assets, update docs

**Files:**
- Delete:
  - `frontend/src/lib/components/` (all of it)
  - `frontend/static/fonts/InstrumentSans.woff2`, `FragmentMono.woff2`
  - `frontend/static/licenses/InstrumentSans-OFL.txt`, `FragmentMono-OFL.txt`, `Material-Icons-Apache-2.0.txt` (only if `Icon.svelte` is no longer used)
  - `docs/redesign/`
- Modify: `docs/frontend-parity.md` (screen names: Today/Log/Meso → Session, Plan, History; rep calculator row → removed, keeping the e1RM fixtures note), `frontend/scripts/prepare-web.mjs` (if it lists font or licence files), `README.md` (feature text that mentions the cut features)

- [ ] **Step 1: Delete** the files. Run `grep -rn "components/\|InstrumentSans\|FragmentMono\|material-icons\|docs/redesign" frontend docs README.md`. Expected: no hits outside `node_modules`.
- [ ] **Step 2: Run** `npm run check && npm test && npm run build && npx playwright test`. Expected: all pass.
- [ ] **Step 3: Commit.** `git commit -m "refactor(frontend): remove the old sheet-based UI and fonts"`

### Task 18: README screenshots and workflow GIF

**Files:**
- Modify: `docs/screenshots/workout-log.png`, `docs/screenshots/workflow.gif`
- Rename: `docs/screenshots/mesocycle-calendar.png` → `docs/screenshots/session-calendar.png`
- Modify: `README.md` (image paths and captions)

- [ ] **Step 1: Start the disposable server** with `node frontend/scripts/test-server.mjs` and the seeded demo program. Use Playwright `devices["iPhone 16"]` with viewport 393×852, deviceScaleFactor 3 and `colorScheme: "dark"`. Log the first set of the week-1 Monday session.
- [ ] **Step 2: Capture** the session screen as `workout-log.png`, and the session screen with the calendar open as `session-calendar.png`. Verify both are 1179×2556 with `file docs/screenshots/*.png`.
- [ ] **Step 3: Record the GIF:** open the calendar, open a planned session, log a set, reopen the calendar showing ✓. Save it as a looping 393×852 GIF at `docs/screenshots/workflow.gif`.
- [ ] **Step 4: Update** the README image paths and captions.
- [ ] **Step 5: Commit.** `git commit -m "docs: refresh README screenshots for the redesign"`
