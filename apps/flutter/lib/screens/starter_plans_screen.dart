import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:strength_guru_core/data/starter_plans.dart';
import 'package:strength_guru_core/models/starter_plan.dart';

import '../db/queries.dart';
import '../models/meso_import_data.dart';
import '../db/database.dart';
import '../providers.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_forms.dart';
import '../theme/sg_list.dart';
import '../theme/tokens.dart';
import '../widgets/plan_preview.dart';

export '../widgets/plan_preview.dart' show firstSessionDay;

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
      body: PlanPage(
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
    if (mounted) openNewBlock(context, ref, meso, _data);
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final plan = widget.plan;
    final body = SGText.body(14, color: p.textDim);
    return Scaffold(
      appBar: sgAppBar(context, plan.name),
      body: PlanPage(
        children: [
          Text(plan.summary, style: SGText.body(14, color: p.text)),
          const SizedBox(height: 8),
          Text('${_facts(plan)} · ${_data.numWeeks} weeks', style: body),
          const PlanHeading('Progression'),
          Text(plan.progression, style: body),
          const SizedBox(height: 8),
          PlanDeloads(_data),
          PlanSessions(_data),
        ],
      ),
      bottomNavigationBar: PlanAction(
        label: _copying ? 'Copying...' : 'Use this plan',
        onTap: _copying ? null : _copy,
      ),
    );
  }
}
