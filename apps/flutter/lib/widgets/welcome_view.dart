import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:strength_guru_core/models/starter_plan.dart';

import '../models/history_import_data.dart';
import '../providers.dart';
import '../screens/generate_program_screen.dart';
import '../screens/history_import_screen.dart';
import '../screens/meso_import_screen.dart';
import '../screens/starter_plans_screen.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_forms.dart';
import '../theme/sg_list.dart';
import '../theme/tokens.dart';
import 'ai_plan_option.dart';
import 'brand_mark.dart';
import 'meso_switcher.dart';
import 'training_preferences.dart';

class NewAccountGate extends ConsumerWidget {
  const NewAccountGate({super.key, required this.otherwise});

  final Widget otherwise;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mesos = ref.watch(allMesosProvider);
    if (mesos.isLoading && !mesos.hasValue) {
      return const Center(child: LoadingMark());
    }
    final blocks = mesos.value;
    return blocks != null && blocks.every((block) => isHistoryBlock(block.id))
        ? WelcomeView(hasHistory: blocks.isNotEmpty)
        : otherwise;
  }
}

class WelcomeView extends StatefulWidget {
  const WelcomeView({super.key, this.hasHistory = false});

  final bool hasHistory;

  @override
  State<WelcomeView> createState() => _WelcomeViewState();
}

class _WelcomeViewState extends State<WelcomeView> {
  StarterGoal _goal = StarterGoal.mix;
  int _days = 3;

  void _open(Widget screen) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => screen));

  void _showBlocks(MesoSwitcher switcher) => showSGSheet<void>(
    context,
    isScrollControlled: true,
    maxHeightFraction: 0.75,
    child: switcher,
  );

  Future<void> _importCsv() async {
    final navigator = Navigator.of(context);
    final csvContent = await pickProgramCsv();
    if (csvContent == null) return;
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => MesoImportScreen(csvContent: csvContent),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final gap = SizedBox(
      height: MediaQuery.textScalerOf(context).scale(16) / 2,
    );
    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Text(text, style: SGText.body(14, color: p.textDim)),
    );
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Set up your first block',
                style: SGText.display(26, color: p.text),
              ),
              if (widget.hasHistory) ...[
                const SizedBox(height: 16),
                SGListItem(
                  title: 'View imported history',
                  subtitle: 'Your past sets are saved',
                  trailing: Icon(Icons.chevron_right, color: p.textDim),
                  onTap: () => _showBlocks(const MesoSwitcher()),
                ),
              ],
              label('Goal'),
              SGChoiceRow<StarterGoal>(
                value: _goal,
                onChanged: (goal) => setState(() => _goal = goal),
                options: [
                  for (final goal in StarterGoal.values)
                    (goal, goal.label, 'goal'),
                ],
              ),
              label('Days a week'),
              SGChoiceRow<int>(
                value: _days,
                onChanged: (days) => setState(() => _days = days),
                options: [
                  for (var days = 2; days <= 5; days++) (days, '$days', 'days'),
                ],
              ),
              const SizedBox(height: 20),
              SGButton.solid(
                label: 'Starter plans',
                color: p.accent,
                fullWidth: true,
                onTap: () =>
                    _open(StarterPlansScreen(goal: _goal, daysPerWeek: _days)),
              ),
              label('Or start another way'),
              AiPlanOption(
                title: 'Import a programme CSV',
                subtitle: 'Import a spreadsheet',
                icon: Icons.upload_file_outlined,
                onTap: _importCsv,
              ),
              gap,
              AiPlanOption(
                title: 'Describe a plan',
                subtitle: 'Review an AI draft before saving',
                icon: Icons.auto_awesome_outlined,
                onTap: () => _open(
                  GenerateProgramScreen(
                    goal: TrainingGoal.values.byName(_goal.name),
                    trainingDays: _days,
                  ),
                ),
              ),
              gap,
              SGListItem(
                title: 'Import training history',
                subtitle: 'Hevy or Strong export',
                trailing: Icon(Icons.history, color: p.textDim),
                onTap: () => _open(const HistoryImportScreen()),
              ),
              gap,
              SGListItem(
                title: 'Create blank block',
                subtitle: 'Build each day yourself',
                trailing: Icon(Icons.add, color: p.textDim),
                onTap: () => _showBlocks(const MesoSwitcher(creating: true)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
