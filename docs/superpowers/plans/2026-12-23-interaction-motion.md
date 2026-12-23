# Interaction Motion Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Animate the interactions that still change abruptly, without slower frames.

**Architecture:** Small widgets in `apps/flutter/lib/theme/`, driven by `SGMotion` timings, used by the existing screens. Controllers run only after a change. Paint and transform only.

**Tech Stack:** Flutter 3.50.4, flutter_test, Playwright.

**Spec:** `docs/superpowers/specs/2026-12-23-interaction-motion-design.md`

## Global Constraints

- Every duration is an `SGMotion` constant, at most 300 ms, except `SGMotion.celebration` at 600 ms.
- Reduced motion (`MediaQuery.disableAnimationsOf(context)`) shows the final state at once and schedules no frame.
- No scheduled frames when idle, and no animation on first build or first data load.
- No animated layout, `Opacity` or `FadeTransition` over a whole screen, blur, new package or new asset.
- Resting pixels, tap targets and semantics are unchanged.
- No code comments. Descriptive names, short functions. Reuse `lib/theme` and `lib/widgets`.
- Conventional commits, with no `Co-authored-by` or other attribution.
- Flutter is at `$HOME/.cache/strength-guru-toolchain/flutter/bin`. Run from `apps/flutter`. Run `dart format` on changed files and `flutter analyze` before each commit. Run the full suite as two concurrent shards: `flutter test -j 3 --total-shards 2 --shard-index 0` and `--shard-index 1`.

## Review Focus

- A button that becomes disabled while held returns to full size (Task 1).
- Switching tabs again mid-glide continues from the current position (Task 2).
- Stepping quickly shows the latest value and leaves one readable number (Task 3).
- Opening an already completed workout plays nothing (Task 5).
- A theme change while a calendar day is done does not replay its fill (Task 8).

Branches: Tasks 1–3 `feat/motion-touch`, Tasks 4–6 `feat/motion-workout`, Tasks 7–9 `feat/motion-surfaces`, each branched from the one before.

---

### Task 1: Press feedback on every shared button

**Files:** Modify `lib/theme/sg_motion.dart`, `lib/theme/sg_atoms.dart` (`SGButton`), `lib/widgets/workout_action.dart`. Test `test/motion_test.dart`.

**Interfaces:** Produces `SGPressScale({required bool pressed, required Widget child})`, a `StatelessWidget` in `sg_motion.dart`.

- [ ] Write failing tests: `a shared button shrinks while held and returns` (press an `SGButton.solid`, pump 100 ms, `AnimatedScale.scale` is `.96`; release and settle, it is `1` and no frame is scheduled); `a button disabled while held returns to full size` (rebuild with `onTap: null` during the press, scale is `1`); `reduced motion keeps a held button still` (scale stays `1`). Run them; they fail because no `AnimatedScale` exists.
- [ ] Move the `AnimatedScale` from `WorkoutAction` into `SGPressScale`: `.96` when pressed, `SGMotion.press` down, `SGMotion.release` up, `SGMotion.curve`, always `1` with reduced motion. `WorkoutAction` uses it with no change in behaviour.
- [ ] Make `SGButton` stateful. Track `InkWell.onHighlightChanged` and wrap its `Material` in `SGPressScale(pressed: enabled && _pressed)`, inside the existing `Semantics`. Keep every constructor.
- [ ] Run the tests and full suite. Commit `feat(flutter): add press feedback to every shared button`.

### Task 2: Gliding tab underline

**Files:** Create `lib/theme/sg_tab_underline.dart`. Modify `lib/theme/sg_navigation.dart`, `lib/theme/sg_motion.dart`. Test `test/tab_underline_test.dart`.

**Interfaces:** Produces `SGTabUnderline({required int index, required List<GlobalKey> labels, required Color color, required Widget child})`.

