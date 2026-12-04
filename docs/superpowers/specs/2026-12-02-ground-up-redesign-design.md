# Ground-up frontend redesign

Date: 2026-12-02. Status: draft for owner approval.

## Intent

The owner wants the whole web app torn down and rebuilt so it stops looking "vibe-coded". Their complaints about the current app are an ugly font, rounded corners everywhere, and a crammed phone layout. They want it **sharp and utilitarian**: nothing should get in the way of the two jobs that matter, **logging a workout** and **creating a new plan**. "No fluff; keep the app useful and to the point." The top priority is **instant logging**: open the app, type, log.

All earlier redesign directions are dropped: the shipped "plain logbook" (#27), direction E, and the handoff in `docs/redesign/`. Features and screens were explicitly on the table, so this design cuts and merges as well as restyles.

The decisions below were made screen by screen against mockups in the brainstorming session. The generators for those mockups (Python scripts writing static HTML) are not durable; this document is the record.

## Goals

- The app opens on today's session with the first unlogged set ready to edit and log.
- One visual system everywhere: Barlow / Barlow Condensed on paper and ink, square corners, 1 px rules.
- Fewer places to go: one session screen, one ≡ menu, one plan editor, one "New plan" entry.
- Plan review shows the full plan at real size (5 days, around 27 exercises, 9 weeks) with each exercise's progression visible.
- History answers "am I getting stronger?" per exercise, with charts.

## Non-goals

- No server or API redesign. `/api/v1`, the Dart server, sync and the offline queue stay as they are. The only server change is the allowlist of SPA return paths (see Routes).
- No desktop-first work. Desktop gets the phone layout, centred.
- No new training logic. Progression, e1RM and volume validation reuse existing functions in `src/lib/domain/training.ts`.
- AI generation stays as it is server-side. The UI simply stops offering the "progress prior block" mode.

## Anti-goals

These would count as failure even if the app worked:

- Rounded corners, pills, bubbles, chips, gradients, soft drop shadows. The only shadow is the hard 2 px offset on secondary buttons (B5).
- Anything between opening the app and logging a set: splash screens, dashboards, toasts, confirmation dialogs on log.
- Bottom sheets stacking on bottom sheets, which is the current structure.
- Dense, abbreviated summary lines. The owner rejected "4→6 sets · 12→10 reps · RIR 3→0" under every exercise as too much.
- Editorial serif headings. These were rejected in an earlier round and still apply.

## Constraints

- SvelteKit 3 + Svelte 5, `@sveltejs/adapter-static`. Static build served by the Dart server.
- Offline-first: IndexedDB replica, durable local-save queue and sync in `src/lib/data/index.ts` (the `training` singleton). The local-save feedback target stays p95 < 100 ms (see `docs/frontend-parity.md`).
- Multi-user OIDC sign-in and invitations (`src/lib/data/account.ts`, `AccountShell.svelte`) keep working.
- WCAG A/AA in both themes (axe checks in browser tests). Touch targets are at least 44 px.
- README screenshot and GIF rules in `AGENTS.md`: iPhone 16 profile, dark mode, seeded demo program. These must be refreshed in the same change.
- Fonts are self-hosted as woff2 with OFL licences in `static/licenses/`.

## Approaches considered

| | Approach | Trade-off |
|---|---|---|
| **A (chosen)** | Rebuild the UI layer: new components, stylesheet and routes. Keep `lib/data` and `lib/domain`. Delete the old views. | Clean result that matches "tear down". Biggest diff; browser tests need rewriting. |
| B | Restyle and rearrange in place, keeping `TrainingApp.svelte` and its sheets. | Cheaper, but keeps the 2,123-line sheet monolith. Swap, review and history don't fit sheets. |
| C | Build alongside the old app and switch screen by screen. | Safe for a team; double maintenance for a single-owner app. |

The owner picked **A**.

## Visual system

### Type

- **Barlow** (400, 500, 600) for body and UI text.
- **Barlow Condensed** (500, 600, 700) for titles, exercise names, buttons, labels and all numbers in tables and inputs. Titles, exercise names, buttons and small labels are UPPERCASE with letter-spacing 0.01–0.03em.
- Tabular numbers everywhere.
- Remove Instrument Sans and Fragment Mono, and their licences, once nothing references them.

### Colour (light)

| Token | Value | Use |
|---|---|---|
| paper | `#f4f2ec` | Page background |
| ink | `#1a1a1a` | Text, rules under headers, primary button fill, input borders |
| dim | `#6a675f` | Secondary text, labels, done rows |
| rule | `#cfcbc0` | Row separators |
| tint | `#e9e6dd` | Expanded row, warning bar, deload cells |
| field | `#ffffff` | Input background |
| signal | `#e84800` | Only for plan-target ticks and warning markers. Never decoration, never text. |

### Colour (dark)

The same structure with selected values, not an automatic flip:

| Token | Value |
|---|---|
| paper | `#141311` |
| ink (text) | `#ece8de` |
| dim | `#8f8a7e` |
| rule | `#2e2c27` |
| tint | `#1d1c19` |
| field | `#1d1c19` |
| signal | `#ff4f00` |

- Primary buttons invert: paper-coloured fill with dark text.
- Theme setting: Light / Dark / Auto, defaulting to Auto (follows the system). "Auto" is new; today there are only Light and Dark.
- Keep the existing `data-theme` attribute, the `sg-theme` localStorage key and the theme-color meta update, with the new colours.

### Shape and controls

- `border-radius: 0` everywhere. 1 px `rule` row separators; 1 px `ink` rule under headers.
- **Primary button:** full-width ink block with paper Barlow Condensed caps, 18 px. One per screen at most.
- **Secondary button (B5):** 1.5 px ink outline, transparent fill, **2 px × 2 px hard ink offset shadow**, caps label, 40 px tall. This is the only secondary button style in the app.
- **Inputs:** 1.5 px ink border, `field` background, Barlow Condensed numerals.
- **Segmented switches:** joined square cells with an ink border; the selected cell is filled ink.
- **Warnings:** flat `tint` bar with a 4 px ink left edge.
- **Icons:** text glyphs (‹ › ≡ ✓ ↗ ▾) wherever they read clearly; keep `Icon.svelte` only where a glyph doesn't work. *(Builder's call.)*

