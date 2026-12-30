# Training metrics

How Strength Guru calculates the figures in Weekly review and Plan report. The **Counting rules** button on either screen shows the same rules in the app.

## Weeks, days and schedules

A block week starts on the weekday of the block's start date. Day 1 in a set list is Monday. A week-specific day schedule replaces that day's default, including on deloads.

## Working sets

Open Plan or Progress and select a muscle row to inspect its completed and planned sets.

- Each completed set counts once for the exercise's assigned muscle group. Compound lifts receive no extra credit for secondary muscles.
- Custom exercises use the same rule. Unknown groups appear under Other.
- Extra sets and sets logged on unscheduled days count.
- Drafts do not count. Editing a completed set changes its details, and clearing completion removes it from the totals.
- The logger has no warmup flag, so leave warmups unlogged to exclude them.

## Planned sets

Each scheduled exercise counts once per scheduled day. It contributes one set per rep target for that week, or three sets when the week has no target.

**Remaining** is planned sets minus completed sets, never below zero. Extra sets also reduce it.

**Logged sessions** counts the days of the selected week that have at least one completed set, scheduled or not.

## Sessions and adherence

A scheduled day is completed when it has at least one completed set. Rest days are excluded, and a set logged on an unscheduled day does not complete another day.

**Sessions** shows completed scheduled days out of all scheduled days in the block.

**Adherence** is completed sessions divided by sessions due, rounded to a whole percentage. A session is due once its date has passed or it has a completed set, so upcoming sessions and today's unstarted session are not counted as missed.

## Actual and target reps and RIR

A completed set takes the target of its exercise for that week at the same set number. Extra sets beyond the prescription have no target.

Each average uses only the sets that have both the logged value and a target, so the actual and target figures cover the same sets. A missing value is left out, not counted as zero. Reps and RIR are averaged separately, per set, to one decimal place. The report states how many completed sets lack reps or RIR.

## Estimated 1RM, load and reps

- **Estimated 1RM** is load × (1 + (reps + RIR) ÷ 30), the Epley estimate with reps in reserve counted as reps. It needs a positive load and positive reps. A missing RIR counts as 0.
- **Load** is the heaviest positive load.
- **Reps** is the highest rep count, including sets without a load.

Exercise trends show the best completed set of each week. Loads are used as logged, in kilograms, so a per-hand exercise is compared per hand.

## Records across blocks

Expand **Records across blocks** to compare the same exercise ID across every block, including archived ones. Each block shows its best value for the selected measure. The highest is marked Best, and equal values share the record. Sets without a positive value for that measure are ignored.

## Deload weeks

Deload weeks are marked D. Their planned and completed sets, sessions, averages and records count like any other week. Toggling a deload changes no totals. Training signals skip deload weeks.

## Training signals

Weekly review looks at completed, scheduled exercises with at least two sets with reps in the selected week. Extra sets beyond the prescription count toward performance only. Performance is the best estimated 1RM for loaded sets of up to 12 reps, or the most reps without load.

RIR counts toward these estimates only when every set in the compared weeks has it. Otherwise the comparison uses load and reps alone, so a gap in logging does not look like a change in strength. The same load and reps with less in reserve is a fall in performance. The plateau check during a workout follows the same rule across its three sessions.

- **Possible fatigue**: performance fell more than 3% from the previous week, and at least two sets missed the rep target with 0 or 1 RIR.
- **Possible plateau**: performance stayed within 2% across three consecutive weeks.
- **Ready to progress**: every prescribed set, on every scheduled day, met its rep target with more RIR than planned.

## Deload proposal

This is guidance about training load, not medical advice. It works without AI.

The review of a week proposes a deload for the following week when at least two exercises, or one exercise in a week you rated harder than planned, show all of the following. Performance and eligibility are measured as under Training signals.

- It fell from two weeks ago to last week, and again from last week to this week.
- The total fall is more than 3%.
- All three weeks are consecutive training weeks. A deload or a missing week among them means no result.

The effort rating (easier, as planned or harder) is optional. Choose it again to clear it.

Accepting marks the following week as a deload. Each scheduled exercise with set targets keeps about 60% of its sets, at least one, with the same reps. RIR rises by 2, up to 4, and a value already above 4 stays. Exercises without set targets are not changed. Later planned deloads stay where they are: moving one would rewrite two weeks, while adding one changes only the week you previewed.

Nothing is proposed when the following week does not exist, has already started or is already a deload. Nothing changes until you accept.

**Undo deload** restores the earlier targets and deload weeks. It is refused once the week has a completed set, or when its targets, exercises or the block's deload weeks have changed, including by deleting a week.
