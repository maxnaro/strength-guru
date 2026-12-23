# Interaction motion

Approved on 2026-12-23.

## Intent

Make the app feel responsive and crafted during a workout by animating the interactions that still change abruptly. The first set of animations shipped in #98. This adds to it without making any interaction slower.

## What changes

**Touch**

- Every `SGButton` gets the press and release scale that `WorkoutAction` already has.
- The bottom tab bar's underline glides between tabs.
- Stepper numbers roll up when the value rises and down when it falls.

**Workout**

- The check mark on a newly saved set draws itself.
- When the last set is saved, the progress segments ripple once and "Workout complete" settles in.
- Week selection fades between choices.

**Surfaces**

- Tab content fades in when the tab changes.
- Sheets and dialogs share one opening and closing curve.
- A calendar day's colour fills in as its check mark appears.

## Constraints

- At most 300 ms, except the completion ripple at 600 ms. Input never waits for an animation.
- Nothing schedules frames while idle. Nothing plays on first load.
- With reduced motion, every change is immediate.
- Animate transforms and small repaints. No blur, no full-screen opacity layers, no new packages or assets.
- Resting appearance is unchanged, so README screenshots stay valid. The workflow GIF is recorded again.
- Each pull request is compared with `main` using the throttled frame timing test. An effect that is measurably slower is removed.

## Approaches

- **Extend `SGMotion` (chosen).** Reuses the existing timings and cues and adds no download.
- **An animation package.** Adds download weight and a second style.
- **Shared-element transitions between calendar and workout.** The most striking, but the most expensive frames.

## Not included

Sliding between exercises or weeks. #98 measured about 7 ms per effect and removed them.

## Implementation calls

- Day chips already fade, and choosing a day in the picker closes it, so the selection fade applies to the week selector on Progress.
- The tab fade paints the background colour over the new tab at falling strength. It looks like a fade without an opacity layer.
- The check mark is revealed from its short stroke to its long one by clipping the existing icon, so the finished mark is identical.
