import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../db/queries.dart';
import '../models/meso_import_data.dart';
import '../providers.dart';
import '../screens/meso_import_screen.dart';
import '../services/athlete_profile.dart';
import '../services/browser_sync.dart';
import '../services/llm_service.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_forms.dart';
import '../theme/tokens.dart';
import '../theme/sg_list.dart';
import '../theme/sg_motion.dart';
import 'athlete_profile_screen.dart';
import '../widgets/training_preferences.dart';

class GenerateProgramScreen extends ConsumerStatefulWidget {
  const GenerateProgramScreen({super.key, this.goal, this.trainingDays});

  final TrainingGoal? goal;
  final int? trainingDays;

  @override
  ConsumerState<GenerateProgramScreen> createState() =>
      _GenerateProgramScreenState();
}

class _GenerateProgramScreenState extends ConsumerState<GenerateProgramScreen> {
  final _descriptionFocus = FocusNode();
  bool _missingDescription = false;
  final _descriptionController = TextEditingController();
  final _sportController = TextEditingController();
  int _numWeeks = 5;
  late int _trainingDays = widget.trainingDays ?? 4;
  ExperienceLevel _experience = ExperienceLevel.intermediate;
  late TrainingGoal _goal = widget.goal ?? TrainingGoal.mix;
  List<Mesocycle> _mesocycles = [];
  String? _basisMesoId;
  String _basisMode = 'inspiration';
  BrowserSync? _drafts;
  String? _draftKey;
  bool _draftEdited = false;
  bool _loadingDraft = false;
  bool _readingProfile = false;

  @override
  void initState() {
    super.initState();
    _descriptionController.addListener(_saveDraft);
    _sportController.addListener(_saveDraft);
    _loadSettings();
    _loadDraft();
  }

  @override
  void dispose() {
    _descriptionFocus.dispose();
    _descriptionController.dispose();
    _sportController.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final db = ref.read(dbProvider);
    final mesos = await db.watchAllMesocycles().first;
    if (mounted) {
      setState(() {
        _mesocycles = mesos;
      });
    }
  }

  Future<void> _loadDraft() async {
    try {
      final drafts = ref.read(syncClientProvider);
      if (drafts == null) return;
      _drafts = drafts;
      final key = _draftKey = drafts.generationDraftKey();
      final saved = await drafts.readDraft(key);
      if (!mounted || _draftEdited || saved is! Map<String, dynamic>) return;
      _loadingDraft = true;
      setState(() {
        _descriptionController.text = saved['description'] as String? ?? '';
        _sportController.text = saved['sport'] as String? ?? '';
        _numWeeks = (saved['numWeeks'] as num? ?? _numWeeks)
            .clamp(1, 16)
            .toInt();
        _trainingDays =
            widget.trainingDays ??
            (saved['trainingDays'] as num? ?? _trainingDays)
                .clamp(1, 7)
                .toInt();
        _experience =
            ExperienceLevel.values
                .where((value) => value.name == saved['experience'])
                .firstOrNull ??
            _experience;
        _goal =
            widget.goal ??
            TrainingGoal.values
                .where((value) => value.name == saved['goal'])
                .firstOrNull ??
            _goal;
        final basis = saved['basis'] as String?;
        _basisMesoId = basis == null || basis.isEmpty ? null : basis;
        _basisMode = saved['basisMode'] == 'progress'
            ? 'progress'
            : 'inspiration';
      });
    } catch (_) {
    } finally {
      _loadingDraft = false;
    }
  }

  void _saveDraft() {
    if (_loadingDraft) return;
    _draftEdited = true;
    final drafts = _drafts;
    final key = _draftKey;
    if (drafts == null || key == null) return;
    unawaited(
      drafts
          .writeDraft(key, {
            'description': _descriptionController.text,
            'sport': _sportController.text,
            'numWeeks': _numWeeks,
            'trainingDays': _trainingDays,
            'experience': _experience.name,
            'goal': _goal.name,
            'basis': _basisMesoId ?? '',
            'basisMode': _basisMode,
          })
          .catchError((Object _) {}),
    );
  }

  void _updateDraft(VoidCallback update) {
    setState(update);
    _saveDraft();
  }

