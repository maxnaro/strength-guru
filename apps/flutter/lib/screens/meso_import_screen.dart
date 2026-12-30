import 'package:flutter/material.dart';
import 'package:strength_guru/widgets/system_text_field.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:string_similarity/string_similarity.dart';

import '../db/queries.dart';
import '../models/meso_import_data.dart';
import '../models/plan_advisory.dart';
import '../providers.dart';
import '../services/llm_service.dart';
import '../theme/groups.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_motion.dart';
import '../theme/tokens.dart';
import '../widgets/exercise_picker.dart';
import '../widgets/import_week_edit_sheet.dart';
import '../widgets/plan_revision_dialog.dart';
import '../widgets/timeline_cell.dart';
import '../widgets/brand_mark.dart';

enum _Phase { loading, error, review, importing }

class MesoImportScreen extends ConsumerStatefulWidget {
  final String? csvContent;
  final Future<MesoImportData> Function(JobView view)? dataProducer;
  final Future<MesoImportData> Function(
    MesoImportData currentData,
    List<PlanAdvisory> advisories,
    JobView view,
  )?
  fixProducer;
  final String? workflow;

  const MesoImportScreen({
    super.key,
    this.csvContent,
    this.dataProducer,
    this.fixProducer,
    this.workflow,
  }) : assert(
         (csvContent != null ? 1 : 0) +
                 (dataProducer != null ? 1 : 0) +
                 (workflow != null ? 1 : 0) ==
             1,
         'Provide exactly one of csvContent, dataProducer or workflow',
       );

  @override
  ConsumerState<MesoImportScreen> createState() => _MesoImportScreenState();
}

