import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:strength_guru_core/util/rep_calc.dart';

import '../db/database.dart';
import '../db/queries.dart';
import '../theme/groups.dart';
import 'fatigue_guidance.dart';

enum ReviewSignal { fatigue, plateau, progression }

typedef ReviewSet = ({
  int week,
  int day,
  double? weight,
  int reps,
  int? rir,
  int index,
});

class ReviewRecommendation {
  const ReviewRecommendation({
    required this.slotId,
    required this.name,
    required this.group,
    required this.signal,
    required this.reason,
    required this.target,
    required this.reps,
    required this.rir,
  });

  final String slotId;
  final String name;
  final MuscleGroup group;
  final ReviewSignal signal;
  final String reason;
  final WeekTarget? target;
  final List<int> reps;
  final List<int> rir;

  bool get canEdit => target != null && reps.length == rir.length;
}

typedef ReportSet = ({
  SetEntry entry,
  Exercise exercise,
  int? targetReps,
  int? targetRir,
});

enum TrendMetric {
  estimate('Est. 1RM'),
  load('Load'),
  reps('Reps');

  const TrendMetric(this.label);
  final String label;

  double? value(SetEntry set, {bool useRir = true}) {
    final weight = set.weight;
    final reps = set.reps;
    if (this == TrendMetric.reps) return reps?.toDouble();
    if (weight == null || weight <= 0) return null;
    if (this == load) return weight;
    if (reps == null || reps <= 0) return null;
    return estimate1Rm(
      weight,
      reps,
      useRir ? set.rir ?? 0 : 0,
      RepFormula.epley,
    );
  }

  SetEntry? best(WeeklyReview week, String exerciseId) {
    SetEntry? best;
    for (final set in week.loggedSets) {
      if (set.exercise.id != exerciseId) continue;
      final score = value(set.entry);
      if (score != null && (best == null || score > value(best)!)) {
        best = set.entry;
      }
    }
    return best;
  }
}

typedef VolumeSet = ({
  int day,
  String exercise,
  int index,
  int? reps,
  int? rir,
  double? weight,
});

class WeeklyReview {
  const WeeklyReview({
    required this.sets,
    required this.plannedSets,
    required this.sessions,
    required this.scheduledDays,
    required this.completedDays,
    required this.openDays,
    required this.loggedSets,
    required this.plannedByGroup,
    required this.completedByGroup,
    required this.recommendations,
    required this.feedback,
    required this.guidance,
    required this.slotNames,
    required this.weekState,
    required this.deletedWeeks,
  });

  final int sets;
  final int plannedSets;
  final int sessions;
  final int scheduledDays;
  final int completedDays;
  final Set<int> openDays;
  final List<ReportSet> loggedSets;
  final Map<MuscleGroup, List<VolumeSet>> plannedByGroup;
  final Map<MuscleGroup, List<VolumeSet>> completedByGroup;

  Map<MuscleGroup, ({int planned, int completed})> get byGroup => {
    for (final group in MuscleGroup.values)
      if (plannedByGroup.containsKey(group) ||
          completedByGroup.containsKey(group))
        group: (
          planned: plannedByGroup[group]?.length ?? 0,
          completed: completedByGroup[group]?.length ?? 0,
        ),
  };

  final List<ReviewRecommendation> recommendations;
  final Map<String, String> feedback;
  final FatigueGuidance guidance;
  final Map<String, String> slotNames;

  /// Identifies the week shown, for a review whose week can be rated.
  final String? weekState;

  /// How many weeks had been deleted from the block when this was loaded.
  final String? deletedWeeks;
}

bool _isWeighted(List<ReviewSet> sets) =>
    sets.every((set) => (set.weight ?? 0) > 0);

List<double?> _bestPerformances(
  List<ReviewSet> sets,
  List<int> weeks,
  bool weighted,
  Set<int> deloads,
) {
  final useRir = sets
      .where((set) => weeks.contains(set.week))
      .every((set) => set.rir != null);
  return [
    for (final week in weeks)
      _bestPerformance(sets, week, weighted, deloads, useRir: useRir),
  ];
}

