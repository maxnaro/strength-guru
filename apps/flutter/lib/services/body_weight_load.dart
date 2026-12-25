import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:strength_guru_core/util/rep_calc.dart';

import '../db/database.dart';
import '../providers.dart';
import 'body_weight.dart';

const fullBodyWeightExercises = {
  'Dips',
  'Dips (Chest-focused)',
  'Dips (Triceps-focused)',
  'Pull-ups',
  'Chin-ups',
  'Neutral-grip Pull-ups',
  'Weighted Pull-ups',
  'Wide-grip Pull-ups',
  'Chin-ups (Biceps Focus)',
  'Towel Pull-ups',
};

bool isFullBodyWeight(String exerciseName) =>
    fullBodyWeightExercises.contains(exerciseName);

bool isPerHand(String exerciseName) => RegExp(
  r'\b(?:dumbbells?|db)\b',
  caseSensitive: false,
).hasMatch(exerciseName);

class BodyWeightEstimate {
  const BodyWeightEstimate({
    required this.load,
    required this.belowZero,
    required this.previous,
    required this.current,
  });

  final double load;
  final bool belowZero;
  final BodyWeightMeasurement previous;
  final BodyWeightMeasurement current;

  String get explanation => [
    'This estimate counts your body weight: '
        '${previous.amount} measured on ${isoDay(previous.date)} for last session '
        'and ${current.amount} measured on ${isoDay(current.date)} for today.',
    if (belowZero)
      'The result is below your body weight, so the suggestion is bodyweight only.',
  ].join(' ');
}

BodyWeightMeasurement? _latestOn(
  List<BodyWeightMeasurement> measurements,
  DateTime date,
) => measurements.lastWhereOrNull((entry) => !entry.date.isAfter(date));

BodyWeightEstimate? estimateBodyWeightLoad({
  required SetEntry previous,
  required DateTime sessionDate,
  required List<BodyWeightMeasurement> measurements,
  required int targetReps,
  required int targetRir,
  required DateTime now,
}) {
  final added = previous.weight ?? 0;
  final reps = previous.reps;
  final rir = previous.rir;
  final before = _latestOn(measurements, sessionDate);
  final current = _latestOn(measurements, now);
  if (before == null ||
      current == null ||
      !added.isFinite ||
      added < 0 ||
      reps == null ||
      reps < 1 ||
      reps > 50 ||
      rir == null ||
      rir < 0 ||
      targetReps < 1 ||
      targetReps > 50) {
    return null;
  }
  const formula = RepFormula.epley;
  final total = before.kilograms + added;
  final estimated = reps + rir == targetReps + targetRir
      ? total
      : weightForReps(
          estimate1Rm(total, reps, rir, formula),
          targetReps,
          targetRir,
          formula,
        );
  final remaining = estimated - current.kilograms;
  if (remaining > 500) return null;
  const tolerance = 1e-6;
  return BodyWeightEstimate(
    load: remaining <= 0
        ? 0
        : (remaining - added).abs() < tolerance
        ? added
        : roundToStep(remaining, 2.5),
    belowZero: remaining < -tolerance,
    previous: before,
    current: current,
  );
}

final sessionStartProvider = FutureProvider.autoDispose
    .family<DateTime?, String>((ref, sessionId) async {
      final db = ref.watch(dbProvider);
      final session = await (db.select(
        db.sessionLogs,
      )..where((row) => row.id.equals(sessionId))).getSingleOrNull();
      return session?.startedAt;
    }, retry: (_, _) => null);

BodyWeightEstimate? watchBodyWeightEstimate(
  WidgetRef ref, {
  required SetEntry previous,
  required int targetReps,
  required int targetRir,
  required DateTime now,
}) {
  final measurements = ref.watch(bodyWeightProvider).value?.measurements;
  if (measurements == null || measurements.isEmpty) return null;
  final start = ref.watch(sessionStartProvider(previous.sessionId));
  final sessionDate = (start.value ?? previous.loggedAt)?.toLocal();
  if (start.isLoading || sessionDate == null) return null;
  return estimateBodyWeightLoad(
    previous: previous,
    sessionDate: DateTime(sessionDate.year, sessionDate.month, sessionDate.day),
    measurements: measurements,
    targetReps: targetReps,
    targetRir: targetRir,
    now: now,
  );
}