class _MesoImportScreenState extends ConsumerState<MesoImportScreen> {
  _Phase _phase = _Phase.loading;
  MesoImportData? _data;
  String? _errorMessage;
  String? _rawLlmResponse;
  String _loadingLabel = 'Interpreting plan…';
  String _reasoning = '';
  bool _saveFailed = false;
  JobView? _view;
  bool _needsRestart = false;
  final _nameController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _view?.close();
    _nameController.dispose();
    super.dispose();
  }

  JobView _openView(String action) {
    _view?.close();
    return _view = JobView(
      onProgress: (done, total) {
        if (mounted) {
          setState(() => _loadingLabel = '$action day $done/$total…');
        }
      },
      onReasoning: (delta) {
        if (mounted) setState(() => _reasoning += delta);
      },
    );
  }

  void _leave() => Navigator.of(context).popUntil((route) => route.isFirst);

  String get _action => widget.csvContent != null
      ? 'Importing'
      : widget.workflow != null
      ? 'Resuming'
      : 'Generating';

  Future<void> _load() async {
    final workflow = widget.workflow;
    if (workflow != null) {
      final llm = ref.read(llmServiceProvider);
      try {
        final saved = await llm.savedRevision(workflow);
        if (!mounted) return;
        if (saved != null) {
          await _handleData(saved.original);
          if (mounted) await _reviseWithAi(saved: saved, workflow: workflow);
          return;
        }
      } catch (error) {
        _showError(error);
        return;
      }
    }
    await _run((view) => _produce(view));
  }

  Future<MesoImportData> _produce(JobView view) {
    final llm = ref.read(llmServiceProvider);
    if (widget.workflow case final workflow?) {
      return llm.resumeWorkflow(workflow, view);
    }
    if (widget.dataProducer case final producer?) return producer(view);
    return llm.interpretPlan(_cleanedCsv(widget.csvContent!), view: view);
  }

  String _cleanedCsv(String content) => content
      .split('\n')
      .map((line) => line.trim())
      .where(
        (line) => line.isNotEmpty && line.replaceAll(',', '').trim().isNotEmpty,
      )
      .map((line) => line.replaceAll('~', '').replaceAll('approx', ''))
      .join('\n');

  Future<void> _retry() {
    final workflow = _view?.workflow;
    final restart = _needsRestart;
    return _run(
      (view) => workflow == null
          ? _produce(view)
          : ref
                .read(llmServiceProvider)
                .retryWorkflow(workflow, view, restart: restart),
    );
  }

  Future<void> _run(Future<MesoImportData> Function(JobView) produce) async {
    setState(() {
      _phase = _Phase.loading;
      _errorMessage = null;
      _rawLlmResponse = null;
      _needsRestart = false;
      _loadingLabel = widget.csvContent != null
          ? 'Importing CSV…'
          : '$_action plan…';
      _reasoning = '';
    });
    final view = _openView(_action);
    try {
      await _handleData(
        await produce(view),
        emptyMessage: widget.csvContent != null
            ? 'No training days could be parsed from the CSV. Check the format and try again.'
            : 'No training days were generated. Refine your description and try again.',
      );
    } catch (error) {
      _showError(error);
    }
  }

  void _showError(Object error) {
    if (!mounted) return;
    setState(() {
      _errorMessage = error is LlmException ? error.message : '$error';
      _rawLlmResponse = error is LlmException ? error.rawResponse : null;
      _needsRestart = error is LlmException;
      _phase = _Phase.error;
    });
  }

  Future<void> _handleData(
    MesoImportData data, {
    String emptyMessage =
        'No training days could be parsed. Check the format and try again.',
  }) async {
    if (data.days.isEmpty) {
      if (mounted) {
        setState(() {
          _errorMessage = emptyMessage;
          _needsRestart = true;
          _phase = _Phase.error;
        });
      }
      return;
    }
    data.fillRestDays();
    await _matchExercises(data);
    if (mounted) {
      _nameController.text = data.name;
      setState(() {
        _data = data;
        _phase = _Phase.review;
      });
    }
  }

  Future<void> _onFixRequested() async {
    final data = _data;
    if (data == null) return;
    final nameWasEdited = _nameController.text != data.name;
    if (nameWasEdited) data.name = _nameController.text;
    data.numberDaysInOrder();
    final view = _openView('Fixing');

    setState(() {
      _phase = _Phase.loading;
      _loadingLabel = 'Fixing plan with AI…';
      _reasoning = '';
    });

    try {
      final newData = widget.fixProducer != null
          ? await widget.fixProducer!(data, data.advisories, view)
          : await () async {
              final db = ref.read(dbProvider);
              final exercises = await db.allExercises();
              final lib = exercises
                  .map((e) => (name: e.name, group: e.group))
                  .toList();
              return ref
                  .read(llmServiceProvider)
                  .fixPlanAdvisories(
                    data,
                    data.advisories,
                    apiUrl: LlmService.defaultUrl,
                    exerciseLibrary: lib,
                    view: view,
                  );
            }();

      newData.fillRestDays();
      await _matchExercises(newData);

      if (mounted) {
        setState(() {
          _data = newData;
          if (!nameWasEdited) _nameController.text = newData.name;
          _phase = _Phase.review;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _phase = _Phase.review);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Fix failed: $e')));
      }
    }
  }

  Future<void> _reviseWithAi({SavedRevision? saved, String? workflow}) async {
    final data = _data!;
    final llm = ref.read(llmServiceProvider);
    final db = ref.read(dbProvider);
    final original = MesoImportData.fromJson({
      ...data.toJson(),
      'name': _nameController.text.trim(),
      'skippedDayLabels': data.skippedDayLabels,
    });
    original.numberDaysInOrder();
    original.advisories.addAll(data.advisories);

    final requests = [...?saved?.requests];
    var view = JobView();
    Future<MesoImportData> finish(
      Future<MesoImportData> job,
      String request,
    ) async {
      final proposal = await job;
      if (mounted) await _matchExercises(proposal);
      requests.add(request);
      return proposal;
    }

    Future<MesoImportData> propose(
      MesoImportData current,
      String request,
    ) async {
      final previous = view.workflow;
      view.close();
      view = JobView();
      final job = view;
      final exercises = await db.allExercises();
      return finish(
        llm.fixPlanAdvisories(
          current,
          const [],
          apiUrl: LlmService.defaultUrl,
          revisionRequest: request,
          revisedDraft: data,
          revision: (
            original: original,
            requests: [...requests],
            proposal: identical(current, original) ? null : current,
            request: request,
          ),
          replaces: previous,
          exerciseLibrary: [
            for (final exercise in exercises)
              (name: exercise.name, group: exercise.group),
          ],
          view: job,
        ),
        request,
      );
    }

    final pending = workflow == null
        ? null
        : finish(llm.resumeWorkflow(workflow, view), saved!.request);
    pending?.ignore();
    final revised = await showDialog<MesoImportData>(
      context: context,
      animationStyle: SGMotion.dialog(context),
      barrierDismissible: false,
      builder: (_) => PlanRevisionDialog(
        original: original,
        saved: saved,
        pending: pending,
        propose: propose,
        accept: (proposal) => llm.acceptRevision(data, proposal),
        onBackground: llm.runsInBackground
            ? () {
                view.close();
                _leave();
              }
            : null,
      ),
    );
    final left = view.closed;
    view.close();
    if (left) return;
    if (view.workflow case final id?) await llm.discardWorkflow(id);
    if (!mounted || revised == null) return;
    revised.fillRestDays();
    _nameController.text = revised.name;
    setState(() => _data = revised);
  }

  Future<void> _matchExercises(MesoImportData data) async {
    final db = ref.read(dbProvider);
    final existing = await db.allExercises();
    final existingNames = existing.map((e) => e.name).toList();

    if (existingNames.isEmpty) return;

    for (final day in data.days) {
      for (final ex in day.exercises) {
        final match = ex.name.bestMatch(existingNames);
        if ((match.bestMatch.rating ?? 0) > 0.75) {
          ex.name = match.bestMatch.target!;
          ex.isExistingInDb = true;
        } else {
          ex.isExistingInDb = false;
        }
      }
    }
  }

  Future<void> _import() async {
    final data = _data;
    if (data == null) return;
    data.name = _nameController.text.trim().isEmpty
        ? 'Imported plan'
        : _nameController.text.trim();
    data.numberDaysInOrder();

    _saveFailed = false;
    setState(() => _phase = _Phase.importing);
    try {
      final db = ref.read(dbProvider);
      data.separateRepeatedExercises();
      await db.importMesoFromPlan(data.asPrescribedEachWeek());
      if (mounted) {
        try {
          await ref.read(llmServiceProvider).completeImport(data);
        } catch (_) {}
      }
      ref.invalidate(activeMesoProvider);
      ref.invalidate(allMesosProvider);
      if (mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
        ref.read(tabIndexProvider.notifier).state = 1;
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString();
        _saveFailed = true;
        _phase = _Phase.error;
      });
    }
  }

  String get _title {
    if (widget.workflow != null) return 'Resume plan';
    return widget.csvContent != null ? 'Import plan' : 'Generate plan';
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Scaffold(
      appBar: sgAppBar(context, _title),
      body: switch (_phase) {
        _Phase.loading => _LoadingView(
          palette: p,
          label: _loadingLabel,
          reasoning: _reasoning,
          onLeave: ref.read(llmServiceProvider).runsInBackground
              ? _leave
              : null,
        ),
        _Phase.error => _ErrorView(
          title: _saveFailed
              ? 'Save failed'
              : widget.workflow != null
              ? 'Resumed plan failed'
              : widget.csvContent != null
              ? 'CSV import failed'
              : 'Plan generation failed',
          message: _errorMessage ?? 'Unknown error',
          rawResponse: _rawLlmResponse,
          palette: p,
          onRetry: _saveFailed ? _import : _retry,
        ),
        _Phase.importing => _LoadingView(
          palette: p,
          label: 'Saving reviewed plan…',
        ),
        _Phase.review => _ReviewView(
          data: _data!,
          nameController: _nameController,
          palette: p,
          onChanged: () => setState(() {}),
          onImport: _import,
          onFixRequested: _onFixRequested,
          onRevisionRequested: _reviseWithAi,
          fixProducer: widget.fixProducer,
          useExternalApi: true,
        ),
      },
    );
  }
}