double? _bestPerformance(
  List<ReviewSet> sets,
  int week,
  bool weighted,
  Set<int> deloads, {
  required bool useRir,
}) {
  if (deloads.contains(week)) return null;
  final entries = sets.where((set) => set.week == week).toList();
  if (entries.length < 2 ||
      entries.any((set) => ((set.weight ?? 0) > 0) != weighted) ||
      entries.any((set) => weighted && set.reps > 12)) {
    return null;
  }
  return entries
      .map(
        (set) => weighted
            ? estimate1Rm(
                set.weight!,
                set.reps,
                useRir ? set.rir! : 0,
                RepFormula.epley,
              )
            : set.reps.toDouble(),
      )
      .reduce(math.max);
}

bool declinedTwice(List<ReviewSet> sets, int week, Set<int> deloads) {
  final weighted = _isWeighted(sets.where((set) => set.week == week).toList());
  final [earlier, previous, now] = _bestPerformances(
    sets,
    [week - 2, week - 1, week],
    weighted,
    deloads,
  );
  return earlier != null &&
      previous != null &&
      now != null &&
      previous < earlier &&
      now < previous &&
      _fellOver3Percent(earlier, now);
}

bool _fellOver3Percent(double before, double now) =>
    now < before * (0.97 - 1e-9);

bool isPlateau(List<double> bests) =>
    bests.reduce(math.max) <= bests.reduce(math.min) * 1.02;

ReviewRecommendation? reviewExercise({
  required String slotId,
  required String name,
  required MuscleGroup group,
  required int week,
  required Set<int> scheduledDays,
  required List<ReviewSet> sets,
  required Set<int> deloads,
  required WeekTarget? current,
  required WeekTarget? next,
}) {
  if (deloads.contains(week)) return null;
  final latest = sets.where((set) => set.week == week).toList();
  if (latest.length < 2) return null;
  final weighted = _isWeighted(latest);
  List<double?> bests(List<int> weeks) =>
      _bestPerformances(sets, weeks, weighted, deloads);

  int? at(List<int> values, int index) =>
      values.isEmpty ? null : values[math.min(index, values.length - 1)];
  final [previous, now] = bests([week - 1, week]);
  final threeWeeks = bests([week - 2, week - 1, week]).nonNulls.toList();
  final targetReps = current?.reps ?? const <int>[];
  final prescribed = latest
      .where((set) => set.index < targetReps.length)
      .toList();
  final hardMisses = prescribed
      .where((set) => set.reps < targetReps[set.index] && (set.rir ?? 99) <= 1)
      .length;
  final fatigue =
      hardMisses >= 2 &&
      previous != null &&
      now != null &&
      _fellOver3Percent(previous, now);
  final plateau = threeWeeks.length == 3 && isPlateau(threeWeeks);
  final progression =
      current != null &&
      targetReps.isNotEmpty &&
      current.rir.isNotEmpty &&
      scheduledDays.every(
        (day) => targetReps.asMap().keys.every(
          (index) =>
              prescribed.any((set) => set.day == day && set.index == index),
        ),
      ) &&
      prescribed.every(
        (set) =>
            set.reps >= targetReps[set.index] &&
            set.rir != null &&
            set.rir! > at(current.rir, set.index)!,
      );
  final ReviewSignal signal;
  final String reason;
  if (fatigue) {
    signal = ReviewSignal.fatigue;
    reason =
        'Best set performance fell by more than 3% from last week, and '
        '$hardMisses sets missed the rep target with 0–1 reps in reserve.';
  } else if (plateau) {
    signal = ReviewSignal.plateau;
    reason =
        'Best set performance stayed within 2% across three consecutive training weeks.';
  } else if (progression) {
    signal = ReviewSignal.progression;
    reason =
        'Logged sets met rep targets with more reps in reserve than planned.';
  } else {
    return null;
  }
  final target =
      deloads.contains(week + 1) ||
          next == null ||
          next.reps.isEmpty ||
          next.rir.isEmpty
      ? null
      : next;
  return ReviewRecommendation(
    slotId: slotId,
    name: name,
    group: group,
    signal: signal,
    reason: reason,
    target: target,
    reps: [
      for (final (index, reps) in (target?.reps ?? <int>[]).indexed)
        switch (signal) {
          ReviewSignal.progression => math.max(reps, math.min(99, reps + 1)),
          ReviewSignal.plateau => math.min(
            reps,
            at(current?.reps ?? [], index) ?? reps,
          ),
          ReviewSignal.fatigue => reps,
        },
    ],
    rir: [
      for (final rir in target?.rir ?? <int>[])
        signal == ReviewSignal.fatigue && rir < 4 ? rir + 1 : rir,
    ],
  );
}

