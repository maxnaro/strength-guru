import '../db/database.dart';

String? setGuidance({
  required SetEntry? previous,
  required int targetReps,
  required int targetRir,
  required bool deload,
  required DateTime now,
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
  final loggedAt = previous.loggedAt;
  if (loggedAt == null ||
      loggedAt.isAfter(now) ||
      now.difference(loggedAt) >= const Duration(days: 14)) {
    return '$evidence Check how the warm-up feels before choosing a load.';
  }
  final repChange = targetReps - reps;
  final spareReps = rir - targetRir;
  if (repChange > spareReps) {
    return '$evidence Try a lighter load to reach the planned reps with enough in reserve.';
  }
  if (repChange == 1) {
    return '$evidence Try one more rep at the same load if you can keep $targetRir in reserve.';
  }
  if (repChange > 1) {
    return '$evidence Try adding one rep at a time up to the target while keeping $targetRir in reserve.';
  }
  return '$evidence Keep the same load if it still feels right for the planned effort.';
}
