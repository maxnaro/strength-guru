# Layout

The app is designed for a phone held in one hand at the gym. Larger screens show the same screens in a centred column.

## Structure

`src/routes/+layout.svelte` mounts `Gate` (`src/lib/screens/Gate.svelte`) once. Gate handles sign-in, invitations, legacy data migration and opening the account's training data. It then mounts `Frame` (`src/lib/screens/Frame.svelte`), keyed on the account connection. Frame builds the app context (`src/lib/app/context.ts`): the training store, the `run` helper for commands, the global error, AI jobs and service worker updates. Each route renders one screen from `src/lib/screens/`. Screens read data from the training store and send changes through `training.command`. The data layer (`src/lib/data/`) and the training domain (`src/lib/domain/training.ts`) stay the source of truth.

| Route | Screen |
| --- | --- |
| `/` | Session: the day's exercises with set tables and a Log button, the calendar drop-down and the menu |
| `/swap`, `/guide` | Swap an exercise; exercise guides |
| `/plan`, `/plan/review` | Edit the active plan; review a new plan before starting it |
| `/plans`, `/new`, `/new/describe`, `/new/import` | Switch plans; create a plan by description, import or blank |
| `/history`, `/history/[exercise]` | History index; exercise detail |
| `/settings`, `/settings/invitations`, `/sync` | Settings; invitations; sync status and conflicts |

## Phone

- One column with a 14 px gutter. Screens start with a header bar (back arrow, title and sync status) under a 1.5 px ink rule. The session screen's header holds the plan name and week, which opens the calendar, plus the sync status and the ≡ menu.
- The menu (`src/lib/screens/session/Menu.svelte`) lists New plan, Edit plan, Plans, History and Settings from `menuLinks.ts`.
- Touch targets are at least 44 px. There is at most one primary button per screen. Secondary buttons use the B5 style: 1.5 px ink outline and a hard 2 px offset shadow.
- Warnings and errors are a flat tint bar with a 4 px ink left edge. The global error bar sticks to the top of the column.

## Desktop (720 px and above)

- Frame shows a top bar with the logo and the same links as the menu, so the session screen hides its ≡ button.
- Content stays in a 640 px column centred in the window (`.column` in `Frame.svelte`). Nothing switches to multiple columns.

## Visual system

Tokens live in `frontend/src/app.css`: paper, ink, rule and tint, plus signal orange, which is used only for plan-target ticks and warning markers and never for text. Every token has a light and a dark value. Corners are square. Barlow carries body text and Barlow Condensed in capitals carries headings, labels and numbers. Both are self-hosted in `static/fonts/`.
