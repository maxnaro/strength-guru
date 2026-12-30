import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/meso_import_data.dart';
import '../theme/groups.dart';
import '../theme/tokens.dart';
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
    final p = pal(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Edit weekly target', style: SGText.display(20, color: p.text)),
        const SizedBox(height: 4),
        Text(
          'Adjust sets, reps and effort for this week.',
          style: SGText.body(13, color: p.textDim),
        ),
        const SizedBox(height: 16),
        WeekTargetEditor(
          exerciseName: ex.name,
          group: group,
          weekIdx: weekIdx,
          reps: target.reps,
          rir: target.rir,
          defaultRir: 2,
          hasLaterTargets: (reps, rir) async => ex.weekTargets.any(
            (later) =>
                later.weekIdx > weekIdx &&
                later.reps.isNotEmpty &&
                (!listEquals(later.reps, reps) || !listEquals(later.rir, rir)),
          ),
          onSave: (reps, rir, forward) async {
            final end = forward ? numWeeks - 1 : weekIdx;
            ex.separateWeeks(numWeeks);
            for (var week = weekIdx; week <= end; week++) {
              final leftOut = ex.targetForWeek(week).reps.isEmpty;
              if (week > weekIdx && leftOut && target.reps.isNotEmpty) continue;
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
        ),
      ],
    );
  }
}
