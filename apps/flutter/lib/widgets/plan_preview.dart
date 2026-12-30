import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:strength_guru_core/services/supersets.dart';

import '../db/database.dart';
import '../models/meso_import_data.dart';
import '../models/workout_route.dart';
import '../providers.dart';
import '../services/volume_validator.dart';
import '../theme/groups.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_list.dart';
import '../theme/tokens.dart';

DayKey firstSessionDay(
  String mesoId,
  Iterable<int> dayIdxs,
  DateTime now, {
  int week = 0,
}) {
  final today = now.weekday - 1;
  final wait = dayIdxs
      .map((day) => (day - today) % 7)
      .reduce((a, b) => a < b ? a : b);
  return DayKey(mesoId, week, (today + wait) % 7);
}

String weekdayName(int dayIdx) =>
    DateFormat.EEEE().format(DateTime(2024, 1, 1 + dayIdx));

void openNewBlock(
  BuildContext context,
  WidgetRef ref,
  Mesocycle meso,
  MesoImportData data,
) {
  ref.invalidate(activeMesoProvider);
  ref.invalidate(allMesosProvider);
  Iterable<ImportDay> trainingDays(int week) =>
      data.days.where((day) => day.exercisesForWeek(week).isNotEmpty);
  final week = Iterable<int>.generate(
    data.numWeeks,
  ).firstWhere((week) => trainingDays(week).isNotEmpty, orElse: () => 0);
  final days = trainingDays(week);
  final first = firstSessionDay(
    meso.id,
    (days.isEmpty ? data.days : days).map((day) => day.dayIdx),
    DateTime.now(),
    week: week,
  );
  ref.read(workoutRequestProvider.notifier).state = WorkoutRoute.session(first);
  final messenger = ScaffoldMessenger.of(context);
  Navigator.of(context).popUntil((route) => route.isFirst);
  messenger.showSnackBar(
    SnackBar(content: Text('First session: ${weekdayName(first.dayIdx)}.')),
  );
}

class PlanPage extends StatelessWidget {
  const PlanPage({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(padding: const EdgeInsets.all(16), children: children),
      ),
    ),
  );
}

class PlanHeading extends StatelessWidget {
  const PlanHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 8),
    child: Text(text, style: SGText.display(18, color: pal(context).text)),
  );
}

class PlanAction extends StatelessWidget {
  const PlanAction({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: SGButton.solid(label: label, fullWidth: true, onTap: onTap),
        ),
      ),
    ),
  );
}

class PlanDeloads extends StatelessWidget {
  const PlanDeloads(this.data, {super.key});

  final MesoImportData data;

  @override
  Widget build(BuildContext context) {
    final weeks = data.deloadWeeks.toList()..sort();
    return Text(
      'Deload: ${weeks.isEmpty ? 'none' : 'week ${weeks.map((w) => w + 1).join(', ')}'}',
      style: SGText.body(14, color: pal(context).text, weight: FontWeight.w700),
    );
  }
}

class PlanSessions extends StatelessWidget {
  const PlanSessions(this.data, {super.key});

  final MesoImportData data;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const PlanHeading('Weekly sets per muscle'),
      _WeeklySets(data),
      const PlanHeading('Sessions in week 1'),
      for (final day in data.days) _session(day, 0),
      if (data.days.any(_hasChanges)) ...[
        const PlanHeading('Changes in other weeks'),
        for (var week = 1; week < data.numWeeks; week++)
          for (final day in data.days)
            if (day.changedWeeks.containsKey(week))
              _session(day, week, prefix: 'Week ${week + 1}'),
        for (final day in data.days)
          if (_changesAddedWeeks(day)) _session(day, -1, prefix: 'Added weeks'),
      ],
    ],
  );

  bool _hasChanges(ImportDay day) =>
      day.changedWeeks.keys.any((week) => week > 0) || _changesAddedWeeks(day);

  bool _changesAddedWeeks(ImportDay day) =>
      day.changedWeeks.containsKey(-1) &&
      _names(day.exercisesForWeek(-1)) != _names(day.exercises);

  String _names(List<ImportExercise> exercises) =>
      exercises.map((e) => e.name).join('\n');

  Widget _session(ImportDay day, int week, {String? prefix}) {
    final exercises = day.exercisesForWeek(week);
    String idOf(ImportExercise exercise) => '${exercise.slot} ${exercise.name}';
    final groups = [
      for (final group in day.supersets)
        [for (final member in group) '${member.slot} ${member.name}'],
    ];
    final order = arrangeSupersets(exercises, idOf, groups);
    final labels = labelSupersets(order.map(idOf).toList(), groups);
    final labelled = <String>{};
    String line(ImportExercise exercise) {
      final id = idOf(exercise);
      final label = labelled.add(id) ? labels[id] : null;
      return [?label, _describe(exercise, week)].join(' ');
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SGListItem(
        title: [
          ?prefix,
          weekdayName(day.dayIdx),
          if (day.label.isNotEmpty) day.label,
        ].join(' · '),
        subtitle: exercises.isEmpty
            ? 'No exercises'
            : [for (final exercise in order) line(exercise)].join('\n'),
      ),
    );
  }

  String _describe(ImportExercise exercise, int week) {
    final target = exercise.targetForWeek(week);
    if (target.reps.isEmpty) return '${exercise.name}: no targets';
    final reps = target.reps.toSet();
    final rir = target.rir.toSet();
    final sets = reps.length == 1
        ? '${target.reps.length} × ${reps.single}'
        : '${target.reps.join(', ')} reps';
    return '${exercise.name}: $sets, '
        '${rir.length == 1 ? rir.single : target.rir.join(', ')} RIR';
  }
}

class _WeeklySets extends StatelessWidget {
  const _WeeklySets(this.data);

  final MesoImportData data;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final weeks = [
      for (var week = 0; week < data.numWeeks; week++)
        VolumeValidator.setsForWeek(data, week),
    ];
    Widget cell(String text, {bool first = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(
        text,
        textAlign: first ? TextAlign.start : TextAlign.center,
        style: SGText.mono(11, color: first ? p.textDim : p.text),
      ),
    );
    const weeksPerTable = 8;
    return Column(
      children: [
        for (var from = 0; from < data.numWeeks; from += weeksPerTable)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Table(
              columnWidths: const {0: FlexColumnWidth(2.5)},
              children: [
                TableRow(
                  children: [
                    cell('Week', first: true),
                    for (var week = from; week < from + weeksPerTable; week++)
                      if (week < data.numWeeks)
                        cell(
                          '${week + 1}'
                          '${data.deloadWeeks.contains(week) ? ' D' : ''}',
                        )
                      else if (from > 0)
                        cell(''),
                  ],
                ),
                for (final group in MuscleGroup.values)
                  if (weeks.any((sets) => sets.containsKey(group)))
                    TableRow(
                      children: [
                        cell(group.label, first: true),
                        for (
                          var week = from;
                          week < from + weeksPerTable;
                          week++
                        )
                          if (week < data.numWeeks)
                            cell('${weeks[week][group] ?? 0}')
                          else if (from > 0)
                            cell(''),
                      ],
                    ),
              ],
            ),
          ),
      ],
    );
  }
}