### Logo

- Trace the kettlebell in `static/icon.png` to a single-path SVG so it stays crisp and can be recoloured: ink on light, paper on dark. *(My call; the owner agreed to the placements.)*
- **≡ menu header (L2):** logo at about 40 px with the "Strength Guru" wordmark in Barlow Condensed caps, on the ink panel.
- **Sign-in, invitation and no-active-plan screens (L3):** a large centred logo (about 150 px) with the wordmark, the message and one primary button.
- **Home-screen icon (L4):** replace `static/app-icon.svg` (the generic barbell) with the kettlebell on a square paper field. Set the manifest `background_color` and `theme_color` to paper. Provide a dark variant if the platform supports it.
- The logo does **not** appear in the session header.

## Routes and navigation

| Route | Screen | Replaces |
|---|---|---|
| `/` | Session: today by default, any day via `?w=&d=` *(param names are the builder's call)* | `/`, `/today`, `/log`, `/meso` (calendar) |
| `/plan` | Edit plan (active plan) | Meso editing sheets |
| `/plan/review` | Review a generated or imported plan | Import review |
| `/new` | New plan entry | `/generate`, `/import` |
| `/new/describe`, `/new/import` | AI describe form; import form | Same |
| `/plans` | List of plans | Mesocycle switcher sheet |
| `/history`, `/history/[exercise]` | History index; exercise detail | `/log` |
| `/swap` | Swap picker *(route or full-screen view: builder's call)* | Swap sheet + picker sheet |
| `/guide` | Guide links *(same)* | Guides sheet |
| `/settings`, `/settings/invitations` | Settings | Account sheet, About sheet |
| `/sync` | Sync detail and conflicts | Sync sheet |
| `/invite` | Invitation accept | Unchanged |

- Old paths (`/today`, `/log`, `/meso`, `/generate`, `/import`) redirect to their new equivalents, so bookmarks and installed home-screen apps keep working.
- **Server:** the static handler already serves `index.html` for any non-API path without a dot (`server/lib/application.dart`, around lines 178–206), so nested routes such as `/history/<id>` work. `safeReturn` (around line 270) matches exact paths only. Change it to a **prefix allowlist** of the new top-level sections (`/`, `/plan`, `/plans`, `/new`, `/history`, `/settings`, `/sync`, `/swap`, `/guide`) plus the old paths, so returns to nested routes don't bounce to `/`.
- **No tab bar.** Everything that isn't logging lives behind ≡: New plan, Edit plan, Plans, History, Settings.
- **Desktop (K1):** the phone column, max 640 px, centred. ≡ becomes text links in a top bar (logo + wordmark at the left of that bar is allowed). No sidebars. Desktop logging is explicitly not a focus.

## Screens

### Session (home, `/`)

```
ZERCHER FOCUS · W1 ▾                    ≡     ← tap plan name → week calendar drops down
‹      TUE · QUADS & CALVES            ›      ← previous / next day
ZERCHER SQUAT                         1/3
3×8 · RIR 3
#   KG     REPS   RIR
1   100    8      3                    ✓     ← logged row, dim; tap to edit
2  [100]  [8]    [3]                         ← active set, prefilled
[            LOG SET 2              ]        ← primary
[SWAP] [GUIDE]                   [+ SET]     ← B5; + Set far right
HACK SQUAT                            0/3    ← collapsed, tap to open
```

- **Opening the app:** today's planned day. The first exercise with unlogged sets is expanded and its next set is active, with values prefilled the same way the current app does it. There's nothing to dismiss.
- **Logging (L1):** inputs sit in the active row and one Log button sits under the table. After a log, the next set becomes active. When an exercise is complete it collapses and the next unfinished one opens. One exercise is open at a time; tapping a collapsed one opens it.
- **Editing a logged set:** tap its row to put it into edit mode. Keep the current edit behaviour.
- **Rest day:** "Rest" plus a link to the next training day.
- **Before or after the block:** say so and link to the nearest session. Keep the current "starts soon" and "complete" states, restyled.
- **‹ ›** steps through days, including rest days. The ▾ calendar is a week list (MON … SUN, session name, ✓ when logged, today inverted) and scrolls through every week of the block. Tapping a day opens it.
- **Sync indicator:** the header shows plain text such as "Offline · 2" or "Conflict" **only** when something needs attention, and a tap opens `/sync`. Nothing shows when everything is synced.
- **No active plan:** the L3 logo screen with a primary "New plan" button.

### Swap (S1)

- Full-screen. Title "Swap <exercise>", with the subtitle "Sets already logged stay as they are".
- A search field ("Search or add exercise") that also creates a custom exercise, replacing today's separate custom-exercise field.
- A list of other exercises for the same muscle group. Each row shows when it was last done ("last 90×8"), "never done", or "in today's session".
- A pinned bottom switch, "Replace for": **This session | Rest of plan**. These map to the existing `session` and `forward` scopes. The default is This session.
- Tapping an exercise swaps it immediately and returns to the session. The new exercise is prefilled from its last logged weight.

### Guide (G3)

- Full-screen list of YouTube results from the existing `guides?exercise=` API: title, channel and length, with ↗. Tapping opens YouTube externally.
- A final row: Search YouTube for "<exercise>" ↗.
- The error state keeps the search link.

### ≡ menu

- An ink panel sliding in from the right, with the logo and wordmark at the top (L2).
- Rows in Barlow Condensed caps with a one-line description in Barlow: New plan, Edit plan, Plans, History, Settings.

### New plan (P2, `/new`)

```
CURRENT PLAN
ZERCHER FOCUS
9 weeks · 5 days · 27 exercises
[          DUPLICATE          ]
OR START FRESH
DESCRIBE IT     AI writes it from a sentence    ›
IMPORT          CSV or another app's export      ›
BLANK           Build it by hand                 ›
```

- **Duplicate:** an exact copy of the current plan through the existing `duplicateMeso` command. It asks for a name (default "<name> copy"), then opens `/plan` on the copy. No AI is involved.
- **Describe** (`/new/describe`): the existing generate form, restyled. It has the description, an optional "Base on" plan, experience, goal, days per week, weeks, and sport/context. **The "Inspiration / Progress prior block" switch is removed**, so a base plan is always used as inspiration. The AI-unavailable notice and job states (running, failed, retry, cancel) are kept. The result goes to `/plan/review`.
- **Import** (`/new/import`): the existing import flow, restyled. The result goes to `/plan/review`.
- **Blank:** asks for a name (`createMeso`), then opens `/plan`.
- **Resuming AI jobs:** the "AI jobs" list screen is cut. If a generate or import job is running or finished but not yet reviewed, `/new` shows it as the top row ("Plan being built…" / "Ready to review ›"). This reuses the current `restoreWorkflows` and `recoverWorkflow` logic.

### Plan review and Edit plan (one editor)

`/plan/review` (a new plan from AI) and `/plan` (the active plan) are **the same screen**. Review adds Discard / Start plan at the bottom and the AI warnings; Edit saves changes as it goes, the way current edit commands persist.

```
‹ NEW PLAN                          RENAME
ZERCHER FOCUS 2
9 weeks · 5 days · 27 exercises · W9 deload
SETS / MUSCLE · WEEK 1            | = target
Chest       ███████████|█      14
Lats        ██████|            8      ← short of target
…
▌2 warnings                         VIEW
‹      MON · CHEST & SHOULDERS      ›
DIPS                          ▁▂▂▃▃▃▃▅░     ← tap → opens in place:
  WK    1  2  3  4  5  6  7  8  9
  SETS  4  4  4  5  5  5  5  6  2
  REPS 12 12 12 12 12 11 10 10  8
  RIR   3  2  2  2  1  1  1  0  4
BB SHOULDER PRESS             ▁▁▂▂▂▂▃▃░
…
[DISCARD]               [  START PLAN  ]
```

- **Sets per muscle (sanity check):** weekly sets per muscle for the whole plan, drawn as ink bars with an orange target tick. Use `validateVolume` with the plan's experience and goal for targets and limits. Flag muscles outside the range with a warning marker plus text, never colour alone.
- **AI warnings:** a single warnings bar with a count. "View" lists each warning with Fix and Dismiss. Fix keeps today's behaviour: `fixPlan` in `TrainingApp.svelte` is a local function that starts an online-only `"fix"` AI job with the draft and its warnings. AI warnings and Fix appear in **review only**. Edit plan shows the sets-per-muscle check but has no AI Fix.
- **Day switcher:** ‹ Day · Label › shows one day's exercises. Rest days are skipped.
- **Exercise rows (D7):** each collapsed row shows only **the exercise name and a sets-per-week sparkline**: 9 bars, with deload weeks drawn pale. No summary text. Tapping a row expands it in place into the WK / SETS / REPS / RIR table, which is editable. One row is open at a time.
- **Editing in the expanded table:** edit a cell; keep "fill down" and the existing progression-arc tools (`progression()`, target-forward with overwrite confirmation). How those appear inside the expanded row is the builder's call, but each control must be a visible B5 button or an editable cell, not hidden behind gestures.
- **Plan-level editing: full parity, owner-confirmed "keep all".** Every action today's meso and program sheets support stays:
  - rename the plan
  - set the number of weeks
  - delete a week
  - set the current week
  - toggle deload weeks
  - rename day labels
  - swap two days (`swapDays`)
  - duplicate a day to another day
  - clear a day
  - add, remove and reorder exercises (`createExerciseSlot`, and so on)
  - per-day overrides (`setDayOverride`)
  - "this week onward" overrides (`setWeekForwardOverride` / `applyWeekTargetForward`)
  - apply a progression arc (`applyExerciseProgression`)

  Plan-wide actions go in a "Plan" section above the day switcher. Day actions sit on the day view, and exercise and week actions sit in the expanded row, all as B5 buttons or editable cells. Exact placement is the builder's call.

### Plans (`/plans`)

- One row per plan: name, weeks, and an "active" marker.
- Tapping a row activates that plan. A secondary action reveals Rename, Duplicate and Delete (with confirmation for delete).
- Style matches Settings (U2 rows). *(My call; not mocked.)*

### History index (`/history`, option A)

- Header "History", then a search field.
- A sort control: Change (default), Name, or Recent.
- One row per exercise ever logged: name, current e1RM in kg, change over the selected range in %, and an e1RM sparkline. A row with no change over 3+ weeks shows "stalled".
- Tapping a row opens `/history/[exercise]`.

### Exercise history (`/history/[exercise]`, option C)

- Header: the exercise name, its muscle group and the session count, plus a range selector (9 wk / Block / 3 mo / 1 yr / All).
- A segmented switch: **e1RM | Heaviest | Volume | Sets**, which controls **one** large chart.
  - **e1RM:** best estimated 1RM per session, as a line. Use `estimate1Rm` with Epley *(the calculator that let you pick a formula is gone; Epley is my call)*. **Deload sessions are excluded.**
  - **Heaviest:** the all-time heaviest weight lifted, as a step line.
  - **Volume:** weekly kg × reps, as bars from zero. Deload weeks are drawn pale.
  - **Sets:** weekly working sets, as bars from zero.
- Under the chart, a stat row: Now, Best, and change over the range.
- Then one row per session, newest first: date, then sets as `100×8 · 100×8 · 100×7`, marked "DL" for a deload. Tapping a row opens that session.
- **Chart rules:** one measure and one y-axis per chart. Recessive grid with three labelled ticks. Ink marks, 2 px lines, square markers. Every chart answers a tap or hover with a tooltip (date + value). Each chart has an accessible text summary; the session rows serve as the table view.
- Everything is computed on the device from the replica's `set_entries` and `session_logs`. Put these calculations in `src/lib/domain` with unit tests.

### Settings (U2)

Tappable rows, no buttons. State or result text sits on the right:

| Row | Right side | Action |
|---|---|---|
| Theme | Auto › | Choose Light / Dark / Auto |
| Sync now | synced 2 min ago | Sync |
| Save backup | last Nov 28 | Download the backup (existing) |
| Restore from file… | | Existing restore flow: preview contents, confirm |
| Invitations | 1 active › | Owner only. `/settings/invitations`: create, copy, revoke |
| Sign out | <account name> | Sign out |

- Footer: "StrengthGuru <version> · <revision>".
- **Danger zone** (owner-approved): two rows at the bottom, each behind a confirmation that names what will be lost:
  - **Wipe all data** (`wipeAllData`)
  - **Force reseed** (`forceReseed`)
- **Removed:** "Export previous app data", a one-off migration tool.
- **Kept, moved:** first-run adoption of old-app data (`legacyStatus` "adoptable" → `adoptLegacyDrafts`). It shows only on the post-sign-in screen when adoptable data exists, as an L3 screen with "Adopt" and "Continue without importing". *(My call; the owner didn't say whether their data has already moved.)*

### Sync (`/sync`)

- Status line: Online / Offline, and the number of changes waiting.
- "Waiting to send": one row per queued operation (what it is and its time), with a Retry now button.
- "Conflicts": one block per conflict, with a warning bar describing it and two B5 buttons, **Keep this device | Keep other**. These map to the existing conflict resolution, including discarding the local change.

### Sign-in, invite, loading and error states

Restyle `AccountShell` states (checking session, sign in, sign-out retry, invitation incomplete, accept invitation) as L3 logo screens: logo, one message, one primary button. Loading and error screens ("Opening your training data…", Retry) use the same layout.

## Cut

- Today page (`/today`), Mesocycle page (`/meso`) and the Timeline view. Replaced by the session screen and the calendar dropdown.
- Generate and Import as separate destinations. Merged into New plan.
- Rep calculator and plate calculator, entirely. Delete `Plate.svelte` and the calculator UI. The `estimate1Rm`, `weightForReps` and `repsForWeight` functions and their fixtures stay, since e1RM uses them.
- The "AI jobs" list sheet (job resume moves into `/new`).
- The "Progress prior block" generation mode in the UI.
- "Export previous app data".
- Bottom sheets as a pattern. `Sheet.svelte`, `Stepper.svelte`, `TrainingApp.svelte`, `TodayView`, `MesoView`, `LogView`, `GenerateView` and `ImportView` are all replaced and deleted.
- `docs/redesign/` (the superseded plain-logbook handoff and mockups). Delete it, and update any links to it.

## New behaviour

These parts are new rather than restyled, so they need tests:

- History analytics: e1RM, heaviest, volume and sets series; change %; stalled detection; deload exclusion.
- Sets per muscle in plan review, driven by `validateVolume`.
- "Last done" per exercise in Swap.
- The conditional sync indicator in the header.
- The Auto theme option.
- Redirects from old routes.
- Job resume on `/new`.

## Testing and docs

- Keep `src/lib/data` and `src/lib/domain` unit tests passing unchanged. Add unit tests for the new history and analytics selectors.
- Rewrite the Playwright specs in `frontend/tests/` against the new screens, keeping every behaviour they cover:
  - offline save
  - restart
  - concurrent tabs
  - conflict resolution
  - backup and restore
  - program editing
  - AI review
  - auth and account switch
  - storage integrity
  - performance readiness (the "visible main heading" readiness check needs a heading on the session screen)
- Run axe in both themes on: session, new plan, plan review, history detail and settings.
- Update `docs/frontend-parity.md` where it names screens.
- Refresh the README screenshots and workflow GIF per `AGENTS.md`:
  - The workout log screenshot becomes the session screen.
  - The "mesocycle calendar" screenshot becomes the session screen with the calendar dropdown open. Rename the file if the README caption changes.
  - The GIF shows: open the calendar, pick a planned session, log a set, reopen the calendar and see the ✓.

## Left to the builder

- Component breakdown, file layout and state management within the SvelteKit app. Reuse the `training` store API.
- Exact spacing scale. Base it on the mockups: 14 px phone gutter, 10–14 px row padding, 24 px titles, 18–19 px exercise names, 13 px labels.
- Whether Swap and Guide are routes or full-screen views. Back must return to the exact session state either way.
- Placement of plan-level editing controls on `/plan`, within the rules above.
- The SVG trace of the logo.
- How the calendar dropdown animates (or doesn't).

## Resolved after the builder check

- **One editor, two adapters.** `/plan` and `/plan/review` share the same view components (header, sets per muscle, day switcher, D7 rows, expanded table) over a common plan-view interface, with two adapters:
  - **Draft adapter:** edits the in-memory review object, as the current import review does. Start plan → `importMesoFromPlan`. Discard → drop it.
  - **Persisted adapter:** runs the existing replica commands (`upsertWeekTarget`, `applyWeekTargetForward`, `setDayOverride` and so on), so every edit saves and syncs as it does today.
  - Review drafts are not persisted across reloads. After a reload, a finished AI job reopens its review from the job result through `/new`'s resume row, as `restoreWorkflows` does today.
- **History identity is `exercise_id`** (the exercise library row), so history merges across plans. Swapping to a different exercise starts a separate history, because it is a different exercise. Custom exercises have library ids too. The route param is the exercise id.
- **Deload detection:** join each logged set → its session log → its mesocycle's deload weeks. Logs whose mesocycle was deleted count as non-deload.
- **e1RM:** use the existing `estimate1Rm(weight, reps, rir, "epley")`, including RIR as it does today. Skip sets with weight ≤ 0 or reps ≤ 0. A missing RIR counts as 0. Per session, take the best set.
- **Sparkline and week table:** one bar and one column per week of the block, whatever the block length (the table scrolls sideways past about 9 weeks). The REPS cell shows the target's `formatReps` text when sets differ, and editing it opens per-set entry. Day overrides (`setDayOverride`) apply: the table shows the effective targets for that day.
- **Back from Swap or Guide** restores the day, the open exercise and the active-set inputs. Day and active set stay in the URL as today; unsaved inputs are kept in memory for the session.
- **Fonts:** Barlow and Barlow Condensed are not in the repo yet. Source them from the upstream OFL release (Google Fonts / Jeremy Tribby), subset to Latin, and add the OFL text to `static/licenses/`.

## Calls made during design (not explicitly confirmed by the owner)

- The History index uses option A.
- Orange `#e84800 (light) / #ff4f00 (dark)` is reserved for target ticks and warnings.
- Dark palette values.
- Auto theme as the default.
- The sync indicator appears only when there's a problem.
- "Export previous app data" is dropped.
- Logo traced to SVG.
- Plans list styled like Settings.
- Epley for e1RM.
- Old routes redirect.
