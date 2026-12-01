# Training workspace layout

The application layout mounts AccountShell once so account changes, offline initialization and invite acceptance share the same lifecycle. Within a signed-in account, TrainingApp owns URL selection, the training store, command dispatch, workflow drafts and shared dialogs. AppShell wraps the selected view and receives navigation URLs, sync status and callbacks for account and sync management.

| Component | Desktop (1024px and above) | Mobile |
| --- | --- | --- |
| AppShell | Top bar with navigation, sync status and Account | Bottom tabs for Today, Mesocycle and History, with sync status and the full navigation drawer in the header |
| TodayView | Exercise set tables alongside session progress, plates and previous performance | Collapsible exercise tables with weight and rep steppers, RIR selection and a save button for the active set |
| MesoView | Weekly agenda in columns and a scrollable target timeline with pinned exercise names and week headings | Stacked weekly agenda, plus a scrollable target timeline |
| LogView | Session history table with dates, programs and completed set counts | Compact date, session and set columns |
| GenerateView | Program description and configuration side by side | Stacked, labelled editor fields |
| ImportView | File selection, job status and editable plan review | Same workflow with a horizontally scrollable target timeline |
| Sheet | Side drawer for contextual actions | Bottom sheet with native modal focus and Escape handling |

The Today route opens the active session. The Log route lists completed work across programs. Session links retain the existing log URL parameters for mesocycle, week, day and optional set. Views receive derived data and send edits back through TrainingApp. The data store and training domain remain the source of truth.

Shared surface, divider, text, spacing and workspace tokens live in frontend/src/app.css. Instrument Sans carries headings and interface copy. Fragment Mono aligns numeric training data.
