# Redesign handoff: plain logbook

This document hands the "plain logbook" redesign of the SvelteKit frontend to an implementing agent. The design keeps every current feature and its copy, and changes only presentation: a simpler, web-native look built from semantic HTML, native controls, two typefaces and a small set of pastel weight-plate colours.

The source of truth for layout and states is the set of mockups in [`mockups/`](mockups/). The live design canvas is private; everything needed is in this folder.

## Goal and scope

- Restyle the existing app (`frontend/src`) to match the mockups at desktop (1280 px) and phone (390 px) widths.
- Keep behaviour, data flow, stores, API calls, routes and copy exactly as they are. The redesign is presentational. Where a mockup and the code disagree on behaviour or wording, the code wins; raise the difference in the pull request.
- Do not add features. Do not remove features, even if a mockup omits one by accident.
- Light mode is drawn. Derive dark mode from the same structure using the existing `data-theme="dark"` switch (see "Dark mode").

## How to read the mockups

Each `*.dc.html` file is one screen or state drawn as static HTML with inline styles. They render only inside the design canvas, so read them as source: the markup gives structure, controls, labels and states, and the inline styles give spacing, colour and type. Ignore these canvas-specific parts:

- `<script src="./support.js">`, `<x-dc>`, `<helmet>`, `<sc-for>`, `<sc-if>` and the trailing `data-dc-script` block (a template runtime; loops and conditionals are expanded from `renderVals()`).
- The injected font block marked `<!-- fonts:fragment-slab -->`, which uses `!important` to force fonts. Implement fonts in the base stylesheet instead.
- `readonly` on inputs and `<dialog open>` positioning (static drawing only).
- Values in square brackets, such as `[…]` or `[version]`, are runtime placeholders.

Screens labelled "phone" are 390 × 844; all others are 1280 × 800 unless noted.

## Design tokens

### Typography

| Role | Typeface | Notes |
| --- | --- | --- |
| All UI text and headings | Instrument Sans (variable, 400–700) | Headings use weight 600 and `letter-spacing: -0.01em`. |
| Numbers in inputs, selects, table cells, progress | Fragment Mono (400) | Keeps weights, reps, RIR and targets aligned. |

- Self-host both as `woff2` in `frontend/static/fonts/` with `@font-face` in `src/app.css`, as the app does today. Add their OFL licences to `frontend/static/licenses/`.
- Remove Archivo, Inter Tight and JetBrains Mono, their `@font-face` rules and licences, once nothing references them.
- Use `font-variant-numeric: tabular-nums` on `body`.
- Font sizes are limited to this scale: 13, 15, 17, 20, 28 and 34 px. Body text is 15 px; secondary labels are 13 px; page titles are 28 px.

### Colour (light)

| Token | Value | Use |
| --- | --- | --- |
| Background | `#ffffff` | Page and sheet surfaces |
| Text | `#1c1c1e` | Primary text |
| Secondary text | `#6b6b70` | Labels, metadata |
| Border | `#e3e3e6` | Section rules, table rules |
| Faint rule | `#f0f0f2` | Row separators inside tables |
| Input border | `#c8c8ce` | Text inputs, selects, secondary buttons |
| Primary / link | `#0a5fd0` | Links, primary buttons (white text) |
| Accent | `#c8483f` | Progress bars, log checkmarks, destructive actions |
| Logged row tint | `#fdecea` | Background of logged set rows |

Map these onto the existing custom properties in `src/app.css` (`--bg`, `--surface`, `--text`, `--dim`, `--border`, `--accent` and so on) rather than hard-coding them in components.

### Session colours (pastel weight plates)

Each training day keeps its current colour, softened to a pastel loosely based on Olympic plates. They mark sessions only (dots, chips, the plate icon beside a session title), never text on white.

| Session | Fill |
| --- | --- |
| Chest & Shoulders | `#f4b4ad` |
| Quads & Calves | `#f5dc8a` |
| Back | `#b3c8f0` |
| Glutes & Hamstrings | `#efb6d9` |
| Triceps & Biceps | `#b5e0bf` |

The existing per-group colour logic stays; only the palette changes. Text on a pastel fill is `#1c1c1e`.

### Components and controls

