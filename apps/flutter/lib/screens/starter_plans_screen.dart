import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:strength_guru_core/data/starter_plans.dart';
import 'package:strength_guru_core/models/starter_plan.dart';

import '../db/database.dart';
import '../db/queries.dart';
import '../models/meso_import_data.dart';
import '../models/workout_route.dart';
import '../providers.dart';
import '../services/volume_validator.dart';
import '../theme/groups.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_forms.dart';
import '../theme/sg_list.dart';
import '../theme/tokens.dart';

DayKey firstSessionDay(String mesoId, Iterable<int> dayIdxs, DateTime now) {
  final today = now.weekday - 1;
  final wait = dayIdxs
      .map((day) => (day - today) % 7)
      .reduce((a, b) => a < b ? a : b);
  return DayKey(mesoId, 0, (today + wait) % 7);
}

String _weekdayName(int dayIdx) =>
    DateFormat.EEEE().format(DateTime(2024, 1, 1 + dayIdx));

String _facts(StarterPlan plan) =>
    '${plan.daysPerWeek} days a week · ${plan.goal.label} · '
    '${plan.equipment.join(', ')}';

class StarterPlansScreen extends StatefulWidget {
  const StarterPlansScreen({super.key, this.goal, this.daysPerWeek});

  final StarterGoal? goal;
  final int? daysPerWeek;

  @override
  State<StarterPlansScreen> createState() => _StarterPlansScreenState();
}

class _StarterPlansScreenState extends State<StarterPlansScreen> {
  late StarterGoal? _goal = widget.goal;
  late int? _days = widget.daysPerWeek;

  @override
  Widget build(BuildContext context) {
    final matches = starterPlans
        .where(
          (plan) =>
              (_goal == null || plan.goal == _goal) &&
              (_days == null || plan.daysPerWeek == _days),
        )
        .toList();
    return Scaffold(
      appBar: sgAppBar(context, 'Starter plans'),
      body: _Page(
        children: [
          SGChoiceRow<StarterGoal?>(
            value: _goal,
            onChanged: (goal) => setState(() => _goal = goal),
            options: [
              (null, 'Any', 'goal'),
              for (final goal in StarterGoal.values) (goal, goal.label, 'goal'),
            ],
          ),
          const SizedBox(height: 8),
          SGChoiceRow<int?>(
            value: _days,
            onChanged: (days) => setState(() => _days = days),
            options: [
              (null, 'Any', 'days'),
              for (var days = 2; days <= 5; days++) (days, '$days', 'days'),
            ],
          ),
          const SizedBox(height: 16),
          if (matches.isEmpty)
            const SGListMessage('No starter plan matches these filters.'),
          for (final plan in matches)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SGListItem(
                title: plan.name,
                subtitle: '${plan.summary}\n${_facts(plan)}',
                trailing: Icon(
                  Icons.chevron_right,
                  color: pal(context).textDim,
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => _StarterPlanPreview(plan),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Page extends StatelessWidget {
  const _Page({required this.children});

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

class _StarterPlanPreview extends ConsumerStatefulWidget {
  const _StarterPlanPreview(this.plan);

  final StarterPlan plan;

  @override
  ConsumerState<_StarterPlanPreview> createState() =>
      _StarterPlanPreviewState();
}

class _StarterPlanPreviewState extends ConsumerState<_StarterPlanPreview> {
  late final MesoImportData _data = widget.plan.build();
  bool _copying = false;

  Future<void> _copy() async {
    setState(() => _copying = true);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final Mesocycle meso;
    try {
      meso = await ref.read(dbProvider).importMesoFromPlan(widget.plan.build());
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not copy the plan: $error')),
      );
      if (mounted) setState(() => _copying = false);
      return;
    }
    if (!mounted) return;
    ref.invalidate(activeMesoProvider);
    ref.invalidate(allMesosProvider);
    final first = firstSessionDay(
      meso.id,
      _data.days.map((day) => day.dayIdx),
      DateTime.now(),
    );
    ref.read(workoutRequestProvider.notifier).state = WorkoutRoute.session(
      first,
    );
    navigator.popUntil((route) => route.isFirst);
    messenger.showSnackBar(
      SnackBar(content: Text('First session: ${_weekdayName(first.dayIdx)}.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final plan = widget.plan;
    final body = SGText.body(14, color: p.textDim);
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 8),
      child: Text(text, style: SGText.display(18, color: p.text)),
    );
    return Scaffold(
      appBar: sgAppBar(context, plan.name),
      body: _Page(
        children: [
          Text(plan.summary, style: SGText.body(14, color: p.text)),
          const SizedBox(height: 8),
          Text('${_facts(plan)} · ${_data.numWeeks} weeks', style: body),
          heading('Progression'),
          Text(plan.progression, style: body),
          const SizedBox(height: 8),
          Text(
            'Deload: week ${_data.deloadWeeks.map((w) => w + 1).join(', ')}',
            style: SGText.body(14, color: p.text, weight: FontWeight.w700),
          ),
          heading('Weekly sets per muscle'),
          _WeeklySets(_data),
          heading('Sessions in week 1'),
          for (final day in _data.days)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SGListItem(
                title: '${_weekdayName(day.dayIdx)} · ${day.label}',
                subtitle: day.exercises.map(_describe).join('\n'),
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: SGButton.solid(
                label: _copying ? 'Copying...' : 'Use this plan',
                color: p.accent,
                fullWidth: true,
                onTap: _copying ? null : _copy,
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _describe(ImportExercise exercise) {
    final target = exercise.targetForWeek(0);
    return '${exercise.name}: ${target.reps.length} × ${target.reps.first}, '
        '${target.rir.first} RIR';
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
    return Table(
      columnWidths: const {0: FlexColumnWidth(2.5)},
      children: [
        TableRow(
          children: [
            cell('Week', first: true),
            for (var week = 0; week < data.numWeeks; week++)
              cell('${week + 1}${data.deloadWeeks.contains(week) ? ' D' : ''}'),
          ],
        ),
        for (final group in MuscleGroup.values)
          if (weeks.any((sets) => sets.containsKey(group)))
            TableRow(
              children: [
                cell(group.label, first: true),
                for (final sets in weeks) cell('${sets[group] ?? 0}'),
              ],
            ),
      ],
    );
  }
}
