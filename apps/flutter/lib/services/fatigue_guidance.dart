import 'dart:convert';
import 'dart:math' as math;

import 'package:strength_guru_core/sync/deload.dart';

import '../db/database.dart';
import '../db/queries.dart';

enum WeekEffort {
  easier('easier'),
  asPlanned('as_planned'),
  harder('harder');

  const WeekEffort(this.stored);
  final String stored;
}

int deloadSets(int sets) => math.max(1, (sets * 3 / 5).round());

int deloadRir(int rir) => math.max(rir, math.min(4, rir + 2));

class FatigueGuidance {
  const FatigueGuidance({
    this.effort,
    this.reason,
    this.note,
    this.changes = const [],
    this.accepted = false,
  });

  final WeekEffort? effort;
  final String? reason;
  final String? note;
  final List<DeloadChange> changes;
  final bool accepted;
}

Future<FatigueGuidance> fatigueGuidance(
  AppDatabase db, {
  required Mesocycle meso,
  required int week,
  required Set<int> deloads,
  required List<String> declining,
  required Map<String, WeekTarget> nextTargets,
  required Set<String> nextSlotIds,
  required bool nextStarted,
}) async {
  final stored = await db.getSetting(weekEffortKey(meso.id, week));
  final effort = WeekEffort.values
      .where((value) => value.stored == stored)
      .firstOrNull;
  final next = week + 1;
  final record = await db.getSetting(deloadRecordKey(meso.id, next));
  if (record != null && record.isNotEmpty && deloads.contains(next)) {
    return FatigueGuidance(
      effort: effort,
      accepted: true,
      changes: deloadChanges((jsonDecode(record) as Map)['changes'] as List),
    );
  }
  final harder = effort == WeekEffort.harder;
  if (declining.isEmpty || (declining.length < 2 && !harder)) {
    return FatigueGuidance(effort: effort);
  }
  final names = declining.length == 1
      ? declining.single
      : '${declining.take(declining.length - 1).join(', ')} and ${declining.last}';
  final reason =
      'Best set performance fell in each of the last two weeks, by more than '
      '3% overall, for $names.'
      '${harder ? ' You rated this week harder than planned.' : ''}';
  final changes = <DeloadChange>[
    for (final slotId in nextSlotIds)
      if (nextTargets[slotId] case final target? when target.reps.isNotEmpty)
        (
          slotId: slotId,
          expectedReps: target.reps,
          expectedRir: target.rir,
          reps: target.reps.take(deloadSets(target.reps.length)).toList(),
          rir: target.rir
              .take(deloadSets(target.reps.length))
              .map(deloadRir)
              .toList(),
        ),
  ];
  final note = next >= meso.numWeeks
      ? 'This is the last week of the block.'
      : deloads.contains(next)
      ? 'Week ${next + 1} is already a planned deload.'
      : nextStarted
      ? 'Week ${next + 1} has already started.'
      : changes.isEmpty
      ? 'Week ${next + 1} has no set targets to reduce.'
      : null;
  return FatigueGuidance(
    effort: effort,
    reason: reason,
    note: note,
    changes: note == null ? changes : const [],
  );
}
