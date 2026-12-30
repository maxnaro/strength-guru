import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../db/queries.dart';
import '../models/meso_import_data.dart';
import '../models/plan_advisory.dart';
import '../providers.dart';
import '../screens/meso_import_screen.dart';
import '../services/llm_service.dart';
import '../services/volume_validator.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_forms.dart';
import '../theme/tokens.dart';
import 'training_preferences.dart';
import 'brand_mark.dart';

class VolumeValidationSheet extends ConsumerStatefulWidget {
  final Mesocycle meso;

  const VolumeValidationSheet({super.key, required this.meso});

  @override
  ConsumerState<VolumeValidationSheet> createState() =>
      _VolumeValidationSheetState();
}

class _VolumeValidationSheetState extends ConsumerState<VolumeValidationSheet> {
  var _experience = ExperienceLevel.intermediate;
  var _goal = TrainingGoal.hypertrophy;
  VolumeAssessment? _assessment;
  bool _fixSimplifiesPlan = false;
  bool _loading = false;
  final _sportController = TextEditingController();

  Future<void> _runValidation() async {
    setState(() {
      _loading = true;
      _assessment = null;
    });

    try {
      final db = ref.read(dbProvider);
      final importData = (await db.exportMesoForSharing(widget.meso.id)).data;

      final results = VolumeValidator.assess(
        importData,
        experienceLevel: _experience.name,
        goal: _goal.name,
      );

      if (mounted) {
        setState(() {
          _assessment = results;
          _fixSimplifiesPlan = importData.days.any(
            (day) => day.changedWeeks.isNotEmpty || day.supersets.isNotEmpty,
          );
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Validation failed: $e')));
      }
    }
  }

  @override
  void dispose() {
    _sportController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Review weekly volume',
                style: SGText.display(20, color: p.text),
              ),
              const SizedBox(height: 4),
              Text(
                'Check set counts by muscle group before changing your plan.',
                style: SGText.body(14, color: p.textDim),
              ),
              const SizedBox(height: 24),

              TrainingPreferences(
                experience: _experience,
                goal: _goal,
                onExperienceChanged: (value) => setState(() {
                  _experience = value;
                  _assessment = null;
                }),
                onGoalChanged: (value) => setState(() {
                  _goal = value;
                  _assessment = null;
                }),
              ),
              const SizedBox(height: 20),
              SGTextInput(
                controller: _sportController,
                label: 'Sport / context (optional)',
                hint: 'climbing, running, BJJ…',
              ),
            ],
          ),
        ),

        const SizedBox(height: 24),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SGButton.solid(
            label: 'Check this plan',
            fullWidth: true,
            onTap: _loading ? null : _runValidation,
          ),
        ),

        const SizedBox(height: 20),

        if (_loading)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(40),
              child: const LoadingMark(),
            ),
          )
        else if (_assessment case final result?) ...[
          if (result.checked > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                'Weekly volume fit · ${(100 * result.inRange / result.checked).round()}%\n'
                '${result.inRange} of ${result.checked} weekly muscle group checks '
                'within range. Deloads can lower this score.',
                style: SGText.body(13, color: p.textDim),
              ),
            ),
          _ResultsView(
            advisories: result.advisories,
            palette: p,
            onFixRequested: () => _onFixRequested(result.advisories),
          ),
          if (_fixSimplifiesPlan && result.advisories.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(
                'Fix with AI drafts a new plan from week 1. It leaves out '
                'supersets and exercise changes made in other weeks.',
                style: SGText.body(13, color: p.textDim),
              ),
            ),
        ] else
          const SizedBox(height: 20),

        SizedBox(height: bottomPad + 16),
      ],
    );
  }

  Future<void> _onFixRequested(List<PlanAdvisory> advisories) async {
    final experience = _experience.name;
    final goal = _goal.name;
    final sport = _sportController.text.trim();
    final db = ref.read(dbProvider);
    final llm = ref.read(llmServiceProvider);
    final url = await db.getSetting('llm_api_url') ?? LlmService.defaultUrl;
    final importData = await db.exportMesoToImportData(widget.meso.id);
    final exercises = await db.allExercises();
    final lib = exercises.map((e) => (name: e.name, group: e.group)).toList();

    if (!mounted) return;

    Future<MesoImportData> fix(
      MesoImportData plan,
      List<PlanAdvisory> issues,
      JobView view,
    ) => llm.fixPlanAdvisories(
      plan,
      issues,
      apiUrl: url,
      experienceLevel: experience,
      goal: goal,
      sportContext: sport,
      exerciseLibrary: lib,
      view: view,
    );

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MesoImportScreen(
          dataProducer: (view) => fix(importData, advisories, view),
          fixProducer: fix,
        ),
      ),
    );
  }
}

class _ResultsView extends StatelessWidget {
  final List<PlanAdvisory> advisories;
  final SGPalette palette;
  final VoidCallback? onFixRequested;

  const _ResultsView({
    required this.advisories,
    required this.palette,
    this.onFixRequested,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette;

    if (advisories.isEmpty) {
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: p.success.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(SGRadius.card),
          border: Border.all(
            color: p.success.withValues(alpha: 0.3),
            width: 0.5,
          ),
        ),
        child: Row(
          children: [
            Icon(SGIcons.check, color: p.success, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Volume looks optimal across the plan!',
                style: SGText.body(
                  14,
                  color: p.success,
                  weight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: p.warn.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(SGRadius.card),
          border: Border.all(color: p.warn.withValues(alpha: 0.3), width: 0.5),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              initiallyExpanded: true,
              tilePadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 2,
              ),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              title: Row(
                children: [
                  Icon(Icons.warning_amber_rounded, color: p.text, size: 24),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      '(${advisories.length})',
                      style: SGText.body(
                        16,
                        color: p.text,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (onFixRequested != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: SGButton.ghost(
                        label: 'Fix with AI',
                        leadingIcon: Icon(
                          Icons.auto_awesome,
                          size: 14,
                          color: p.text,
                        ),
                        color: p.text,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        onTap: onFixRequested,
                      ),
                    ),
                ],
              ),
              children: advisories
                  .map(
                    (a) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('• ', style: SGText.mono(12, color: p.textDim)),
                          Expanded(
                            child: Text(
                              a.message,
                              style: SGText.mono(12, color: p.textDim),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
        ),
      ),
    );
  }
}
