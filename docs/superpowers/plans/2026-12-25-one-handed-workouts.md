# One-handed Workouts Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Put common workout actions within thumb reach on phones and give compounds and accessories their own rest times.

**Architecture:** Rest settings and exercise kinds are synced settings with their own sync resources, so changing them never touches the plan revision. The running timer lives on the device. Below 900 px, `_DayView` hands its data to a new `PhoneWorkout` widget with a fixed logging area; wider screens keep the current widgets.

**Tech Stack:** Flutter 3.50.4, Riverpod 3, Drift, Dart 3.14 server, TypeScript browser replica (Vitest), Playwright.

**Spec:** `docs/superpowers/specs/2026-12-25-one-handed-workouts-design.md`

## Global Constraints

- Do not start until 1.0.0 is released. Rebase on `main` first; the background AI jobs work changes `main.dart` and adds snack bars.
- Database schema version stays 8.
- Rest defaults: compound 180 s, accessory 90 s. Range 15 to 600 s in steps of 15.
- The new layout applies below 900 px. At 900 px and wider only the rest behaviour changes.
- Touch targets are at least 44 px.
- No common action is available only by swipe or long-press.
- No code comments. Descriptive names, short functions. Reuse `lib/theme` and `lib/widgets`. Gaps between stacked buttons scale with the text.
- Reduced motion shows the final state at once. Nothing animates on first build.
- Conventional commits, with no `Co-authored-by` or other attribution.
- Run `dart format` on changed files and `flutter analyze` before each commit.

## Commands

Flutter is not installed on the host. Build a test image once, and again when dependencies change:

```sh
docker build --target flutter-source -t sg-flutter:source .
printf 'FROM sg-flutter:source\nRUN flutter pub get --enforce-lockfile && cd ../../packages/strength_guru_core && dart pub get\n' | docker build -t sg-flutter:test -
```

`sgt` below means this shell function, run from the repository root:

```sh
sgt() { docker run --rm \
  -v "$PWD/apps/flutter/lib:/source/apps/flutter/lib:ro" -v "$PWD/apps/flutter/test:/source/apps/flutter/test:ro" \
  -v "$PWD/packages/strength_guru_core/lib:/source/packages/strength_guru_core/lib:ro" \
  -v "$PWD/packages/strength_guru_core/test:/source/packages/strength_guru_core/test:ro" \
  --entrypoint sh sg-flutter:test -c "$1"; }
```

- App: `sgt "flutter test --no-pub test/NAME_test.dart"`. Full suite: two shards at once with `-j 3 --total-shards 2 --shard-index 0` and `1`.
- Core: `sgt "cd ../../packages/strength_guru_core && dart test"`.
- Server: `dart test` in `server`, in a `dart:3.14.0` container with the repository mounted.
- Replica: `npm test` in `apps/flutter`.
- Browser: build as in `docs/self-hosting.md`, then `npm run test:browser`, with `TEST_BROWSER=firefox` and `webkit` as well.

## Review Focus

- Opening the keyboard on a small phone changes the layout; the focused field must keep its focus and text (Task 6).
- Tapping −15 repeatedly near zero ends the rest once and never shows a negative time (Task 4).
- A timer left over from yesterday shows nothing after reopening (Task 4).
- An exercise with six or more saved sets scrolls its row without changing the day (Task 7).
- A malformed or out-of-range stored setting falls back to the default instead of breaking the workout (Task 3).

## Pull requests

| Branch | Tasks |
| --- | --- |
| `feat/rest-times` | 1–4 |
| `feat/one-handed-workout` | 5–9 |
| `feat/plan-actions` | 10 |
| `feat/rest-presence` | 11 |

Each branches from the one before.

---

### Task 1: Compound and accessory tags

**Files:** Modify `packages/strength_guru_core/lib/db/default_exercises.dart`, `packages/strength_guru_core/lib/db/plan.dart`. Test `packages/strength_guru_core/test/exercise_kind_test.dart`.