- [ ] Write failing tests at 393 × 852 using `SGTabBar`: the resting underline matches the selected label's left edge and width and is 3 px high at the top of the bar; after a change of `currentIndex` it is between the two labels part-way and exact when settled; changing again part-way starts from the painted position; reduced motion moves at once with no scheduled frame; first build schedules no animation; with right-to-left text it still rests on the selected label. Assert with the `paints..rect(rect: ...)` matcher.
- [ ] Implement with one `AnimationController` (`upperBound: labels.length - 1`) whose value is a fractional tab position, `animateTo(index, duration: SGMotion.quick, curve: SGMotion.curve)`. A `CustomPainter` with `repaint: controller` reads each label's `RenderBox` rect relative to its own `CustomPaint` at paint time and interpolates between the floor and ceiling labels. Wrap in a `RepaintBoundary`.
- [ ] Replace the `Positioned` underline in `_NavigationItem` for the bottom bar. Leave the rail as it is. The key goes on the label's padded box, so the resting width matches today's. `SGTabBar` becomes stateful to own the keys.
- [ ] Run the tests and full suite. Commit `feat(flutter): glide the tab underline between tabs`.

### Task 3: Rolling stepper numbers

**Files:** Create `lib/theme/sg_rolling_number.dart`. Modify `lib/theme/sg_atoms.dart` (`SGStepper`). Test `test/rolling_number_test.dart`.

**Interfaces:** Produces `SGRollingNumber({required num? value, required String text, required TextStyle style})`.

- [ ] Write failing tests: raising the value moves the new number up from below and the old one up and out; lowering reverses both; three quick changes end on the last value with exactly one `Text`; a change to or from `null` swaps at once; reduced motion swaps at once; first build is still; the outgoing number has no semantics.
- [ ] Implement with one controller at `SGMotion.quick`, a `ClipRect`, and a `Stack` whose incoming `Text` sets the size. Both numbers move with `SlideTransition` by one full height. Remove the outgoing number when the animation completes.
- [ ] Use it for the value inside `SGStepper`'s `FittedBox`.
- [ ] Run the tests and full suite. Commit `feat(flutter): roll stepper numbers in the direction they change`.

### Task 4: Self-drawing check on a saved set

**Files:** Modify `lib/theme/sg_motion.dart`, `lib/widgets/set_row_done.dart`, `lib/screens/log_screen.dart` (`_SavedSet` and its two uses). Test `test/motion_test.dart`, `test/workout_logger_test.dart`.

**Interfaces:** Produces `SGDrawnCheck({SGCue? cue, required double size, required Color color})`; `SetRowDone.checkCue` (`SGCue?`).

- [ ] Write failing tests: with a new cue the clip width grows from `0` to the full icon and settles; the same cue never plays twice, even after the row is rebuilt from scratch; with no cue, or with reduced motion, the whole icon shows and no frame is scheduled. In the logger test, saving a set plays it on that row only.
- [ ] Implement as `ClipRect` with a `CustomClipper<Rect>` using `reclip: animation`, revealing `Icon(SGIcons.check)` from left to right over `SGMotion.disclosure`. The icon is not mirrored in right-to-left layouts.
- [ ] Give `_SavedSet` a second cue named `check`, because `SGCueMotion` consumes the first. Pass it to `SetRowDone`.
- [ ] Run the tests and full suite. Commit `feat(flutter): draw the check mark on a saved set`.

### Task 5: Workout completion

**Files:** Create `lib/theme/sg_celebration.dart`. Modify `lib/theme/sg_motion.dart` (`celebration = Duration(milliseconds: 600)`), `lib/screens/log_screen.dart` (`_DayView`). Test `test/celebration_test.dart`, `test/workout_logger_test.dart`.

**Interfaces:** Produces `SGCelebration({required bool complete, required Widget Function(BuildContext, Animation<double>) builder})`, `SGRipple({required Animation<double> animation, required int index, required int count, required Widget child})` and `SGSettle({required Animation<double> animation, required Widget child})`.

- [ ] Write failing tests: the animation is at `1` on first build whether or not `complete` is true; it runs from `0` when `complete` changes from false to true; true to false jumps to `1`; reduced motion stays at `1`; a ripple with `count: 1` works; ripples peak in index order and end at scale `1`. In the logger test, saving the final set plays it, and opening a completed day does not.
- [ ] `SGRipple` uses `MatrixTransition` to scale vertically about the centre by `1 + 1.5 * sin(pi * local)`, where `local = ((t - .6 * index / max(1, count - 1)) / .4).clamp(0, 1)`. `SGSettle` rises 8 px and fades in over the first 40% with `SGMotion.curve`.
- [ ] In `_DayView`, wrap the widget returned for a training day in `SGCelebration(complete: complete)`, above the keyed `ListView`, so a desktop selection change does not lose it. Wrap each progress segment in `SGRipple` and the "Workout complete" title in `SGSettle`. The ordinary title is not wrapped.
- [ ] Run the tests and full suite. Commit `feat(flutter): mark the last set of a workout`.