DateTime scheduledDate(DateTime start, int week, int day) => DateTime(
  start.year,
  start.month,
  start.day + week * 7 + (day - (start.weekday - 1)) % 7,
);

({int scheduled, int completed, int due}) blockAdherence(
  Mesocycle meso,
  List<WeeklyReview> weeks,
  DateTime now,
) {
  final today = DateTime(now.year, now.month, now.day);
  var scheduled = 0, completed = 0, missed = 0;
  for (final (week, review) in weeks.indexed) {
    scheduled += review.scheduledDays;
    completed += review.completedDays;
    missed += review.openDays
        .where(
          (day) => scheduledDate(meso.startDate, week, day).isBefore(today),
        )
        .length;
  }
  return (scheduled: scheduled, completed: completed, due: completed + missed);
}

String reviewFeedbackKey(String mesoId, int week, String slotId) =>
    'weekly-review:$mesoId:$week:$slotId';

Future<WeeklyReview> loadWeeklyReview(
  AppDatabase db,
  Mesocycle meso,
  int week, {
  String? weekState,
  String? deletedWeeks,
}) async {
  final deloads = meso.deloadWeeks
      .split(',')
      .map(int.tryParse)
      .nonNulls
      .toSet();
  final rows =
      await (db.select(db.setEntries).join([
            innerJoin(
              db.sessionLogs,
              db.sessionLogs.id.equalsExp(db.setEntries.sessionId),
            ),
          ])..where(
            db.sessionLogs.mesocycleId.equals(meso.id) &
                db.sessionLogs.weekIdx.isBetweenValues(
                  math.max(0, week - 2),
                  week + 1,
                ) &
                db.setEntries.done.equals(true),
          ))
          .get();
  final overrides = await (db.select(
    db.dayOverrides,
  )..where((table) => table.mesocycleId.equals(meso.id))).get();
  final slots = await (db.select(
    db.exerciseSlots,
  )..where((table) => table.mesocycleId.equals(meso.id))).get();
  final slotById = {for (final slot in slots) slot.id: slot};
  final schedule = {
    for (final override in overrides)
      (override.weekIdx, override.dayIdx): override.exerciseIdsCsv.split(','),
  };
  Iterable<String> slotIds(int week, int day) =>
      schedule[(week, day)] ?? schedule[(-1, day)] ?? const [];
  final exercises = {
    for (final exercise in await db.exercisesByIds(
      {
        ...slots.map((slot) => slot.exerciseId),
        ...rows.map((row) => row.readTable(db.setEntries).exerciseId),
      }.toList(),
    ))
      exercise.id: exercise,
  };
  MuscleGroup group(String exerciseId) =>
      MuscleGroupX.fromString(exercises[exerciseId]?.group ?? '');
  final currentTargets = await db.getWeekTargets(meso.id, week);
  final plannedByGroup = <MuscleGroup, List<VolumeSet>>{};
  final completedByGroup = <MuscleGroup, List<VolumeSet>>{};
  final scheduledDays = <int>{};
  final completedDays = <int>{};
  final loggedSets = <ReportSet>[];
  var plannedSets = 0;
  for (var day = 0; day < 7; day++) {
    for (final slotId in slotIds(week, day)) {
      final slot = slotById[slotId];
      if (slot == null) continue;
      final target = currentTargets[slotId];
      final sets = target?.reps.length ?? 3;
      if (sets == 0) continue;
      scheduledDays.add(day);
      plannedSets += sets;
      final planned = plannedByGroup[group(slot.exerciseId)] ??= [];
      for (var index = 0; index < sets; index++) {
        planned.add((
          day: day,
          exercise: exercises[slot.exerciseId]?.name ?? 'Exercise',
          index: index,
          reps: target?.reps[index],
          rir: target?.rir.elementAtOrNull(index),
          weight: null,
        ));
      }
    }
  }
  final nextTargets = await db.getWeekTargets(meso.id, week + 1);
  Set<int> scheduledDaysOf(String slotId, int week) => {
    for (var day = 0; day < 7; day++)
      if (slotIds(week, day).contains(slotId)) day,
  };
  final scheduledNext = {
    for (var day = 0; day < 7; day++) ...slotIds(week + 1, day),
  };
  final reviewSets = <String, List<ReviewSet>>{};
  final startedNext = <String>{};
  final sessions = <String>{};
  var count = 0;
  for (final row in rows) {
    final entry = row.readTable(db.setEntries);
    final session = row.readTable(db.sessionLogs);
    if (session.weekIdx == week) {
      count++;
      sessions.add(session.id);
      final completed = completedByGroup[group(entry.exerciseId)] ??= [];
      completed.add((
        day: session.dayIdx,
        exercise: exercises[entry.exerciseId]!.name,
        index: entry.setIndex,
        reps: entry.reps,
        rir: entry.rir,
        weight: entry.weight,
      ));
    }
    var slotId = entry.slotId;
    if (slotId == null) {
      final matching = slotIds(
        session.weekIdx,
        session.dayIdx,
      ).where((id) => slotById[id]?.exerciseId == entry.exerciseId).toSet();
      if (matching.length == 1) slotId = matching.single;
      if (session.weekIdx == week + 1) startedNext.addAll(matching);
    }
    final matches =
        slotId != null && slotById[slotId]?.exerciseId == entry.exerciseId;
    if (session.weekIdx == week) {
      if (scheduledDays.contains(session.dayIdx)) {
        completedDays.add(session.dayIdx);
      }
      final target = matches && entry.setIndex >= 0
          ? currentTargets[slotId]
          : null;
      loggedSets.add((
        entry: entry,
        exercise: exercises[entry.exerciseId]!,
        targetReps: target?.reps.elementAtOrNull(entry.setIndex),
        targetRir: target?.rir.elementAtOrNull(entry.setIndex),
      ));
    }
    if (!matches) {
      continue;
    }
    if (session.weekIdx == week + 1) {
      startedNext.add(slotId);
      continue;
    }
    if (entry.reps == null || entry.reps! <= 0 || entry.setIndex < 0) continue;
    if (!slotIds(session.weekIdx, session.dayIdx).contains(slotId)) continue;
    (reviewSets[slotId] ??= []).add((
      week: session.weekIdx,
      day: session.dayIdx,
      weight: entry.weight,
      reps: entry.reps!,
      rir: entry.rir,
      index: entry.setIndex,
    ));
  }
  final recommendations = <ReviewRecommendation>[];
  final feedback = <String, String>{};
  for (final slot in slots) {
    final name = exercises[slot.exerciseId]?.name ?? 'Exercise';
    final saved = await db.getSetting(
      reviewFeedbackKey(meso.id, week, slot.id),
    );
    if (saved != null) {
      feedback[slot.id] = '$name · $saved';
      continue;
    }
    final recommendation = reviewExercise(
      slotId: slot.id,
      name: name,
      group: group(slot.exerciseId),
      week: week,
      scheduledDays: scheduledDaysOf(slot.id, week),
      sets: reviewSets[slot.id] ?? [],
      deloads: deloads,
      current: currentTargets[slot.id],
      next:
          week + 1 < meso.numWeeks &&
              scheduledNext.contains(slot.id) &&
              !startedNext.contains(slot.id)
          ? nextTargets[slot.id]
          : null,
    );
    if (recommendation != null) recommendations.add(recommendation);
  }
  recommendations.sort((a, b) => a.name.compareTo(b.name));
  final declining = {
    for (final slot in slots)
      if (declinedTwice(reviewSets[slot.id] ?? [], week, deloads))
        exercises[slot.exerciseId]?.name ?? 'Exercise',
  }.toList()..sort();
  final guidance = await fatigueGuidance(
    db,
    meso: meso,
    week: week,
    deloads: deloads,
    declining: declining,
    nextTargets: nextTargets,
    nextSlotIds: scheduledNext.where(slotById.containsKey).toSet(),
    nextStarted: rows.any(
      (row) => row.readTable(db.sessionLogs).weekIdx == week + 1,
    ),
  );
  return WeeklyReview(
    weekState: weekState,
    deletedWeeks: deletedWeeks,
    sets: count,
    plannedSets: plannedSets,
    sessions: sessions.length,
    scheduledDays: scheduledDays.length,
    completedDays: completedDays.length,
    openDays: scheduledDays.difference(completedDays),
    loggedSets: loggedSets,
    plannedByGroup: plannedByGroup,
    completedByGroup: completedByGroup,
    recommendations: recommendations,
    feedback: feedback,
    guidance: guidance,
    slotNames: {
      for (final slot in slots)
        slot.id: exercises[slot.exerciseId]?.name ?? 'Exercise',
    },
  );
}
