import 'package:flutter/foundation.dart';

import 'meso_import_data.dart';

typedef PlanRevisionChange = ({String label, String? before, String? after});

List<PlanRevisionChange> planRevisionDiff(
  MesoImportData original,
  MesoImportData proposed,
) => [
  if (original.name != proposed.name)
    (label: 'Plan name', before: original.name, after: proposed.name),
  for (var day = 0; day < original.days.length; day++)
    ..._dayChanges(
      day,
      original.days[day],
      proposed.days[day],
      original.numWeeks,
    ),
];

List<PlanRevisionChange> _dayChanges(
  int index,
  ImportDay before,
  ImportDay after,
  int weeks,
) {
  final label = 'Day ${index + 1}';
  final changes = <PlanRevisionChange>[
    if (before.label != after.label)
      (label: '$label · Label', before: before.label, after: after.label),
  ];
  final matched = <int>{};
  for (final (position, exercise) in before.exercises.indexed) {
    final revised = after.exercises.indexed.where((entry) {
      return entry.$2.name == exercise.name && !matched.contains(entry.$1);
    }).firstOrNull;
    final revisedPosition = revised?.$1;
    final title = '$label · ${exercise.name}';
    if (revisedPosition == null) {
      changes.add((
        label: title,
        before: _exerciseSummary(exercise, position, weeks),
        after: null,
      ));
      continue;
    }
    matched.add(revisedPosition);
    final revisedExercise = after.exercises[revisedPosition];
    if (exercise.muscleGroup != revisedExercise.muscleGroup) {
      changes.add((
        label: '$title · Muscle group',
        before: exercise.muscleGroup,
        after: revisedExercise.muscleGroup,
      ));
    }
    if (before.exercises.length == after.exercises.length &&
        position != revisedPosition) {
      changes.add((
        label: '$title · Order',
        before: 'Exercise ${position + 1}',
        after: 'Exercise ${revisedPosition + 1}',
      ));
    }
    for (var week = 0; week < weeks; week++) {
      final prior = exercise.targetForWeek(week);
      final next = revisedExercise.targetForWeek(week);
      if (!listEquals(prior.reps, next.reps) ||
          !listEquals(prior.rir, next.rir)) {
        changes.add((
          label: '$title · Week ${week + 1}',
          before: _target(prior),
          after: _target(next),
        ));
      }
    }
  }
  for (final (position, exercise) in after.exercises.indexed) {
    if (!matched.contains(position)) {
      changes.add((
        label: '$label · ${exercise.name}',
        before: null,
        after: _exerciseSummary(exercise, position, weeks),
      ));
    }
  }
  return changes;
}

String _exerciseSummary(ImportExercise exercise, int position, int weeks) => [
  'Exercise ${position + 1} · ${exercise.muscleGroup}',
  for (var week = 0; week < weeks; week++)
    'Week ${week + 1} · ${_target(exercise.targetForWeek(week))}',
].join('\n');

String _target(ImportWeekTarget target) =>
    '${target.reps.length} sets · reps ${target.reps.join(', ')} · RIR ${target.rir.join(', ')}';
