import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../db/queries.dart';
import '../providers.dart';
import '../theme/groups.dart';
import 'week_target_editor.dart';

class MesoEditSheet extends ConsumerWidget {
  final String mesoId;
  final int weekIdx;
  final int numWeeks;
  final String slotId;
  final String exerciseName;
  final MuscleGroup group;
  final WeekTarget? initialTarget;

  const MesoEditSheet({
    super.key,
    required this.mesoId,
    required this.weekIdx,
    required this.numWeeks,
    required this.slotId,
    required this.exerciseName,
    required this.group,
    required this.initialTarget,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.read(dbProvider);
    return WeekTargetEditor(
      exerciseName: exerciseName,
      group: group,
      weekIdx: weekIdx,
      reps: initialTarget?.reps ?? const [8, 8, 8],
      rir: initialTarget?.rir ?? const [3, 3, 3],
      defaultRir: 3,
      hasLaterTargets: (_, _) => _hasLaterTargets(db),
      onSave: (reps, rir, forward) async {
        if (forward) {
          await db.applyWeekTargetForward(
            mesoId: mesoId,
            fromWeekIdx: weekIdx,
            numWeeks: numWeeks,
            slotId: slotId,
            reps: reps,
            rir: rir,
          );
        } else {
          await db.upsertWeekTarget(
            mesoId: mesoId,
            weekIdx: weekIdx,
            slotId: slotId,
            reps: reps,
            rir: rir,
          );
        }

        if (!context.mounted) return;
        for (var w = 0; w < numWeeks; w++) {
          ref.invalidate(weekTargetsProvider(WeekKey(mesoId, w)));
        }
      },
    );
  }

  Future<bool> _hasLaterTargets(AppDatabase db) async {
    for (var week = weekIdx + 1; week < numWeeks; week++) {
      if ((await db.getWeekTargets(mesoId, week)).containsKey(slotId)) {
        return true;
      }
    }
    return false;
  }
}