class _LoadingView extends StatelessWidget {
  final SGPalette palette;
  final String label;
  final String reasoning;
  final VoidCallback? onLeave;

  const _LoadingView({
    required this.palette,
    this.label = 'Interpreting plan…',
    this.reasoning = '',
    this.onLeave,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const LoadingMark(height: 64),
            const SizedBox(height: 24),
            Text(label, style: SGText.display(20, color: palette.text)),
            const SizedBox(height: 8),
            Text(
              onLeave == null
                  ? 'Please stay on this screen until it finishes.'
                  : "You can leave. We'll tell you when it's ready.",
              textAlign: TextAlign.center,
              style: SGText.body(14, color: palette.textDim),
            ),
            if (reasoning.isNotEmpty) ...[
              const SizedBox(height: 24),
              _ReasoningBox(reasoning: reasoning, palette: palette),
            ],
            if (onLeave case final leave?) ...[
              const SizedBox(height: 24),
              SGButton.soft(label: 'Continue in background', onTap: leave),
            ],
          ],
        ),
      ),
    );
  }
}

class _ReasoningBox extends StatefulWidget {
  final String reasoning;
  final SGPalette palette;

  const _ReasoningBox({required this.reasoning, required this.palette});

  @override
  State<_ReasoningBox> createState() => _ReasoningBoxState();
}

