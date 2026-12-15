import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/meso_import_data.dart';
import '../theme/groups.dart';
import 'week_target_editor.dart';

class ImportWeekEditSheet extends StatelessWidget {
  final ImportExercise ex;
  final int weekIdx;
  final int numWeeks;
  final MuscleGroup group;
  final VoidCallback onChanged;

  const ImportWeekEditSheet({
    super.key,
    required this.ex,
    required this.weekIdx,
    required this.numWeeks,
    required this.group,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final target = ex.targetForWeek(weekIdx);
    return WeekTargetEditor(
      exerciseName: ex.name,
      group: group,
      weekIdx: weekIdx,
      reps: target.reps,
      rir: target.rir,
      defaultRir: 2,
      hasLaterTargets: (reps, rir) async => ex.weekTargets.any(
        (later) =>
            later.weekIdx > weekIdx &&
            (!listEquals(later.reps, reps) || !listEquals(later.rir, rir)),
      ),
      onSave: (reps, rir, forward) async {
        final end = forward ? numWeeks - 1 : weekIdx;
        for (var week = weekIdx; week <= end; week++) {
          ex.setWeekTarget(
            ImportWeekTarget(
              weekIdx: week,
              reps: List.of(reps),
              rir: List.of(rir),
            ),
          );
        }
        onChanged();
      },
    );
  }
}
