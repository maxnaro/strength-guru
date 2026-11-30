# Training workspace layout

The application layout mounts AccountShell once so account changes, offline initialization and invite acceptance share the same lifecycle. Within a signed-in account, TrainingApp owns URL selection, the training store, command dispatch, workflow drafts and shared dialogs. AppShell wraps the selected view and receives navigation URLs, sync status and callbacks for account and sync management.

| Component | Desktop (1024px and above) | Mobile |
| --- | --- | --- |
| AppShell | Collapsible sidebar, account control at the foot, centered workspace | Compact header with sync status and a modal navigation drawer |
| TodayView | Set logger alongside session progress, plates and previous performance | Exercise list with inline set editing and day controls |
| MesoView | Week rows aligned to seven day columns | Weekly agenda with labelled day rows |
| LogView | Session history table with dates, programs and completed set counts | Compact date, session and set columns |
| GenerateView | Program description and configuration side by side | Stacked, labelled editor fields |
| ImportView | File selection, job status and editable plan review | Same workflow with a horizontally scrollable target timeline |
| Sheet | Side drawer for contextual actions | Bottom sheet with native modal focus and Escape handling |

The Today route opens the active session. The Log route lists completed work across programs. Session links retain the existing log URL parameters for mesocycle, week, day and optional set. Views receive derived data and send edits back through TrainingApp. The data store and training domain remain the source of truth.

Shared surface, divider, text, spacing and workspace tokens live in frontend/src/app.css. Archivo identifies headings, InterTight carries interface copy and JetBrainsMono aligns numeric training data.