class _ReasoningBoxState extends State<_ReasoningBox> {
  final _scrollController = ScrollController();

  @override
  void didUpdateWidget(_ReasoningBox old) {
    super.didUpdateWidget(old);
    if (widget.reasoning != old.reasoning) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
        }
      });
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        initiallyExpanded: true,
        collapsedIconColor: p.textFaint,
        iconColor: p.textFaint,
        tilePadding: EdgeInsets.zero,
        title: Text('Thinking', style: SGText.mono(10, color: p.textFaint)),
        children: [
          Container(
            height: 180,
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(SGRadius.card),
              border: Border.all(color: p.border, width: 0.5),
            ),
            child: Markdown(
              controller: _scrollController,
              data: widget.reasoning,
              padding: EdgeInsets.zero,
              styleSheet: MarkdownStyleSheet(
                p: SGText.body(12, color: p.textDim),
                code: SGText.mono(11, color: p.textDim),
                h1: SGText.display(14, color: p.text),
                h2: SGText.display(13, color: p.text),
                h3: SGText.body(12, color: p.text, weight: FontWeight.w600),
                listBullet: SGText.body(12, color: p.textDim),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  final String title;
  final String message;
  final String? rawResponse;
  final SGPalette palette;
  final VoidCallback onRetry;

  const _ErrorView({
    required this.title,
    required this.message,
    required this.rawResponse,
    required this.palette,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: IntrinsicHeight(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: SGText.display(20, color: palette.text)),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: palette.warn.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(SGRadius.card),
                      border: Border.all(
                        color: palette.warn.withValues(alpha: 0.3),
                        width: 0.5,
                      ),
                    ),
                    child: Text(
                      message,
                      style: SGText.mono(13, color: palette.text),
                    ),
                  ),
                  if (rawResponse != null) ...[
                    const SizedBox(height: 12),
                    const SGSectionLabel('Model output'),
                    const SizedBox(height: 4),
                    Container(
                      width: double.infinity,
                      constraints: const BoxConstraints(maxHeight: 200),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: palette.surface,
                        borderRadius: BorderRadius.circular(SGRadius.card),
                        border: Border.all(color: palette.border, width: 0.5),
                      ),
                      child: SingleChildScrollView(
                        child: Text(
                          rawResponse!,
                          style: SGText.mono(11, color: palette.textDim),
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  SGButton.solid(
                    label: 'Retry',
                    fullWidth: true,
                    onTap: onRetry,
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

class _ReviewView extends StatefulWidget {
  final MesoImportData data;
  final TextEditingController nameController;
  final SGPalette palette;
  final VoidCallback onChanged;
  final VoidCallback onImport;
  final Future<MesoImportData> Function(
    MesoImportData currentData,
    List<PlanAdvisory> advisories,
    JobView view,
  )?
  fixProducer;
  final bool useExternalApi;
  final VoidCallback onFixRequested;
  final VoidCallback onRevisionRequested;

  const _ReviewView({
    required this.data,
    required this.nameController,
    required this.palette,
    required this.onChanged,
    required this.onImport,
    this.fixProducer,
    required this.useExternalApi,
    required this.onFixRequested,
    required this.onRevisionRequested,
  });

  @override
  State<_ReviewView> createState() => _ReviewViewState();
}

class _ReviewViewState extends State<_ReviewView> {
  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final p = widget.palette;
    final onChanged = widget.onChanged;
    final onImport = widget.onImport;

    final newCount = data.days
        .expand((d) => d.exercises)
        .where((e) => !e.isExistingInDb)
        .length;
    final totalExercises = data.days.fold<int>(
      0,
      (count, day) => count + day.exercises.length,
    );
    final totalSets = data.days
        .expand((day) => day.exercises)
        .fold<int>(
          0,
          (count, exercise) => count + exercise.targetForWeek(0).reps.length,
        );

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: p.inputBg,
                  borderRadius: BorderRadius.circular(SGRadius.card),
                ),
                child: SystemTextField(
                  controller: widget.nameController,
                  style: SGText.display(20, color: p.text),
                  decoration: InputDecoration(
                    labelText: 'Plan name',
                    hintText: 'Plan name',
                    hintStyle: SGText.display(20, color: p.textFaint),
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                    fillColor: Colors.transparent,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  SGChip('${data.numWeeks} WEEKS', tone: ChipTone.neutral),
                  SGChip('${data.days.length} DAYS', tone: ChipTone.neutral),
                  if (newCount > 0)
                    SGChip('$newCount NEW EX', tone: ChipTone.warn),
                  if (data.skippedDayLabels.isNotEmpty)
                    SGChip(
                      '${data.skippedDayLabels.length} DAYS SKIPPED',
                      tone: ChipTone.warn,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '$totalExercises exercises · $totalSets sets in week 1',
                style: SGText.body(13, color: p.textDim),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (data.advisories.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: _AdvisoryCallout(
                      advisories: data.advisories,
                      palette: p,
                      onFixRequested:
                          widget.fixProducer != null || widget.useExternalApi
                          ? widget.onFixRequested
                          : null,
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: SGButton.soft(
                    label: 'Revise with AI',
                    leadingIcon: Icon(
                      Icons.auto_awesome,
                      size: 16,
                      color: p.text,
                    ),
                    fullWidth: true,
                    onTap: widget.onRevisionRequested,
                  ),
                ),
                _ImportTimelineView(
                  data: data,
                  palette: p,
                  onChanged: onChanged,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (data.days.length < 7)
                        SGButton.ghost(
                          label: 'Add Rest Day',
                          leadingIcon: Icon(
                            Icons.add,
                            color: p.accent,
                            size: 20,
                          ),
                          color: p.accent,
                          onTap: () {
                            data.days.add(
                              ImportDay(
                                dayIdx: data.days.length,
                                label: 'Rest Day',
                                exercises: [],
                              ),
                            );
                            onChanged();
                          },
                        ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          _LegendDot(color: p.success),
                          const SizedBox(width: 6),
                          Text(
                            'Existing exercise',
                            style: SGText.mono(10, color: p.textFaint),
                          ),
                          const SizedBox(width: 16),
                          _LegendDot(color: p.warn),
                          const SizedBox(width: 6),
                          Text(
                            'Will be created',
                            style: SGText.mono(10, color: p.textFaint),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            12,
            16,
            MediaQuery.of(context).padding.bottom + 20,
          ),
          child: SGButton.solid(
            label: 'Save reviewed plan',
            fullWidth: true,
            onTap: onImport,
          ),
        ),
      ],
    );
  }
}

const double _importNameWidth = 130;

class _ImportTimelineView extends StatelessWidget {
  final MesoImportData data;
  final SGPalette palette;
  final VoidCallback onChanged;

  const _ImportTimelineView({
    required this.data,
    required this.palette,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final brightness = Theme.of(context).brightness;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: SizedBox(
        width:
            _importNameWidth +
            data.numWeeks *
                (timelineCellWidth(context) + 2 * kTimelineCellMargin) +
            60,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const SizedBox(width: _importNameWidth),
                ...List.generate(
                  data.numWeeks,
                  (w) => Container(
                    width: timelineCellWidth(context),
                    margin: const EdgeInsets.symmetric(
                      horizontal: kTimelineCellMargin,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'W${w + 1}',
                      style: SGText.mono(11, color: p.textDim),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ReorderableListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              padding: EdgeInsets.zero,
              onReorderItem: (oldIdx, newIdx) {
                final d = data.days.removeAt(oldIdx);
                data.days.insert(newIdx, d);
                onChanged();
              },
              children: [
                for (int i = 0; i < data.days.length; i++)
                  _ImportDaySection(
                    key: ValueKey(data.days[i]),
                    day: data.days[i],
                    dayIndex: i,
                    numWeeks: data.numWeeks,
                    palette: p,
                    brightness: brightness,
                    onChanged: onChanged,
                    onDelete: () {
                      data.days.removeAt(i);
                      onChanged();
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ImportDaySection extends StatefulWidget {
  final ImportDay day;
  final int dayIndex;
  final int numWeeks;
  final SGPalette palette;
  final Brightness brightness;
  final VoidCallback onChanged;
  final VoidCallback onDelete;

  const _ImportDaySection({
    super.key,
    required this.day,
    required this.dayIndex,
    required this.numWeeks,
    required this.palette,
    required this.brightness,
    required this.onChanged,
    required this.onDelete,
  });

  @override
  State<_ImportDaySection> createState() => _ImportDaySectionState();
}

class _ImportDaySectionState extends State<_ImportDaySection> {
  late TextEditingController _labelController;
  bool _collapsed = false;

  @override
  void initState() {
    super.initState();
    _labelController = TextEditingController(text: widget.day.label);
  }

  @override
  void didUpdateWidget(_ImportDaySection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.day != widget.day) {
      _labelController.text = widget.day.label;
    }
  }

  @override
  void dispose() {
    _labelController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final group = widget.day.exercises.isEmpty
        ? MuscleGroup.rest
        : MuscleGroupX.fromString(widget.day.exercises.first.muscleGroup);
    final exCount = widget.day.exercises.length;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ReorderableDragStartListener(
                index: widget.dayIndex,
                child: Icon(Icons.drag_indicator, size: 16, color: p.textFaint),
              ),
              const SizedBox(width: 8),
              Container(
                width: 4,
                height: 16,
                decoration: BoxDecoration(
                  color: group.color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: p.inputBg,
                  borderRadius: BorderRadius.circular(SGRadius.card),
                ),
                child: SizedBox(
                  width: 110,
                  child: SystemTextField(
                    controller: _labelController,
                    onChanged: (val) => widget.day.label = val,
                    style: SGText.display(13, color: p.text),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                      isDense: true,
                      fillColor: Colors.transparent,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: _collapsed ? 'Expand day' : 'Collapse day',
                icon: Icon(
                  _collapsed ? Icons.expand_more : Icons.expand_less,
                  size: 16,
                  color: p.textFaint,
                ),
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _collapsed = !_collapsed),
              ),
              IconButton(
                tooltip: 'Delete day',
                icon: Icon(Icons.close, size: 14, color: p.textFaint),
                visualDensity: VisualDensity.compact,
                onPressed: widget.onDelete,
              ),
              if (_collapsed) ...[
                const SizedBox(width: 8),
                Text(
                  exCount == 0 ? 'Rest day' : '$exCount exercises',
                  style: SGText.mono(10, color: p.textFaint),
                ),
              ],
            ],
          ),
          if (!_collapsed) ...[
            const SizedBox(height: 2),
            ...widget.day.exercises.map(
              (ex) => _ImportTimelineRow(
                ex: ex,
                group: MuscleGroupX.fromString(ex.muscleGroup),
                numWeeks: widget.numWeeks,
                palette: p,
                brightness: widget.brightness,
                onChanged: widget.onChanged,
                onDelete: () {
                  widget.day.exercises.remove(ex);
                  widget.onChanged();
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ImportTimelineRow extends StatelessWidget {
  final ImportExercise ex;
  final MuscleGroup group;
  final int numWeeks;
  final SGPalette palette;
  final Brightness brightness;
  final VoidCallback onChanged;
  final VoidCallback onDelete;

  const _ImportTimelineRow({
    required this.ex,
    required this.group,
    required this.numWeeks,
    required this.palette,
    required this.brightness,
    required this.onChanged,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => showExercisePickerSheet(
              context,
              ExercisePicker(
                defaultGroup: group,
                onSelected: (picked) {
                  ex.name = picked.name;
                  ex.muscleGroup = picked.group;
                  ex.isExistingInDb = true;
                  onChanged();
                  Navigator.pop(context);
                },
              ),
            ),
            child: SizedBox(
              width: _importNameWidth,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: ex.isExistingInDb ? p.success : p.warn,
                    ),
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 112,
                    child: Text(
                      ex.name,
                      style: SGText.body(
                        12,
                        weight: FontWeight.w500,
                        color: p.text,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
          ...List.generate(numWeeks, (w) {
            final t = ex.targetForWeek(w);
            return TimelineCell(
              reps: t.reps,
              rir: t.rir,
              bgColor: group.tint(brightness).withValues(alpha: 0.5),
              borderColor: p.border,
              borderWidth: 0.5,
              palette: p,
              onTap: () => showSGSheet(
                context,
                isScrollControlled: true,
                maxHeightFraction: 0.9,
                child: ImportWeekEditSheet(
                  ex: ex,
                  weekIdx: w,
                  numWeeks: numWeeks,
                  group: group,
                  onChanged: onChanged,
                ),
              ),
            );
          }),
          IconButton(
            icon: Icon(Icons.delete_outline, size: 16, color: p.textFaint),
            visualDensity: VisualDensity.compact,
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  const _LegendDot({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
    );
  }
}

class _AdvisoryCallout extends StatefulWidget {
  final List<PlanAdvisory> advisories;
  final SGPalette palette;
  final VoidCallback? onFixRequested;

  const _AdvisoryCallout({
    required this.advisories,
    required this.palette,
    this.onFixRequested,
  });

  @override
  State<_AdvisoryCallout> createState() => _AdvisoryCalloutState();
}

class _AdvisoryCalloutState extends State<_AdvisoryCallout> {
  final _dismissed = <int>{};

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final visible = [
      for (var i = 0; i < widget.advisories.length; i++)
        if (!_dismissed.contains(i)) (i, widget.advisories[i]),
    ];

    if (visible.isEmpty) return const SizedBox.shrink();

    final hasWarn = visible.any((r) => r.$2.severity == AdvisorySeverity.warn);
    final headerColor = hasWarn ? p.warn : p.accent;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: headerColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(SGRadius.card),
        border: Border.all(
          color: headerColor.withValues(alpha: 0.3),
          width: 0.5,
        ),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.onFixRequested != null)
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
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
                    onTap: widget.onFixRequested,
                  ),
                ),
              ),
            Material(
              type: MaterialType.transparency,
              child: ExpansionTile(
                initiallyExpanded: visible.length <= 3,
                tilePadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 2,
                ),
                childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                title: Row(
                  children: [
                    Icon(
                      hasWarn
                          ? Icons.warning_amber_rounded
                          : Icons.info_outline,
                      color: p.text,
                      size: 16,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Plan advisories (${visible.length})',
                        style: SGText.body(
                          13,
                          color: p.text,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                children: visible.map((record) {
                  final (idx, a) = record;
                  final isWarn = a.severity == AdvisorySeverity.warn;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Icon(
                            isWarn
                                ? Icons.warning_amber_rounded
                                : Icons.info_outline,
                            size: 12,
                            color: p.text,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            a.message,
                            style: SGText.mono(12, color: p.textDim),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Dismiss advisory',
                          icon: Icon(Icons.close, size: 14, color: p.textFaint),
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.only(left: 8),
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          onPressed: () => setState(() => _dismissed.add(idx)),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