**Interfaces:** Produces `enum ExerciseKind { compound, accessory }` and `ExerciseKind defaultExerciseKind(String name)` in `default_exercises.dart`. `GlobalExerciseDef` gains a third required positional `ExerciseKind kind`. `ExerciseDef` gains a required named `kind`. A new built-in exercise without a kind does not compile.

- [ ] **Step 1: Write the failing test**

```dart
test('names decide the default kind', () {
  expect(defaultExerciseKind('Back Squat'), ExerciseKind.compound);
  expect(defaultExerciseKind('  back squat '), ExerciseKind.compound);
  expect(defaultExerciseKind('Barbell Shoulder Press'), ExerciseKind.compound);
  expect(defaultExerciseKind('Cable Lateral Raises'), ExerciseKind.accessory);
  expect(defaultExerciseKind('My own press'), ExerciseKind.accessory);
});

test('an exercise listed twice has one kind', () {
  final kinds = <String, Set<ExerciseKind>>{};
  for (final def in kAllDefaultExercises) (kinds[def.name] ??= {}).add(def.kind);
  for (final def in kExercises) (kinds[def.name] ??= {}).add(def.kind);
  expect(kinds.entries.where((entry) => entry.value.length > 1), isEmpty);
});
```

- [ ] **Step 2: Run it.** Expected: compile failure, `defaultExerciseKind` not defined.
- [ ] **Step 3: Tag every exercise.** `defaultExerciseKind` looks up the trimmed, lower-case name in both lists and returns `accessory` when absent. These are compounds; every other entry is an accessory:

  - **Chest:** every bench, machine, floor, pin, guillotine, hex, landmine and single-arm press; every push-up except Serratus and Scapular; chest dips. Not Svend Press.
  - **Shoulders:** Overhead Barbell Press (Standing), Seated Barbell Press, Push Press, Push Jerk, Dumbbell Shoulder Press, Arnold Press, Single-arm Dumbbell Press, Landmine Press, Z-press, Behind-the-neck Press, Machine Shoulder Press, Smith Machine Press, High Pulls, all Upright Rows, Handstand Push-ups, Pike Push-ups.
  - **Back:** all deadlifts, Rack Pulls, all pull-ups and chin-ups except Scapular, all pulldowns except Straight-arm, all rows, Good Mornings.
  - **Biceps:** Chin-ups (Biceps Focus). **Triceps:** Close-grip Bench Press, JM Press, Dips (Triceps-focused), Bench Dips, California Press, Board Press. **Forearms:** Towel Pull-ups.
  - **Quads:** all squats except Sissy and Spanish, all lunges, Step-ups, Leg Press.
  - **Hamstrings:** all deadlifts, Kettlebell Swings. **Glutes:** all hip thrusts.
  - **Other:** Power Clean, Hang Clean, Full Clean, Power Snatch, Thrusters, Turkish Get-ups, Sled Pushes, Sled Pulls, Wall Balls.
  - **Demo program (`kExercises`):** Dips, Machine Shoulder Press, Barbell Shoulder Press, Zercher Squat, Smith Machine Squat, Hack Squat, Pull-ups, Pendlay Rows, Uni-lateral Lat Pulldowns, Machine Rows, Cable Rows, Zercher Deadlifts, RDLs, Machine Hip Thrust, Chin-ups.