### Task 6: Week selection fade

**Files:** Modify `lib/screens/weekly_review_screen.dart` (the week selector near line 640). Test `test/motion_test.dart` or the existing weekly review test.

- [ ] Write failing tests: after choosing another week, the old and new cells' colours are part-way between `p.text` and transparent at 60 ms and exact when settled; reduced motion changes at once; first build and a theme change do not start a selection fade.
- [ ] Animate only the two cells whose selection changed, over `SGMotion.quick` with `SGMotion.curve`, for both the cell colour and its text colour. Drive one selection value per cell and derive colours from the current palette, so a theme change does not animate twice.
- [ ] Run the tests and full suite. Commit `feat(flutter): fade between selected weeks`.

### Task 7: Tab content fade

**Files:** Create `lib/theme/sg_reveal.dart`. Modify `lib/main.dart`. Modify `tool/browser/tests/mobile-performance.spec.ts`. Test `test/reveal_test.dart`.

**Interfaces:** Produces `SGReveal({required Object trigger, required Color background, required Widget child})`.

- [ ] Write failing tests: a changed trigger paints a background-coloured rect whose alpha falls from `1` to nothing; taps reach the child at once; first build and reduced motion paint nothing and schedule nothing; an unchanged trigger does not replay.
- [ ] Implement as a foreground `CustomPainter` with `repaint: controller`, over `SGMotion.quick`, that paints nothing at rest. Wrap the `IndexedStack` with `trigger: index`, and put the child in a `RepaintBoundary` so the content is not repainted by the fade.
- [ ] Add a `switch tab` moment to the timing test: eight alternating taps between Plan and Workout, before the week changes.
- [ ] Run the tests and full suite. Commit `feat(flutter): fade in tab content`.

### Task 8: Calendar day fill

**Files:** Modify `lib/theme/sg_motion.dart`, `lib/screens/meso_screen.dart`. Test `test/motion_test.dart`, `test/meso_screen_test.dart`.

**Interfaces:** Produces `SGDoneFill({required bool? done, required Color pending, required Color complete, BoxBorder? border, required Widget child})`.

- [ ] Write failing tests: `false` to `true` paints a circle of `complete` growing from the centre over `pending`, then rests as a plain box; `null` to `true`, reduced motion and a colour change while done do not animate; `true` to `false` is immediate.
- [ ] Create its controller only on the first change, as `SGDoneMark` does, and use the same duration and curve. Paint inside a rounded rectangle of `SGRadius.btn`. At rest it is the existing `BoxDecoration`.
- [ ] Use it for the calendar day cell. Compute the pending and complete colours with the existing `alphaBlend` at `.36` and `1`. Rest days use the surface colour for both.
- [ ] Run the tests and full suite. Commit `feat(flutter): fill a calendar day when it is logged`.

### Task 9: One curve for sheets and dialogs

**Files:** Modify `lib/theme/sg_motion.dart`, `lib/theme/sg_atoms.dart`, `lib/screens/meso_import_screen.dart`, `lib/widgets/sync_status.dart`, `lib/widgets/set_row_active.dart`. Test `test/motion_test.dart`.

**Interfaces:** Produces `static AnimationStyle overlay(BuildContext context)` on `SGMotion`.

- [ ] Write failing tests: a sheet from `showSGSheet` and a dialog from `showSGConfirmation` finish opening within `SGMotion.panel` and closing within `SGMotion.scroll`; with reduced motion both are complete after one pump.
- [ ] `overlay` returns duration `SGMotion.panel`, reverse duration `SGMotion.scroll`, curve `SGMotion.curve` and reverse curve `SGMotion.curve.flipped`, or `AnimationStyle.noAnimation`. Pass it to `showModalBottomSheet`, both `showDialog` calls, `showSGConfirmation` and both `DialogRoute`s.
- [ ] Run the tests and full suite. Commit `feat(flutter): open sheets and dialogs with one curve`.

### After each branch (controller)

Build the web app, run the timing test against `main` and the branch alternately, and compare the medians and 95th percentiles. Remove any effect that is measurably slower. Before the last pull request, record `docs/screenshots/workflow.gif` again as `AGENTS.md` describes.