- Use native elements: `<button>`, `<a href>`, `<input>`, `<select>`, `<details>`/`<summary>`, `<dialog>`, `<table>`, `<progress>`. Style them lightly; do not rebuild them from `<div>`s.
- Primary button: `#0a5fd0` fill, white text, 6 px radius. Secondary: white fill, 1 px `#c8c8ce` border. Destructive: `#c8483f` text and border.
- No shadows, gradients or card chrome. Sections are separated by 1 px rules.
- Touch targets are at least 44 px on phone.
- Keep the existing `Icon` component (Material icons) for icons.

### Logo

The header brand shows the kettlebell logo from `frontend/static/icon.png` (about 18 × 24 px) before the "StrengthGuru" wordmark, in place of the current `fitness_center` icon in `AppShell.svelte`. In the mockups it appears as `<img src="/_blob/…">`; use the static file.

## Layout decisions

- **Header:** a top bar on desktop: logo and "StrengthGuru", then Today / Mesocycle / Log / Generate / Import, then the sync status button and Account. This replaces the desktop sidebar. On phone, keep the "Open navigation" button and drawer (`Gap-Phone-Nav-Drawer`).
- **Content width:** keep `--workspace-width: 1120px`, centred.
- **Sheets:** the existing `Sheet` component stays a right-docked panel on desktop and a bottom sheet on phone (`Phone-RepCalc` shows the phone form).
- **Today (decided):** the logbook table of sets. Each exercise is a `<details>` section whose summary shows the name, target and a logged count such as `1/4`. Inside, a table has columns Set, Target, kg, Reps, RIR and Logged. The active set row has the inputs, the ADJUST RIR select and an explicit "Log set" button; logged rows are tinted and show a checkmark; later sets show targets as placeholders. All current `SetRow` states and actions remain (edit a logged set, add set, guide, swap, target, validation errors, RIR-below-plan highlight, DONE).
- **Mesocycle calendar (decided):** the agenda list: weeks as sections, days as rows with the session name and its colour, Today marker, started checkmark, and per-week Deload toggle and delete. The Timeline view keeps its week-by-day target grid.

## Screen map

Mockup file names are under `mockups/`. Components are in `frontend/src/lib/components/` unless noted.

### Today (`TodayView.svelte`, `SetRow.svelte`, `Stepper.svelte`, `Plate.svelte`)

| Mockup | State |
| --- | --- |
| `Main.dc.html` | Today, active session, desktop (with Session overview, Plate calculator, Exercise history panel) |
| `E-Session.dc.html` | Today, active session, phone |
| `Gap-Today-Week2.dc.html` | Another day: Today shortcut, DONE exercise, RIR below plan, set validation error, target history |
| `Gap-Today-Rest.dc.html`, `Phone-Rest.dc.html` | Recovery day, desktop and phone |
| `Gap-Today-Starts-Soon.dc.html` | "Your mesocycle starts soon." |
| `Gap-Phone-Today-Complete.dc.html` | "Mesocycle complete!" |
| `Gap-Plate-Calculator.dc.html` | Plate calculator states |
| `Session-RepCalc.dc.html`, `Gap-RepCalc-Reps.dc.html`, `Phone-RepCalc.dc.html` | Rep Calculator: Est. 1RM, Reps and Weight modes |
| `Session-Swap.dc.html` | Swap Exercise sheet |
| `Training-Picker.dc.html` | Choose exercise sheet |
| `Gap-Guides.dc.html` | Exercise guide: loading, error, loaded |

### Mesocycle (`MesoView.svelte`)

| Mockup | State |
| --- | --- |
| `Training-Meso.dc.html` (1280 × 1240), `E-Calendar.dc.html` | Calendar (agenda), desktop and phone |
| `Planning-Timeline.dc.html` (1280 × 1780), `Gap-Phone-Timeline.dc.html` (390 × 2300) | Timeline, desktop and phone |

### Mesocycle sheets (`TrainingApp.svelte`)

