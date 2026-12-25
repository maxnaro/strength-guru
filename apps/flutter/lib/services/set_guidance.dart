import 'package:collection/collection.dart';

import '../db/database.dart';
import '../db/queries.dart';
import 'body_weight_load.dart';
import 'target_math.dart';
import 'weekly_review.dart';

export '../db/queries.dart' show LoggedSet;

class SetEvidence {
  const SetEvidence({
    required this.latest,
    required this.basis,
    required this.plateau,
  });

  factory SetEvidence.from(List<LoggedSet> history, {required int setIndex}) {
    final matching = history.where((set) => set.entry.setIndex == setIndex);
    return SetEvidence(
      latest: matching.firstOrNull?.entry,
      basis: matching.firstWhereOrNull((set) => !set.deload)?.entry,
      plateau: _plateaued(history),
    );
  }

  final SetEntry? latest;
  final SetEntry? basis;
  final bool plateau;

  bool get afterDeload => latest != basis;
}

bool _plateaued(List<LoggedSet> history) {
  final sessions = groupBy(
    history.where((set) => !set.deload).map((set) => set.entry),
    (entry) => entry.sessionId,
  ).values.take(3).toList();
  if (sessions.length < 3) return false;
  final weighted = sessions.first.any((set) => (set.weight ?? 0) > 0);
  final metric = weighted ? TrendMetric.estimate : TrendMetric.reps;
  final useRir = sessions.every((sets) => sets.every((set) => set.rir != null));
  final bests = <double>[];
  for (final sets in sessions) {
    if (sets.any((set) => ((set.weight ?? 0) > 0) != weighted) ||
        weighted && sets.any((set) => (set.reps ?? 0) > 12)) {
      return false;
    }
    final best = sets
        .map((set) => metric.value(set, useRir: useRir))
        .nonNulls
        .maxOrNull;
    if (best == null || best <= 0) return false;
    bests.add(best);
  }
  return isPlateau(bests);
}

bool _recent(DateTime? date, DateTime now) {
  return date != null &&
      !date.isAfter(now) &&
      now.difference(date) < const Duration(days: 14);
}

double? suggestedSetLoad({
  required SetEntry? previous,
  required int targetReps,
  required int targetRir,
  required bool deload,
  required DateTime now,
  DateTime? lastTrained,
  BodyWeightEstimate? bodyWeight,
}) {
  if (previous == null ||
      !previous.done ||
      deload ||
      !_recent(lastTrained ?? previous.loggedAt, now)) {
    return previous?.weight;
  }
  if (bodyWeight != null) return bodyWeight.load;
  return TargetMath.suggestedLoad(
    weight: previous.weight,
    previousReps: previous.reps,
    previousRir: previous.rir,
    targetReps: targetReps,
    targetRir: targetRir,
  );
}

String? setGuidance({
  required SetEntry? previous,
  required int targetReps,
  required int targetRir,
  required bool deload,
  required DateTime now,
  DateTime? lastTrained,
  bool afterDeload = false,
  bool plateau = false,
  BodyWeightEstimate? bodyWeight,
}) {
  final skippedDeload = afterDeload && !deload;
  final notes = [
    if (skippedDeload && previous == null)
      'Your matching sets are all from deload weeks, so no load change is suggested.'
    else if (skippedDeload)
      'Your last session was a deload, so this uses your last set before the deload.',
    _advice(
      previous: previous,
      targetReps: targetReps,
      targetRir: targetRir,
      deload: deload,
      now: now,
      lastTrained: lastTrained,
      bodyWeight: bodyWeight,
    ),
    if (plateau)
      'Your best set has stayed within 2% across your last three training sessions.',
  ].nonNulls;
  return notes.isEmpty ? null : notes.join(' ');
}

String? _advice({
  required SetEntry? previous,
  required int targetReps,
  required int targetRir,
  required bool deload,
  required DateTime now,
  required DateTime? lastTrained,
  required BodyWeightEstimate? bodyWeight,
}) {
  if (previous == null || !previous.done) return null;
  final reps = previous.reps;
  final rir = previous.rir;
  if (reps == null || rir == null || reps <= 0 || rir < 0) return null;

  final evidence =
      'Last time you did $reps reps at $rir RIR. '
      'The plan calls for $targetReps reps at $targetRir RIR.';
  if (deload) {
    return '$evidence This is a deload week. Use an easier load and leave the prescribed reps in reserve.';
  }
  if (!_recent(lastTrained ?? previous.loggedAt, now)) {
    return '$evidence Check how the warm-up feels before choosing a load.';
  }
  final load = suggestedSetLoad(
    previous: previous,
    targetReps: targetReps,
    targetRir: targetRir,
    deload: deload,
    now: now,
    lastTrained: lastTrained,
    bodyWeight: bodyWeight,
  );
  if (bodyWeight != null) {
    return '$evidence ${_bodyWeightAdvice(bodyWeight, previous.weight ?? 0) ?? _effortAdvice(reps, rir, targetReps, targetRir)} '
        '${bodyWeight.explanation}';
  }
  if (load != null && previous.weight != null && load > previous.weight!) {
    return '$evidence Try the heavier load if your warm-up feels good.';
  }
  return '$evidence ${_effortAdvice(reps, rir, targetReps, targetRir)}';
}

String? _bodyWeightAdvice(BodyWeightEstimate estimate, double added) {
  if (estimate.load > added) {
    return 'Try the heavier added load if your warm-up feels good.';
  }
  if (estimate.load < added) return 'Try the lighter added load in the target.';
  return null;
}

String _effortAdvice(int reps, int rir, int targetReps, int targetRir) {
  final repChange = targetReps - reps;
  final spareReps = rir - targetRir;
  if (repChange > spareReps) {
    return 'Try a lighter load to reach the planned reps with enough in reserve.';
  }
  if (repChange == 1) {
    return 'Try one more rep at the same load if you can keep $targetRir in reserve.';
  }
  if (repChange > 1) {
    return 'Try adding one rep at a time up to the target while keeping $targetRir in reserve.';
  }
  return 'Keep the same load if it still feels right for the planned effort.';
}
