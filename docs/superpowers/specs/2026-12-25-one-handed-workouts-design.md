# One-handed workouts and rest times

Target 1.1, after 1.0.0 ships. Tracked in [#115](https://github.com/maxnaro/strength-guru/issues/115). Supersets and exercise notes follow in 1.2 ([#116](https://github.com/maxnaro/strength-guru/issues/116)).

## Intent

Make a normal workout comfortable with one hand on a phone. Today, swiping to change day has no visible hint, common actions sit in the top corners, and the rest timer is two minutes for every exercise.

## What happens today (read from e6ba2f4)

- The only visible day control is the small `WEEK 1 · Monday` label at the top left. Swiping moves one day.
- **Swap** and **Add set** are in the exercise menu at the upper right. **Log set** is mid-screen and scrolls with the page.
- The plan switcher and the training volume check are at the top right of Plan. Weekly review is under Progress.
- Rest is a fixed two minutes, held in memory. Closing the app loses it.
- Exercises have a name and a muscle group. Nothing marks a compound or an accessory.
- Only logging, editing and deleting sets work offline. Settings, swaps and plan edits need a connection.
- Saving any setting raises the same revision as a plan edit. A set queued offline on another device is then refused with `program_changed`.

## Goals

- Every common workout action except choosing an exercise out of order is in the bottom half of the screen.
- **Log set** stays in the same place between sets.
- Changing day is visible without instructions.
- Rest fits the lift, can be adjusted while it runs, and survives a restart.

## Non-goals

- Supersets, exercise notes, warm-up logging, and offline plan or settings changes.
- Alerts while the phone is locked. These wait for the native app (#106).
- Layout changes at 900 px and wider. The new rest behaviour applies there too.
- Moving controls on Progress and Profile, beyond the new rest settings.

## Anti-goals

- A common action that can only be reached by a swipe or long-press.
- A pop-up message, sheet handle or keyboard covering **Log set** while someone is entering a set.
- An exercise list that moves when a set is saved.
- A database schema change.
- A rest setting or tag change that puts sets queued on another device into conflict.

## Workout screen

Applies below 900 px. From top to bottom:

1. **Header.** Session title, sets logged and the progress bar.
2. **Target and last session**, side by side.
3. **Exercise list**, in plan order, with the current exercise highlighted.
4. **Saved sets** for the current exercise, in one row.
5. **Logging area**, fixed.
6. **Day control**, then the tabs.

### Exercise list

- Tapping a row makes that exercise current and keeps any unfinished entry, as today.
- When an exercise's sets are done, the app moves to the first unfinished set in plan order, as today. This is why the list may sit in the top half: a workout done in order never needs it.
- When the exercises do not fit, the list scrolls within its space and keeps the current exercise visible.

### Saved sets

The row keeps the same height whatever it holds, so the list above never moves.

| Saved | Shows |
| --- | --- |
| None | `No sets saved yet` |
| One | Set number, weight, reps, RIR and **Edit** |
| Two or more | One compact cell per set, such as `✓ 32 × 12` |

- Tapping the row or a cell loads that set into the logging area. The button becomes **Save set 2**, and **Cancel** and **Delete** replace **Swap** and **+ Set**. Delete still asks for confirmation.
- When the cells do not fit, the row scrolls sideways and starts at the newest set. That gesture does not change the day.
- A set waiting to sync, or in conflict, is marked in its cell with an icon and a screen reader label.

### Logging area

- **Rest row.** While resting: time left, **−15**, **+15** and **Skip**. Otherwise: the type and rest time, such as `Compound · 3:00 rest after this set`. The row keeps its height in both states, and also when the timer is off.
- **Set row.** Set number and exercise name, **Swap**, **+ Set** and the menu. The menu holds the exercise guide, progress, going to another set, removing an extra set, and the compound or accessory choice.
- **Fields.** Weight, reps and RIR. Dumbbell loads still say "per hand".
- **Log set.** Long-press still opens typed entry. The menu gains **Type a set**, so typed entry no longer depends on a long-press.
- When the keyboard opens, the logging area sits directly above it. The day control, tabs and saved sets are hidden until it closes.

### Day control

- `‹ Mon · Week 1 ›` sits directly above the tabs. The arrows move one day, including rest days, matching a swipe. They are disabled at the ends of the plan.
- Tapping the middle opens the day picker from the bottom, with **Today**.
- Rest days and completed workouts show the same control in the same place.

### What moves

- **Sync status** leaves the space beside the exercise name. The header shows it only when there is something to know: offline, pending or conflict. Tapping it opens the sync panel as today. Full status stays in Profile.
- **Load guidance** opens from the target card, which shows a hint when a suggestion exists. Dismissing a suggestion works as today.

### Other states

- **Workout complete.** The title changes as today. The logging area shows `All sets done` with **+ Set**.
- **Rest day.** Keeps **Next training day**, placed above the day control.
- **Imported history.** Read-only, with the day control and no logging area.

### Small screens and large text

- At 320 × 640 the target and last session cards are dropped. The target appears in the rest row while no timer runs, and the fields are prefilled from it.
- If the fixed parts leave less than two exercise rows visible, as in landscape or with very large text, the whole screen scrolls and nothing is fixed. Every action stays reachable.
- Touch targets are at least 44 px.

## Plan screen

Below 900 px, **Plans**, **Check volume** and **Today's session** sit in a fixed row above the tabs while the calendar or timeline scrolls. The two controls at the top right are removed. Weekly review stays under Progress. With large text the row wraps to two lines, with **Today's session** on its own line.

## Rest

### Times

- Compounds rest 3:00 and accessories 1:30 by default. Both can be set from 0:15 to 10:00 in steps of 15 seconds.
- One switch turns the rest timer off. The rest row then shows only the set target.
- These settings and the end sound live in a **Rest timer** section in Profile. They sync with the account and need a connection to change.
- Everyone moves from two minutes to the new defaults. The release notes say so.

### Compound or accessory

- Every built-in exercise ships with a tag. A test fails if a new built-in exercise has none.
- Custom and imported exercises count as accessories until changed.
- The choice is made in the exercise menu and applies to that exercise everywhere. Built-in tags come from the app; only changes are stored, as synced settings, so no schema change is needed.

### Sync

Changing a rest setting or tag must not raise the plan revision that queued sets are checked against, because it does not change the plan. The server and the browser app must agree on this. They ship together, and an app tab from before the update must still be able to log sets.

### Running timer

- Saving a new set starts rest. Editing a set does not, and neither does the last set of the workout.
- **−15** and **+15** change the time left. Reaching zero ends the rest. They, and **Skip**, work offline.
- One timer runs at a time. A new set replaces it.
- The timer stays visible when the exercise changes. On another day it is hidden but keeps running.
- The end time is stored on the device for the signed-in account. After a restart the timer shows the correct time left, or nothing if rest has ended. Signing out deletes it.
- Changing the rest settings affects the next rest, not the one running.

### While it runs

- The screen stays awake during rest while the workout is visible, where the browser supports it. It is released when rest ends, is skipped, or the app is hidden, and requested again on return.
- An end sound is available and off by default. It plays only while the app is open.
- If the browser refuses either one, the timer carries on without an error message.

## Pop-up messages

On Workout, every pop-up message appears above the logging area. This includes the notices from the background AI jobs work. A message may cover saved sets or the list, never the rest row or **Log set**.

## Approaches

1. **Exercise list above a fixed logging area (chosen).** Any exercise is one tap away and the whole session stays visible. The list falls in the top half, which is accepted because the app moves on by itself.
2. **A single row of exercises.** Reachable, but long names are cut off and distant exercises take several taps.
3. **A list pulled up from the bottom.** Everything is reachable, but the list is hidden until opened.

## Verification

Automated, in the existing Flutter and browser suites:

- **Log set** has the same position before and after the first, second and last set of an exercise.
- At 393 × 852, the rest controls, **Swap**, **+ Set**, the fields, **Log set** and the day control are all in the bottom half.
- At 320 × 640 and at 200% text there is no overflow and every action can be reached.
- Rest uses the right time for each type, adjusts, skips, stays off when switched off, and survives a reload.
- Logging, adjusting rest and restarting work offline, and the set syncs once.
- A set queued offline on one device still syncs after another device changes a rest setting or tag.
- A pop-up message never overlaps the logging area.
- Screens at 900 px and wider keep their layout.

By hand on a physical iPhone, installed to the Home Screen:

- Open, log, rest, swap, add a set and change day with one hand, without reaching into the top half.
- The logging area sits correctly above the real keyboard.
- The screen stays awake during rest, and the end sound plays with the silent switch on and off. Record what happens, including if it is not supported.

## Delivery

Separate pull requests, each usable alone:

1. Compound and accessory tags, rest settings and a timer that survives restart, in the current layout.
2. The workout screen and message placement.
3. The Plan screen row.
4. Screen wake and end sound.

The pull requests that change a pictured screen also refresh the README screenshots and workflow GIF. The Figma frames that mirror the app are updated when the layout ships.

## Left to the builder

Widget structure, setting names, the on-device storage format and animation details.