| Mockup | Sheet |
| --- | --- |
| `Programs.dc.html` | `switcher` (Mesocycles) |
| `Gap-Name-Meso.dc.html` | `name`: new, rename, duplicate mesocycle |
| `Gap-Action-Sheets.dc.html` | Mesocycle, day and exercise action sheets |
| `Plan-Edit.dc.html` | `program` (edit day) |
| `Gap-Day-Picker.dc.html` | Swap day, duplicate day, no empty days |
| `Planning-Target.dc.html` | `target` (week target) |
| `Progression.dc.html` | `arc` (progression arc) |
| `Planning-Set-Week.dc.html` | `week` (Set Current Week) |
| `Volume.dc.html`, `Gap-Volume-States.dc.html` | `volume` (Volume Check) before and after running |
| `Gap-Confirm-Training.dc.html`, `Gap-Confirm-Other.dc.html` | All `confirm` dialogs |

### Generate, import and log (`GenerateView.svelte`, `ImportView.svelte`, `LogView.svelte`)

| Mockup | State |
| --- | --- |
| `System-ImportStart.dc.html`, `Gap-Import-Locked.dc.html` | Import start, and with AI locked |
| `Jobs.dc.html` | `jobs` sheet over the building state |
| `Import.dc.html`, `Gap-Import-Review-Saving.dc.html` | Review training block, and saving |
| `System-ImportFailed.dc.html` | Failed job |
| `Generate.dc.html`, `Gap-Generate-Locked.dc.html`, `Phone-Generate.dc.html` | Generate Program, AI locked, phone |
| `Log.dc.html`, `Gap-Log-Empty.dc.html`, `Phone-Log.dc.html`, `Gap-Phone-Log-Empty.dc.html` | Workout log with entries and empty, desktop and phone |

### Account and sync (`AccountShell.svelte`, `TrainingApp.svelte`, `AppShell.svelte`)

| Mockup | State |
| --- | --- |
| `Account.dc.html` | Account sheet |
| `System-About.dc.html` | `about` sheet |
| `Restore.dc.html` | `restore` sheet |
| `Sync.dc.html`, `Gap-Sync-Conflicts-Set.dc.html`, `Gap-Sync-Conflicts-Program.dc.html`, `Gap-Sync-Offline.dc.html` | `sync` sheet: conflicts by type, offline |
| `Gap-Pending-Changes.dc.html`, `Gap-Pending-Empty.dc.html` | `pending` sheet |
| `Gap-Sheet-Empty-States.dc.html` | Empty pending and jobs sheets |
| `Gap-Sync-Status.dc.html` | Sync status variants in the header |

### Sign-in and app states

| Mockup | State |
| --- | --- |
| `Gap-Entry-States.dc.html`, `SignIn.dc.html` | Account entry: checking, sign in, invitation variants, errors |
| `Phone-Migrate.dc.html`, `Gap-Phone-Migrate-Error.dc.html` | Import previous app data |
| `Gap-Phone-Nav-Drawer.dc.html` | Phone navigation drawer |
| `Empty.dc.html` | "No active mesocycle." |
| `Gap-Banners.dc.html` | Loading, loading error, notices, toasts |

## Known gaps in the mockups

- Only the Rep Calculator is drawn as a phone bottom sheet; apply the same treatment to every sheet on phone.
- Several small dialogs are drawn side by side on one board instead of over a page.
- The non-owner Account sheet is not drawn; it is the owner sheet without the owner-only sections.
- Dark mode is not drawn.
- Some demo values are illustrative (week 2 logged weights, progression arc start and finish values).

## Dark mode

Keep the existing light and dark themes and the Appearance select. For dark, reuse the current dark surface and text tokens, keep the primary and accent hues with enough contrast on dark surfaces, and darken the pastel session fills slightly so dark text on them still passes 4.5:1. Check every screen in both themes.

## Delivery

1. Work on a branch from `feat/responsive-training-workspace`.
2. Split commits logically with conventional commit messages, for example `style(frontend): adopt Instrument Sans and Fragment Mono`, then tokens, header, Today, Mesocycle, sheets. Follow the commit rules in `AGENTS.md`.
3. Run `npm run check`, `npm test` and `npm run test:browser` in `frontend/`, and fix failures. Update browser tests whose selectors depend on changed markup without weakening what they assert.
4. Refresh the README screenshots and workflow GIF as `AGENTS.md` describes, since the GUI they show changes.
5. Open a pull request that lists any place where the mockups and the code disagreed and how it was resolved.
