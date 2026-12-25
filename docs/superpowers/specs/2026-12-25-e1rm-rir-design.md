# Estimated 1RM with RIR

**Intent:** A set stopped short of failure understates strength when its estimate ignores reps in reserve. Load suggestions already count RIR. Progress figures and training signals should too.

**Goals**

- Estimated 1RM is load × (1 + (reps + RIR) ÷ 30) in the exercise list, weekly trend, records and training signals, using the existing `estimate1Rm`.
- A missing RIR counts as 0, which keeps the previous figure for that set.
- Signals ignore RIR for a whole comparison when any compared set lacks it, so a gap in logging does not look like a strength change. This covers Weekly review, the deload proposal and the plateau check during workouts.
- Best working sets show the RIR behind each estimate.
- The caption, counting rules and `docs/training-metrics.md` state the new formula.

**Non-goals:** No database change, formula picker or change to load suggestions. The 12-rep signal limit stays on actual reps. Sets without load still compare by reps.

**Consequence:** Past figures recalculate. The same load and reps at falling RIR now reads as a decline and can count toward a deload proposal.

## Approaches

1. **Displayed figures and signals (chosen).** Signals agree with the chart and catch rising effort at the same load. They depend on honest RIR logging.
2. **Displayed figures only.** Signals keep their current behavior but can contradict the chart.

**Left to the builder:** helper names and test layout.