  Future<AthleteProfile?> _readProfile(AthleteProfileStore store) async {
    if (_readingProfile) return null;
    setState(() => _readingProfile = true);
    try {
      return await store.read();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not load the athlete profile.')),
        );
      }
      return null;
    } finally {
      if (mounted) setState(() => _readingProfile = false);
    }
  }

  Future<void> _editProfile() async {
    final store = ref.read(athleteProfileStoreProvider);
    final profile = await _readProfile(store);
    if (!mounted || profile == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => AthleteProfileScreen(profile: profile, store: store),
      ),
    );
  }

  Future<void> _onGenerate() async {
    final description = _descriptionController.text.trim();
    if (description.isEmpty) {
      setState(() => _missingDescription = true);
      _descriptionFocus.requestFocus();
      return;
    }

    final profile = await _readProfile(ref.read(athleteProfileStoreProvider));
    if (!mounted || profile == null) return;
    final desc = profile.generationDescription(description);

    final url = LlmService.defaultUrl;
    final llm = ref.read(llmServiceProvider);
    final db = ref.read(dbProvider);
    final exercises = await db.allExercises();

    MesoImportData? priorMeso;
    if (_basisMesoId != null) {
      priorMeso = await db.exportMesoToImportData(_basisMesoId!);
    }

    if (!mounted) return;
    final bool progressMode = priorMeso != null && _basisMode == 'progress';
    final weeks = progressMode ? priorMeso.numWeeks : _numWeeks;
    final exp = _experience.name;
    final goalStr = _goal.name;
    final int? days = progressMode ? null : _trainingDays;
    final sport = _sportController.text.trim();
    final exerciseLibrary = exercises
        .map((e) => (name: e.name, group: e.group))
        .toList();
    final capturedBasisMode = _basisMode;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MesoImportScreen(
          dataProducer: (onProgress, onReasoning) => llm.interpretDescription(
            desc,
            weeks,
            apiUrl: url,
            experienceLevel: exp,
            goal: goalStr,
            trainingDays: days,
            sportContext: sport,
            exerciseLibrary: exerciseLibrary,
            priorMeso: priorMeso,
            basisMode: capturedBasisMode,
            onProgress: onProgress,
            onReasoning: onReasoning,
          ),
          fixProducer: (currentData, advisories, onReasoning) =>
              llm.fixPlanAdvisories(
                currentData,
                advisories,
                apiUrl: url,
                experienceLevel: exp,
                goal: goalStr,
                sportContext: sport,
                description: desc,
                exerciseLibrary: exerciseLibrary,
                onReasoning: onReasoning,
              ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final selectedMeso = _mesocycles
        .where((m) => m.id == _basisMesoId)
        .firstOrNull;
    final progressMode = selectedMeso != null && _basisMode == 'progress';
    final sessions = _trainingDays * _numWeeks;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: sgAppBar(context, 'Generate Program'),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Describe your program',
                    style: SGText.display(20, color: p.text),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Include your equipment, schedule and any exercises to avoid.',
                    style: SGText.body(14, color: p.textDim),
                  ),
                  const SizedBox(height: 16),
                  SGPanel(
                    child: Row(
                      spacing: 10,
                      children: [
                        Icon(
                          Icons.rate_review_outlined,
                          color: p.accent,
                          size: 18,
                        ),
                        Expanded(
                          child: Text(
                            'You can review and edit each day before saving.',
                            style: SGText.body(13, color: p.text),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (_mesocycles.isNotEmpty) ...[
                    Text(
                      'Base on prior mesocycle (optional)',
                      style: SGText.body(13, color: p.textDim),
                    ),
                    const SizedBox(height: 8),
                    _MesoPicker(
                      mesocycles: _mesocycles,
                      selectedId: _basisMesoId,
                      palette: p,
                      onChanged: (id) => _updateDraft(() => _basisMesoId = id),
                    ),
                    if (_basisMesoId != null) ...[
                      const SizedBox(height: 12),
                      SGChoiceRow<String>(
                        value: _basisMode,
                        options: const [
                          ('inspiration', 'Inspiration', 'adapts freely'),
                          ('progress', 'Progress from', 'keeps structure'),
                        ],
                        onChanged: (v) => _updateDraft(() => _basisMode = v),
                      ),
                    ],
                    const SizedBox(height: 24),
                  ],
                  SGTextInput(
                    controller: _descriptionController,
                    label: 'Program description',
                    hint:
                        'I prefer an upper/lower split with dumbbells and a bench. Keep sessions under 45 minutes.',
                    maxLines: 6,
                    minLines: 3,
                    focusNode: _descriptionFocus,
                    onChanged: (text) {
                      if (_missingDescription && text.trim().isNotEmpty) {
                        setState(() => _missingDescription = false);
                      }
                    },
                    errorText: _missingDescription
                        ? 'Describe your program to continue.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  SGButton.soft(
                    onTap: _readingProfile ? null : _editProfile,
                    leadingIcon: const Icon(Icons.person_outline, size: 18),
                    label: 'Athlete profile',
                  ),
                  const SizedBox(height: 24),
                  TrainingPreferences(
                    experience: _experience,
                    goal: _goal,
                    onExperienceChanged: (v) =>
                        _updateDraft(() => _experience = v),
                    onGoalChanged: (v) => _updateDraft(() => _goal = v),
                  ),
                  const SizedBox(height: 24),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: p.surface,
                      borderRadius: BorderRadius.circular(SGRadius.card),
                      border: Border.all(color: p.border),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.calendar_month_outlined,
                              color: p.accent,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Training schedule',
                                style: SGText.display(16, color: p.text),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (progressMode)
                          Text(
                            'Using the schedule from ${selectedMeso.name} (${selectedMeso.numWeeks} ${selectedMeso.numWeeks == 1 ? "week" : "weeks"}).',
                            style: SGText.body(14, color: p.textDim),
                          )
                        else ...[
                          SGStepper(
                            value: _trainingDays,
                            min: 1,
                            max: 7,
                            step: 1,
                            label: 'TRAINING DAYS / WEEK',
                            accentColor: p.accent,
                            onChanged: (v) =>
                                _updateDraft(() => _trainingDays = v.toInt()),
                          ),
                          const SizedBox(height: 16),
                          SGStepper(
                            value: _numWeeks,
                            min: 1,
                            max: 16,
                            step: 1,
                            label: 'WEEKS',
                            accentColor: p.accent,
                            onChanged: (v) =>
                                _updateDraft(() => _numWeeks = v.toInt()),
                          ),
                          Divider(height: 28, color: p.border),
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              '$sessions planned ${sessions == 1 ? "session" : "sessions"}',
                              style: SGText.body(
                                15,
                                color: p.accent,
                                weight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Sport / Context (optional)',
                    style: SGText.body(13, color: p.textDim),
                  ),
                  const SizedBox(height: 8),
                  SGTextInput(
                    controller: _sportController,
                    label: 'Sport / context',
                    hint: 'climbing, running, BJJ, general fitness…',
                    maxLines: 1,
                  ),
                  const SizedBox(height: 24),
                  SGButton.solid(
                    label: 'Generate Program',
                    color: p.accent,
                    fullWidth: true,
                    onTap: _readingProfile ? null : _onGenerate,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MesoPicker extends StatelessWidget {
  final List<Mesocycle> mesocycles;
  final String? selectedId;
  final SGPalette palette;
  final ValueChanged<String?> onChanged;

  const _MesoPicker({
    required this.mesocycles,
    required this.selectedId,
    required this.palette,
    required this.onChanged,
  });

  void _openSheet(BuildContext context) {
    final p = palette;
    showSGSheet(
      context,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Prior mesocycle', style: SGText.display(18, color: p.text)),
          const SizedBox(height: 16),
          _OptionTile(
            label: 'None',
            sub: 'generate fresh',
            selected: selectedId == null,
            palette: p,
            onTap: () {
              onChanged(null);
              Navigator.pop(context);
            },
          ),
          const SizedBox(height: 6),
          ...mesocycles.map(
            (m) => Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _OptionTile(
                label: m.name,
                sub: '${m.numWeeks} weeks',
                selected: selectedId == m.id,
                palette: p,
                onTap: () {
                  onChanged(m.id);
                  Navigator.pop(context);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final selected = mesocycles.where((m) => m.id == selectedId).firstOrNull;
    return GestureDetector(
      onTap: () => _openSheet(context),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(SGRadius.card),
          border: Border.all(color: p.border, width: 0.5),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                selected?.name ?? 'None',
                style: SGText.body(
                  14,
                  color: selected != null ? p.text : p.textFaint,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (selected != null) ...[
              const SizedBox(width: 8),
              Text(
                '${selected.numWeeks}w',
                style: SGText.mono(10, color: p.textFaint),
              ),
            ],
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, size: 16, color: p.textFaint),
          ],
        ),
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  final String label;
  final String sub;
  final bool selected;
  final SGPalette palette;
  final VoidCallback onTap;

  const _OptionTile({
    required this.label,
    required this.sub,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: SGMotion.of(context, SGMotion.quick),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? p.accent.withValues(alpha: 0.10) : p.chipBg,
          borderRadius: BorderRadius.circular(SGRadius.card),
          border: Border.all(
            color: selected
                ? p.accent.withValues(alpha: 0.35)
                : Colors.transparent,
            width: selected ? 1.5 : 0,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: SGText.body(
                      14,
                      color: p.text,
                      weight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(sub, style: SGText.mono(10, color: p.textFaint)),
                ],
              ),
            ),
            if (selected) Icon(SGIcons.check, size: 16, color: p.accent),
          ],
        ),
      ),
    );
  }
}