- [ ] **Step 4: Run the core suite.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(core): tag built-in exercises as compound or accessory`.

### Task 2: Settings that leave the plan revision alone

**Files:** Modify `packages/strength_guru_core/lib/sync/protocol.dart`, `packages/strength_guru_core/lib/sync/client.dart`, `apps/flutter/replica/lib/data/index.ts`. Test `server/test/sync_test.dart`, `apps/flutter/replica/lib/data/index.test.ts`.

**Interfaces:** Produces `bool isPlanIndependentSetting(String key)` in `protocol.dart`: true for keys starting `rest_` or `exercise_kind:`. For those, `commandResource` returns `setting:<key>`. `resource()` in `index.ts` applies the same rule. All other settings keep the resource `program`, so tabs from before the update still work.

- [ ] **Step 1: Write the failing server test**, using the existing `device()` helper:

```dart
test('a set queued offline survives a rest setting changed elsewhere', () async {
  final phone = await device();
  final desktop = await device();
  final meso = (await phone.db.getActiveMesocycle())!;
  final slot = (await phone.db.select(phone.db.exerciseSlots).get()).first;
  online = false;
  final session = await phone.db.getOrCreateSessionLog(meso.id, 0, 0);
  await phone.db.upsertSetEntry(
    sessionId: session.id, exerciseId: slot.exerciseId, slotId: slot.id,
    setIndex: 0, weight: 80, reps: 8, rir: 2, done: true,
  );
  await phone.synchronize().catchError((Object _) {});
  online = true;
  await desktop.db.setSetting('rest_compound_seconds', '240');
  await desktop.db.setSetting('exercise_kind:${slot.exerciseId}', 'accessory');
  await phone.synchronize();
  expect(phone.conflicts, 0);
  expect(phone.pending, 0);
  expect((await server.getSetsForSession(session.id)).single.weight, 80);
  expect(await phone.db.getSetting('rest_compound_seconds'), '240');
});
```

  Add a second test: changing `rest_compound_seconds` twice from one device, then once from the other, ends with the last value and no conflict.

- [ ] **Step 2: Write the failing replica test.** `training.command('setSetting', {key: 'rest_sound', value: 'on'})` posts `expectedRevision` equal to the revision of `setting:rest_sound`, not of `program`, and resolves. `target_guidance` still posts the `program` revision.
- [ ] **Step 3: Run both.** Expected: the server test fails with a conflict count of 1.
- [ ] **Step 4: Implement.** `Store.command` needs no change, because it already uses `commandResource`. In both clients, take the resource and expected revision from the shared rule. Where code uses `resource == 'program'` to mean "not a logging command", test the command type instead: in `client.dart` where the outbox row and result are written, and in `index.ts` in `programCommand` and `finalizeAccepted`.
- [ ] **Step 5: Run the server, core and replica suites.** Expected: PASS.
- [ ] **Step 6: Commit** `fix(sync): keep rest settings out of the plan revision`.

### Task 3: Rest settings

**Files:** Create `apps/flutter/lib/services/rest_settings.dart`, `apps/flutter/lib/widgets/rest_settings_section.dart`. Modify `apps/flutter/lib/screens/account_profile_screen.dart`. Test `apps/flutter/test/rest_settings_test.dart`, `apps/flutter/test/profile_test.dart`.

**Interfaces:** Produces:

```dart
typedef RestSettings = ({bool enabled, int compoundSeconds, int accessorySeconds, bool sound});
RestSettings readRestSettings(Map<String, String> stored);
final restSettingsProvider = StreamProvider<RestSettings>(...);
final exerciseKindProvider = StreamProvider.family<ExerciseKind, Exercise>(...);
Future<void> setExerciseKind(AppDatabase db, Exercise exercise, ExerciseKind kind);
int restSecondsFor(RestSettings settings, ExerciseKind kind);
String formatRest(int seconds);
```

Keys: `rest_timer` and `rest_sound` (`on`/`off`, defaults `on` and `off`), `rest_compound_seconds`, `rest_accessory_seconds`, `exercise_kind:<exerciseId>` (`compound`/`accessory`).

- [ ] **Step 1: Write failing tests.**

```dart
expect(readRestSettings({}), (enabled: true, compoundSeconds: 180, accessorySeconds: 90, sound: false));
for (final bad in ['', 'abc', '0', '-15', '601', '20']) {
  expect(readRestSettings({'rest_compound_seconds': bad}).compoundSeconds, 180);
}
expect(readRestSettings({'rest_timer': 'off'}).enabled, isFalse);
expect(formatRest(90), '1:30');
```

  Also: a stored `exercise_kind` wins over the built-in tag, an unknown stored value falls back to it, and a renamed or custom exercise is an accessory.
- [ ] **Step 2: Write the failing Profile test.** A **Rest timer** heading holds a **Rest timer** switch, and **Compound rest** `3:00` and **Accessory rest** `1:30` steppers. One tap on the compound increase button stores `195`. At 600 the increase button is disabled. A failed save shows `Could not save the rest timer setting.` and keeps the old value.
- [ ] **Step 3: Run them.** Expected: FAIL.
- [ ] **Step 4: Implement**, following `targetGuidanceProvider` for reading and the **Target guidance** row for saving and failure. Reuse `SGStepper` and `SGListItem`. Task 11 adds the **End sound** switch.
- [ ] **Step 5: Run them, then commit** `feat(flutter): set rest times for compounds and accessories`.

### Task 4: A rest timer that adjusts and survives a restart

**Files:** Create `apps/flutter/lib/services/rest_timer.dart`, `rest_timer_native.dart`, `rest_timer_web.dart` (same folder), `apps/flutter/lib/widgets/rest_row.dart`. Modify `apps/flutter/lib/screens/log_screen.dart`, `apps/flutter/lib/screens/body_weight_screen.dart`. Test `apps/flutter/test/rest_timer_test.dart`, `apps/flutter/test/workout_logger_test.dart`, `apps/flutter/tool/browser/tests/flutter-workout.spec.ts`.

**Interfaces:** Produces:

```dart
class RestTimer { final DayKey day; final DateTime endsAt; final int totalSeconds; }
class RestTimerStore { Future<RestTimer?> read(); Future<void> write(RestTimer? timer); }
final restTimerProvider = AsyncNotifierProvider<RestTimerController, RestTimer?>(...);
class RestTimerController {
  Future<void> start(DayKey day, int seconds);
  Future<void> adjust(int seconds);
  Future<void> clear();
}
class RestRow extends ConsumerWidget {
  const RestRow({required DayKey day, required ExerciseKind kind, required String idleTarget, bool showTarget});
}
```

The store follows `guidance_dismissal.dart`: the browser uses `readDraft`/`writeDraft` with key `rest-timer`, native uses `onDeviceJson`. `restTimerProvider` replaces `_restDeadlinesProvider`, `_restDuration` and `_RestTimer`.

- [ ] **Step 1: Write failing controller tests** with an in-memory store and an injected `DateTime Function() now`:
  - `start(day, 180)` then a new container over the same store returns the same `endsAt`.
  - A stored timer whose `endsAt` has passed reads as null, including one from yesterday. Unreadable stored data reads as null.
  - `adjust(15)` moves `endsAt` by 15 s and `totalSeconds` grows when the remaining time exceeds it.
  - With 10 s left, `adjust(-15)` twice clears the timer once and leaves null.
  - `start` on a second day replaces the first.
- [ ] **Step 2: Write failing widget tests** in `workout_logger_test.dart`:
  - Logging a compound set shows `3:00` and **−15**, **+15**, **Skip**; an accessory shows `1:30`.
  - Editing a saved set while resting leaves the timer unchanged. Logging the last set of the workout starts none.
  - With `rest_timer` off no timer starts and the row shows the set target.
  - Changing the setting while resting does not change the running timer.
  - The timer is hidden on another day and shown again on return.
  - The exercise menu item `Rest as accessory` / `Rest as compound` changes the idle text. Idle text is `Compound · 3:00 rest after this set`.
- [ ] **Step 3: Run them.** Expected: FAIL.
- [ ] **Step 4: Implement.** `RestRow` is 52 px high at normal text size in every state. `_logSet` gains `bool finishesWorkout`, computed in `_DayView` as every other set being done. Rest is started without waiting for storage. `signOutForgettingBodyWeight` also clears the timer, and still signs out if clearing fails. Put `RestRow` where `_RestTimer` was in the current layout, at every width.
- [ ] **Step 5: Add a browser test:** log a set, go offline, tap **+15**, reload, and see the timer still running with the set present once after reconnecting.
- [ ] **Step 6: Run the full suites, refresh `docs/screenshots/workout-log.png`, `desktop.png` and `workflow.gif`, and note the change from 2:00 in the 1.1 release notes.**
- [ ] **Step 7: Commit** `feat(flutter): adjust rest and keep it across restarts`.

### Task 5: Split target from entry

No visible change. The phone layout needs the target cards and the entry fields in different places.

**Files:** Create `apps/flutter/lib/widgets/set_target.dart`, `apps/flutter/lib/widgets/set_entry_form.dart`. Modify `apps/flutter/lib/widgets/set_row_active.dart`. Test: the existing `workout_interactions_test.dart` and `workout_logger_test.dart`, unchanged.

**Interfaces:** Produces:

```dart
typedef SetTargetView = ({double? weight, SetEntry? previous, String? guidance, bool dismissed, SetInput prefill});
SetTargetView watchSetTarget(WidgetRef ref, SetTargetRequest request);
class SetTargetCards extends StatelessWidget { ... }
class SetGuidance extends ConsumerWidget { ... }
class SetEntryForm extends ConsumerStatefulWidget { ... }
class SetEntryFormState { Future<void> describeSet(); }
```

`SetTargetRequest` carries the target inputs `SetRowActive` takes today. `SetEntryForm` owns the controllers, draft, validation, error text, saving state and typed entry. `SetRowActive` composes these.

- [ ] **Step 1: Run both test files.** Expected: PASS before any change.
- [ ] **Step 2: Extract**, keeping field keys, labels and semantics identical.
- [ ] **Step 3: Run both files and the full suite.** Expected: PASS with no test edits.
- [ ] **Step 4: Commit** `refactor(flutter): separate the set target from set entry`.

### Task 6: Logging area and layout choice

**Files:** Create `apps/flutter/lib/services/workout_layout.dart`, `apps/flutter/lib/widgets/logging_area.dart`. Test `apps/flutter/test/workout_layout_test.dart`, `apps/flutter/test/logging_area_test.dart`.

**Interfaces:** Consumes `RestRow`, `SetEntryForm`. Produces:

```dart
enum WorkoutLayout { full, compact, loggingOnly, scrolling }
double loggingAreaExtent(TextScaler scaler);
WorkoutLayout chooseWorkoutLayout({required double height, required TextScaler scaler, required bool keyboardOpen});
class LoggingArea extends ConsumerWidget { ... }
```

`height` is the page height without the day control and tabs. With `s = max(1, scaler.scale(16) / 16)`: logging area 248·s, header 86·s, target cards 62·s, saved sets 52·s (0 with the keyboard open), row 44·s. `full` leaves at least three rows with the cards; `compact` drops the cards and leaves at least two rows; with the keyboard open, `loggingOnly` applies when the logging area fits but two rows do not; otherwise `scrolling`.

- [ ] **Step 1: Write failing layout tests:** height 740 gives `full`; 536 gives `compact`; 553 with keyboard gives `full`; 349 with keyboard gives `loggingOnly`; 300 without keyboard gives `scrolling`.
- [ ] **Step 2: Write failing widget tests:**
  - The area's height is the same while idle, resting, editing, with the timer off and after an error message.
  - The set row has **Swap**, **+ Set** and a menu with **Exercise guide**, **View progress**, **Go to set N**, **Remove extra set** when allowed, **Rest as …** and **Type a set**.
  - Editing set 2 shows **Save set 2**, **Cancel** and **Delete**, and hides **Swap** and **+ Set**. Delete asks first.
  - With every set done it shows `All sets done` and **+ Set**, at the same height.
  - Dumbbell exercises keep the `kg per hand` label.
  - At 320 px nothing overflows with `Barbell Shoulder Press`.
- [ ] **Step 3: Run them.** Expected: FAIL.
- [ ] **Step 4: Implement.** Order: rest row 52, set row 58, fields 78, button 60. Errors replace the exercise name line, so the height holds. In `scrolling`, the area takes its natural height and stacks its fields when `SetEntryForm` asks for it.
- [ ] **Step 5: Run them, then commit** `feat(flutter): add a fixed logging area`.

### Task 7: Exercise list and saved sets

**Files:** Create `apps/flutter/lib/widgets/workout_exercise_list.dart`, `apps/flutter/lib/widgets/saved_sets_row.dart`. Test `apps/flutter/test/workout_exercise_list_test.dart`, `apps/flutter/test/saved_sets_row_test.dart`.

**Interfaces:** Produces `WorkoutExerciseList({items, entriesBySlot, setCounts, drafts, selectedSlotId, onSelect})` and `SavedSetsRow({entries, pending, editingIndex, perHand, savedSet, onEdit})`.

- [ ] **Step 1: Write failing tests:**
  - The list keeps plan order, highlights the selected exercise, and scrolls it into view when it is ninth of ten in a three-row space.
  - `SavedSetsRow` is 44 px high with none, one, three and seven sets. Texts: `No sets saved yet`; `Set 1`, `32 kg × 12 · 2 RIR`, **Edit**; and `32 × 12` per cell.
  - With seven sets the newest cell is visible, cells are at least 44 px wide, and dragging the row inside a `PageView` does not change the page.
  - A cell reads `Set 2, 32 kilograms, 12 reps, 2 RIR, pending. Edit.` to a screen reader. A conflicting set shows a different icon from a pending one.
  - Saving a set draws the check on that cell only, and nothing animates on first build.
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.** Move the completion and draft wording from `_ExerciseChoice` rather than copying it. Reuse `SGCueMotion` and `syncLabel`.
- [ ] **Step 4: Run them, then commit** `feat(flutter): list exercises above the saved sets`.

### Task 8: Phone workout screen

**Files:** Create `apps/flutter/lib/screens/phone_workout.dart`, `apps/flutter/lib/widgets/day_control.dart`. Modify `apps/flutter/lib/screens/log_screen.dart`, `apps/flutter/lib/main.dart`, `apps/flutter/lib/widgets/sync_status.dart`. Test `apps/flutter/test/phone_workout_test.dart`, and update `workout_logger_test.dart`.

**Interfaces:** Consumes everything from Tasks 4–7. Produces `PhoneWorkout`, built by `_DayView` below 900 px; `DayControl({day, numWeeks, onPrevious, onNext, onChoose})`, placed under the `PageView` in `LogScreen`; `SyncStatus({bool onlyWhenNeeded})`; and `loggingAreaHeightProvider` (`NotifierProvider<..., double>`, 0 when nothing is fixed).

- [ ] **Step 1: Write failing tests** at 393 × 852 unless stated:
  - The rectangle of **Log set** is identical before the first set, after it, and before the last set of an exercise. The first list row does not move either.
  - The rest controls, **Swap**, **+ Set**, the three fields, **Log set** and the day control all have a top edge at or below 426.
  - Finishing an exercise selects the first unfinished set in plan order.
  - `›` opens the next day, including a rest day; `‹` is disabled on the first day and `›` on the last. Tapping `Mon · Week 1` opens the picker with **Today**. Swiping still changes the day.
  - With a keyboard inset of 291 the day control and saved sets are hidden and **Log set** is above the inset. At 320 × 640, opening the keyboard keeps the focused field focused and its text intact.
  - At 320 × 640 the target cards are gone and the rest row shows the target. At 852 × 393 and with 200% text there is no overflow and every action can be scrolled to.
  - `SyncStatus` is absent when synced and shown for offline, pending and conflict.
  - The target card shows a hint only when a suggestion exists. Tapping it opens the guidance sheet with **Dismiss**; a dismissed suggestion offers **Show suggestion**.
  - Rest day keeps **Next training day** and shows the day control. A history block shows no logging area.
  - At 900 and 1100 px the current layout is unchanged.
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.** Give `LoggingArea` a `GlobalKey` per day so it keeps its state when the layout changes. Read the keyboard inset from `View.of(context)`, because nested scaffolds consume it. `DayControl` stays outside the `PageView` so it does not slide.
- [ ] **Step 4: Update `workout_logger_test.dart`** where it relied on the old phone structure. Keep each test's behaviour; do not delete a case. The existing test for the missing theme toggle, the celebration tests and the draft tests must still pass.
- [ ] **Step 5: Run the full suite, then commit** `feat(flutter): bring workout actions within thumb reach`.

### Task 9: Messages above the logging area, and browser checks

**Files:** Modify `apps/flutter/lib/main.dart`, `apps/flutter/tool/browser/tests/flutter-workout.spec.ts`, `apps/flutter/tool/browser/tests/desktop-layout.spec.ts`. Test `apps/flutter/test/message_placement_test.dart`.

**Interfaces:** Consumes `loggingAreaHeightProvider`.

- [ ] **Step 1: Write the failing test.** With the workout tab open, a snack bar shown through the root messenger and one shown from inside `LogScreen` both end above the top of the rest row. On the Plan tab the snack bar sits directly above the tabs.
- [ ] **Step 2: Run it.** Expected: FAIL, the snack bar covers **Log set**.
- [ ] **Step 3: Implement** by wrapping the `RootScaffold` scaffold in a `Theme` whose `snackBarTheme.insetPadding` adds the logging area and day control height on the workout tab. This also covers the AI job notices, which use the root messenger.
- [ ] **Step 4: Add browser checks** on the emulated iPhone 16: the **Log set** position holds after a set, the day arrows work, and a set logged offline syncs once. Update selectors in the existing specs without dropping coverage.
- [ ] **Step 5: Run all three browsers.** Refresh `workout-log.png`, `narrow-workout.png`, `kimbie.png`, `kimbie-light.png` and `workflow.gif` following `AGENTS.md`. Correct the README text if it describes the old layout.
- [ ] **Step 6: Commit** `feat(flutter): keep messages clear of set logging`.

### Task 10: Plan actions at the bottom

**Files:** Modify `apps/flutter/lib/screens/meso_screen.dart`. Test `apps/flutter/test/meso_screen_test.dart`.

- [ ] **Step 1: Write failing tests** at 393 × 852: **Plans**, **Check volume** and **Today's session** share one row in both the calendar and timeline views and stay put when the content scrolls. **Plans** opens the plan switcher, **Check volume** opens the volume check. The two header controls are gone and the plan name is plain text. At 320 px with 200% text the row wraps, with **Today's session** on its own line and nothing overflowing. At 1100 px the current header stays.
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement** in `_planPane` and `_planHeader`, with `SGButton.soft` and `SGButton.solid`. "Wide" here means the screen is at least 900 px, passed to both methods.
- [ ] **Step 4: Run the full suite and `meso-controls.spec.ts`, refresh `session-calendar.png` and `workflow.gif`, then commit** `feat(flutter): move plan actions within thumb reach`.

### Task 11: Screen wake and end sound

**Files:** Create `apps/flutter/lib/platform/rest_presence.dart`, `rest_presence_stub.dart`, `rest_presence_web.dart` (same folder). Modify `apps/flutter/lib/services/rest_timer.dart`, `apps/flutter/lib/widgets/rest_row.dart`, `apps/flutter/lib/widgets/rest_settings_section.dart`. Test `apps/flutter/test/rest_presence_test.dart`.

**Interfaces:** Produces `abstract class RestPresence { Future<void> keepAwake(); Future<void> release(); void prepareSound(); void playEnd(); }` and `restPresenceProvider`, overridden by a fake in tests.

- [ ] **Step 1: Write failing tests** with the fake: awake is requested when rest starts on a visible workout; released on end, skip, timer off, leaving the tab and hiding the app; requested again on return while still resting. The sound plays once when rest reaches zero with `rest_sound` on, never when off, skipped, adjusted to zero, or already over when the app reopens. A `RestPresence` that throws leaves the timer running and shows no message. **End sound** appears in Profile and is off by default.
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.** The browser version uses `navigator.wakeLock` and a short Web Audio tone. Call `prepareSound` from the **Log set** tap, because browsers require a gesture. The stub does nothing.
- [ ] **Step 4: Run the full suite and all three browsers, then commit** `feat(flutter): keep the screen awake and signal the end of rest`.

## Before release

- [ ] Run the physical iPhone checks from the spec and record the results in #115, including anything iOS does not support.
- [ ] Rebuild the Figma plugin so the main board frames match the shipped screens.
