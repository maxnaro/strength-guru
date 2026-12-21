# Training view audit for issue 72

A fresh reviewer compared [PR 73 at 7074bfd](https://github.com/maxnaro/strength-guru/tree/7074bfd/docs/screenshots) with the [interactive HTML and gallery](https://github.com/maxnaro/strength-guru/blob/18c66d6ec275a6ad656ee48ec3578634517ba718/docs/issue-72/Strength-Guru.html). The review covered the workout, calendar, weekly volume, block report and appearance controls in [issue 72](https://github.com/maxnaro/strength-guru/issues/72). The app uses the seeded program, so its exercises, dates and history differ from the prototype examples.

## Findings and verification

1. **Open a session and log a set.** The [old logger](https://github.com/maxnaro/strength-guru/blob/7074bfd/docs/screenshots/workout-log.png) carried six reps into a set prescribing twelve. The [updated logger](screenshots/workout-log.png) starts fresh sets at the prescribed reps and RIR. Previous performance stays in the comparison card. A matching previous load or a recent load can still suggest a weight.
2. **Switch exercises and return.** Empty and partially entered values used to revert to the last valid number. Drafts now keep the field text until submission. Check the draft, save it, then edit and cancel. The browser test verifies that only one record reaches the server. Offline records show Queued until acknowledged.
3. **Resize the workout.** [The old desktop view](https://github.com/maxnaro/strength-guru/blob/7074bfd/docs/screenshots/desktop.png) stretched the form across the page. [Desktop workout](screenshots/desktop.png) now pairs it with the session outline from T01. The week picker scrolls independently so resizing preserves the selected day. [Narrow workout](screenshots/narrow-workout.png) follows S05 and S06 with stacked fields for a 320 px viewport or enlarged text.
4. **Open Plan.** The [mobile calendar](screenshots/session-calendar.png) has taller controls, a legend covering every week, and a persistent report action. [Desktop Plan](screenshots/desktop-plan.png) pairs the calendar and timeline as in T02. Check marks and D labels distinguish logged days and deloads.
5. **Review training.** [Weekly volume](screenshots/progress.png) links to the block report. [Desktop Progress](screenshots/desktop-report.png) pairs adherence and actual versus planned averages with exercise trends as in T03. A scheduled day counts once when it has a completed set. Rest days are excluded. Each average uses only sets with both values available.
6. **Change appearance.** The workout sun or moon button switches directly between [dark](screenshots/kimbie.png) and [light](screenshots/kimbie-light.png). Profile retains system mode and palette settings.

## Evidence limits

The [walkthrough](screenshots/workflow.gif) and screenshots use Chromium with the disposable test server. Phone captures use the Playwright iPhone 16 profile at 393 × 852 and 3× scale, with a separate 320 px check. These checks do not establish physical iOS or screen-reader behavior. The full gallery also contains proposed features outside this review, including watch views.

## Weekly volume counting rules

Open Plan or Progress and select a muscle row to inspect its completed and planned sets. Day 1 is the first day of the selected training week. Each scheduled slot counts once per scheduled day, using its number of rep targets or three sets when the target is missing. A week-specific schedule replaces that day's default, including on deloads.

Each completed entry counts once for the exercise's assigned muscle group. Compound lifts receive no extra credit for secondary muscles. Custom exercises use the same rule, and unknown groups appear under Other. Completed extras count even on unscheduled days. Drafts do not count. The logger has no warmup flag, so leave warmups unlogged to exclude them. Editing a completed set changes its details, and clearing completion removes it from the total.

## Follow-up verification

- The logger widget test starts at 32 kg × 11 with 2 RIR, restores a 27.5 kg per hand × 9 draft with 1 RIR after switching exercises, then checks the timer, cancelled edit and single saved row.
- The Chromium offline test uses a separate seeded session. It cancels an edit, closes and reopens the workout, then drops the first successful set acknowledgement. The retry uses the same operation ID and leaves one new server row.
- The exercise picker and saved-set tests cover light and dark themes. Saved-set actions are checked at 320 × 568 with doubled text and at 1280 × 800. Palette tests check selected text and control pairs across all six presets.
- In Exercise trends, expand Records across blocks to compare the same exercise ID across blocks. Load and rep records use the highest recorded value. Estimated 1RM uses load × (1 + reps ÷ 30). Only completed sets with the required positive values qualify. Equal scores share the record.
- The workout explanation uses the latest matching set. It avoids progression advice when the date is unavailable or at least 14 days old. Multi-week plateau detection remains in Weekly review.
