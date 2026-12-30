import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:strength_guru_core/sync/deload.dart';
import 'package:strength_guru_core/sync/protocol.dart';

import '../db/database.dart';
import '../db/queries.dart';
import '../providers.dart';
import '../services/fatigue_guidance.dart';
import '../services/weekly_interpretation.dart';
import '../services/weekly_review.dart';
import '../theme/groups.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_forms.dart';
import '../theme/sg_list.dart';
import '../theme/sg_motion.dart';
import '../theme/tokens.dart';
import '../widgets/ai_alerts.dart';
import '../widgets/week_chart.dart';
import '../widgets/week_target_editor.dart';
import '../widgets/weekly_volume_bars.dart';
import 'exercise_progress_screen.dart';

class WeeklyReviewScreen extends ConsumerStatefulWidget {
  const WeeklyReviewScreen({super.key, required this.meso, this.initialWeek});

  final int? initialWeek;

  final Mesocycle meso;

  @override
  ConsumerState<WeeklyReviewScreen> createState() => _WeeklyReviewScreenState();
}

class _WeeklyReviewScreenState extends ConsumerState<WeeklyReviewScreen> {
  late int _week;
  bool _saving = false;
  final _volumeGrowth = SGCue();

  @override
  void initState() {
    super.initState();
    final meso = widget.meso;
    final start = meso.startDate;
    final now = DateTime.now();
    final days = DateTime.utc(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime.utc(start.year, start.month, start.day)).inDays;
    _week = (widget.initialWeek ?? (days ~/ 7 - 1))
        .clamp(0, meso.numWeeks - 1)
        .toInt();
  }

  Future<void> _save(
    WeeklyReview review,
    ReviewRecommendation recommendation,
    String decision,
    List<int> reps,
    List<int> rir,
  ) async {
    setState(() => _saving = true);
    try {
      final target = recommendation.target;
      final payload = <String, dynamic>{
        'mesoId': widget.meso.id,
        'weekIdx': _week,
        'slotId': recommendation.slotId,
        'decision': decision,
        'expectedReps': target?.reps.join(','),
        'expectedRir': target?.rir.join(','),
        'reps': reps,
        'rir': rir,
      };
      await _command(review, 'saveWeeklyReview', payload);
      if (!mounted) return;
      ref.invalidate(weekTargetsProvider(WeekKey(widget.meso.id, _week + 1)));
      ref.invalidate(weeklyReviewProvider);
    } catch (error) {
      if (decision == 'Edited') rethrow;
      if (!mounted) return;
      final message = error is ProtocolException
          ? error.message
          : 'Could not save the review. Try again when connected.';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _command(
    WeeklyReview review,
    String type,
    Map<String, dynamic> decision,
  ) async {
    final db = ref.read(dbProvider);
    final payload = {...decision, 'deletedWeeks': review.deletedWeeks};
    if (db.hasDispatcher) {
      await db.dispatch<void>(type, payload);
    } else {
      await executeCommand(db, type, payload);
    }
  }

  Future<void> _changeBlock(Future<void> Function() change) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      await change();
    } catch (error) {
      final message = error is ProtocolException
          ? error.message
          : 'Could not save the change. Try again when connected.';
      messenger.showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) {
        ref.invalidate(weekTargetsProvider(WeekKey(widget.meso.id, _week + 1)));
        ref.invalidate(weeklyReviewProvider);
        setState(() => _saving = false);
      }
    }
  }

  WeekKey get _weekKey => WeekKey(widget.meso.id, _week);

  Future<void> _interpret(WeeklyReview review) async {
    final week = _week;
    final alerts = ref.read(aiAlertsProvider);
    final meso = widget.meso;
    bool watching() =>
        mounted && _week == week && (ModalRoute.of(context)?.isCurrent ?? true);
    void announce(String message, String action) {
      if (alerts.isClosed) return;
      alerts.add((
        message: message,
        action: action,
        page: (_) => WeeklyReviewScreen(meso: meso, initialWeek: week),
      ));
    }

    try {
      await ref
          .read(weeklyInterpretationProvider.notifier)
          .request(
            _weekKey,
            [
              '${review.sets} completed sets and ${review.plannedSets} planned sets across ${review.sessions} logged sessions.',
              for (final item in review.byGroup.entries)
                '${item.key.label}: ${item.value.completed} completed of ${item.value.planned} planned sets.',
              for (final item in review.recommendations.take(12))
                '${item.name}: ${item.signal.label}. ${item.reason}',
            ].join('\n'),
          );
      if (!watching()) {
        announce('Week ${week + 1} interpretation ready', 'Review');
      }
    } catch (error) {
      if (!watching()) {
        announce('Week ${week + 1} interpretation failed', 'View');
        return;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is ProtocolException && error.code == 'ai_busy'
                ? error.message
                : 'AI interpretation is unavailable. Try again later.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final meso =
        ref
            .watch(allMesosProvider)
            .value
            ?.where((meso) => meso.id == widget.meso.id)
            .firstOrNull ??
        widget.meso;
    final interpretations = ref.watch(weeklyInterpretationProvider);
    final palette = pal(context);
    final canPop = Navigator.canPop(context);
    final deloadWeeks = meso.deloadWeeks.split(',').map(int.tryParse).nonNulls;
    final isDeload = deloadWeeks.contains(_week);
    return Scaffold(
      appBar: canPop ? sgAppBar(context, 'Weekly training review') : null,
      body: SafeArea(
        top: false,
        bottom: canPop,
        child: FutureBuilder<WeeklyReview>(
          future: ref.watch(weeklyReviewProvider((meso, _week)).future),
          builder: (context, snapshot) {
            final review = snapshot.data;
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              children: [
                Text(
                  'PROGRESS / ${meso.name.toUpperCase()}',
                  style: SGText.mono(12, color: palette.textDim, ls: 0.8),
                ),
                const SizedBox(height: 10),
                Text(
                  isDeload ? 'Deload week' : 'Weekly volume',
                  style: SGText.display(31, color: palette.text),
                ),
                const SizedBox(height: 24),
                _WeekSelector(
                  week: _week,
                  numWeeks: meso.numWeeks,
                  deloadWeeks: deloadWeeks.toSet(),
                  onWeekChanged: _saving ? null : _selectWeek,
                ),
                const SizedBox(height: 16),
                if (snapshot.connectionState == ConnectionState.waiting)
                  const LinearProgressIndicator()
                else if (snapshot.hasError)
                  SGButton.soft(
                    label: 'Could not load the review. Retry',
                    onTap: () =>
                        ref.invalidate(weeklyReviewProvider((meso, _week))),
                  )
                else if (review != null) ...[
                  _volumeSummary(review),
                  _workingSetsHeading(),
                  if (review.byGroup.isEmpty)
                    const SGListMessage('No working sets planned or logged.')
                  else
                    WeeklyVolumeBars(review: review, growth: _volumeGrowth),
                  _sectionHeading('Training signals'),
                  Text(
                    review.sessions == 1
                        ? '1 logged session'
                        : '${review.sessions} logged sessions',
                    style: SGText.body(13, color: palette.textDim),
                  ),
                  const SizedBox(height: 10),
                  if (review.sets > 0) ..._effortChoice(review),
                  if (review.guidance.accepted ||
                      review.guidance.reason != null)
                    _deloadCard(review),
                  if (review.sets == 0)
                    const SGListMessage(
                      'Log completed sets to start a weekly review.',
                    )
                  else if (review.recommendations.isEmpty &&
                      review.feedback.isEmpty &&
                      review.guidance.reason == null &&
                      !review.guidance.accepted)
                    const SGListMessage(
                      'There are no recommendations for the sets logged this week.',
                    ),
                  for (final recommendation in review.recommendations)
                    _recommendationCard(review, recommendation),
                  for (final feedback in review.feedback.values)
                    SGListItem(
                      title: feedback,
                      trailing: const Icon(Icons.history),
                    ),
                  if (review.sets > 0) ...[
                    const SizedBox(height: 12),
                    SGButton.soft(
                      label: interpretations.waiting == _weekKey
                          ? 'Getting interpretation…'
                          : 'Send review summary for AI interpretation',
                      onTap: interpretations.waiting != null
                          ? null
                          : () => _interpret(review),
                    ),
                  ],
                  if (interpretations.answers[_weekKey]
                      case final interpretation?)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(interpretation),
                    ),
                ],
                const SizedBox(height: 12),
                SGListItem(
                  title: 'Plan report',
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => BlockReportScreen(meso: meso),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  void _selectWeek(int week) {
    if (week == _week) return;
    setState(() => _week = week);
  }

  Widget _volumeSummary(WeeklyReview review) {
    final remaining = (review.plannedSets - review.sets).clamp(
      0,
      review.plannedSets,
    );
    return _ReportMetrics(
      metrics: [
        (label: 'Completed', value: '${review.sets} of ${review.plannedSets}'),
        (label: 'Remaining', value: '$remaining'),
      ],
    );
  }

  Widget _workingSetsHeading() => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 2),
    child: _RulesHeading(
      title: 'Working sets',
      sheetTitle: 'How sets count',
      rules: _weeklyRules,
    ),
  );

  Widget _sectionHeading(String title) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 10),
    child: Text(title, style: SGText.display(18, color: pal(context).text)),
  );

  List<Widget> _effortChoice(WeeklyReview review) => [
    Text(
      'How did week ${_week + 1} feel? Optional.',
      style: SGText.body(14, color: pal(context).text),
    ),
    const SizedBox(height: 8),
    SGChoiceRow<WeekEffort?>(
      options: const [
        (WeekEffort.easier, 'Easier', 'than planned'),
        (WeekEffort.asPlanned, 'As planned', 'effort'),
        (WeekEffort.harder, 'Harder', 'than planned'),
      ],
      value: review.guidance.effort,
      onChanged: (value) {
        if (_saving) return;
        _changeBlock(
          () => ref
              .read(dbProvider)
              .rateWeek(
                widget.meso.id,
                _week,
                value == review.guidance.effort ? '' : value!.stored,
                expectedState: review.weekState!,
              ),
        );
      },
    ),
    const SizedBox(height: 10),
  ];

  Widget _deloadCard(WeeklyReview review) {
    final guidance = review.guidance;
    final palette = pal(context);
    final dim = SGText.body(14, color: palette.textDim);
    final next = _week + 1;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SGPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text(
              guidance.accepted
                  ? 'Week ${next + 1} is now a deload'
                  : 'Training load is building up',
              style: SGText.display(16, color: palette.text),
            ),
            if (guidance.reason case final reason?) Text(reason, style: dim),
            if (guidance.note case final note?)
              Text('$note No change is proposed.', style: dim),
            if (guidance.changes.isNotEmpty && !guidance.accepted)
              Text(
                'Proposed: make week ${next + 1} a deload. Other planned '
                'deloads stay where they are.',
                style: dim,
              ),
            for (final change in guidance.changes) ...[
              Text(
                review.slotNames[change.slotId] ?? 'Exercise',
                style: SGText.body(14, color: palette.text),
              ),
              Text(
                '${change.expectedReps.length} → ${change.reps.length} sets'
                ' · RIR ${change.expectedRir.join('/')} → ${change.rir.join('/')}',
                style: dim,
              ),
            ],
            if (guidance.accepted)
              SGButton.soft(
                label: 'Undo deload',
                onTap: _saving
                    ? null
                    : () => _changeBlock(
                        () => _command(review, 'undoDeload', {
                          'mesoId': widget.meso.id,
                          'weekIdx': next,
                        }),
                      ),
              )
            else if (guidance.changes.isNotEmpty)
              SGButton.solid(
                label: 'Accept deload',
                color: palette.accent,
                onTap: _saving
                    ? null
                    : () => _changeBlock(
                        () => _command(
                          review,
                          'acceptDeload',
                          deloadPayload(widget.meso.id, next, guidance.changes),
                        ),
                      ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _recommendationCard(WeeklyReview review, ReviewRecommendation item) {
    final target = item.target;
    final palette = pal(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SGPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Row(
              spacing: 8,
              children: [
                SGGroupDot(item.group),
                Expanded(
                  child: Text(
                    item.name,
                    style: SGText.display(16, color: palette.text),
                  ),
                ),
              ],
            ),
            Text(
              item.signal.label,
              style: SGText.body(14, color: palette.text),
            ),
            Text(item.reason, style: SGText.body(14, color: palette.textDim)),
            if (target != null)
              Text(
                'Week ${_week + 2} reps ${target.reps.join('/')} → ${item.reps.join('/')}'
                ' · RIR ${target.rir.join('/')} → ${item.rir.join('/')}',
              ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (target != null)
                  SGButton.solid(
                    label: 'Accept',
                    color: palette.accent,
                    onTap: _saving
                        ? null
                        : () => _save(
                            review,
                            item,
                            'Accepted',
                            item.reps,
                            item.rir,
                          ),
                  ),
                if (item.canEdit)
                  SGButton.soft(
                    label: 'Edit',
                    onTap: _saving ? null : () => _edit(review, item),
                  ),
                SGButton.ghost(
                  label: 'Dismiss',
                  onTap: _saving
                      ? null
                      : () => _save(review, item, 'Dismissed', [], []),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _edit(WeeklyReview review, ReviewRecommendation item) async {
    await showSGSheet<void>(
      context,
      child: WeekTargetEditor.fixedSets(
        exerciseName: item.name,
        group: item.group,
        weekIdx: _week + 1,
        reps: item.reps,
        rir: item.rir,
        onSave: (reps, rir, _) => _save(review, item, 'Edited', reps, rir),
      ),
    );
  }
}

const _weeklyRules = [
  (
    'Working sets',
    'Each completed working set counts once toward its primary muscle group. '
        'Extra and unscheduled sets count. Drafts do not.',
  ),
  (
    'Planned sets',
    'Each scheduled exercise counts its rep targets for the week, or three '
        'sets without a target.',
  ),
  ('Remaining', 'Planned minus completed sets, never below zero.'),
  ('Logged sessions', 'Days of this week with at least one completed set.'),
  (
    'Compound lifts',
    'A bench press counts for chest. Secondary muscle groups receive no additional sets.',
  ),
  ('Custom exercises', 'Unassigned exercises appear under Other.'),
  ('Warmups', 'Leave warmups unlogged to exclude them from working sets.'),
  (
    'Deload weeks',
    'Completed sets are compared with the prescription for the selected week.',
  ),
  (
    'Training signals',
    'At least two sets in a week are compared by estimated 1RM up to 12 reps, '
        'or by reps without load. RIR is left out when any compared set lacks '
        'it. Fatigue: down more than 3% with two missed '
        'targets at 0–1 RIR. Plateau: within 2% for three weeks. Progression: '
        'every target met with more RIR than planned. Deload weeks are skipped.',
  ),
  (
    'Deload proposal',
    'Two exercises, or one in a week you rated harder than planned, falling in '
        'each of the last two weeks and by more than 3% overall. Accepting keeps '
        'about 60% of next week\'s sets (at least one) and adds up to 2 RIR, to '
        'a maximum of 4. This is training load guidance, not medical advice.',
  ),
];

const _blockRules = [
  (
    'Sessions',
    'Scheduled days with at least one completed set, out of all scheduled days '
        'in the plan. Rest days and unscheduled days are excluded.',
  ),
  (
    'Adherence',
    'Completed sessions divided by sessions due. A session is due once its '
        'date has passed or it has a completed set.',
  ),
  (
    'Working sets',
    'Completed sets, including extras and unscheduled days. Drafts are excluded.',
  ),
  (
    'Reps and RIR',
    'Actual and target averages use the same sets: those with both a logged '
        'value and a target for that set number. Missing values are left out, '
        'not counted as zero.',
  ),
  (
    'Estimated 1RM, load and reps',
    'The best completed set of each week. Estimated 1RM is load × '
        '(1 + (reps + RIR) ÷ 30) and needs a positive load and reps. A '
        'missing RIR counts as 0. Load is the heaviest logged load.',
  ),
  (
    'Records across plans',
    'The best value for the same exercise in each plan. Equal values share '
        'the record.',
  ),
  ('Deload weeks', 'Marked D. Their sets count like any other week.'),
];

class _RulesHeading extends StatelessWidget {
  const _RulesHeading({
    required this.title,
    required this.sheetTitle,
    required this.rules,
  });

  final String title;
  final String sheetTitle;
  final List<(String, String)> rules;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Row(
      children: [
        Expanded(
          child: Text(title, style: SGText.display(18, color: p.text)),
        ),
        SGButton.ghost(
          label: 'Counting rules',
          color: p.accent,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
          onTap: () => _showRules(context),
        ),
      ],
    );
  }

  void _showRules(BuildContext context) {
    showSGSheet<void>(
      context,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          Text(sheetTitle, style: SGText.display(24, color: pal(context).text)),
          for (final (title, rule) in rules)
            SGListItem(title: title, subtitle: rule),
        ],
      ),
    );
  }
}

class _WeekSelector extends StatelessWidget {
  const _WeekSelector({
    required this.week,
    required this.numWeeks,
    required this.deloadWeeks,
    required this.onWeekChanged,
  });

  final int week;
  final int numWeeks;
  final Set<int> deloadWeeks;
  final ValueChanged<int>? onWeekChanged;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    const radius = BorderRadius.all(Radius.circular(SGRadius.btn));
    return Material(
      color: p.surface,
      borderRadius: radius,
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final targetWidth = MediaQuery.textScalerOf(
              context,
            ).scale(46).clamp(46.0, double.infinity);
            final columns = (constraints.maxWidth / targetWidth).floor().clamp(
              1,
              numWeeks,
            );
            return Wrap(
              runSpacing: 3,
              children: [
                for (var i = 0; i < numWeeks; i++)
                  SizedBox(
                    width: constraints.maxWidth / columns,
                    child: _WeekCell(
                      label: '${i + 1}${deloadWeeks.contains(i) ? ' D' : ''}',
                      semanticLabel:
                          'Week ${i + 1}${deloadWeeks.contains(i) ? ', deload' : ''}',
                      selected: i == week,
                      onTap: onWeekChanged == null
                          ? null
                          : () => onWeekChanged!(i),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _WeekCell extends StatelessWidget {
  const _WeekCell({
    required this.label,
    required this.semanticLabel,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String semanticLabel;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    label: semanticLabel,
    selected: selected,
    button: true,
    excludeSemantics: true,
    onTap: onTap,
    child: TweenAnimationBuilder<double>(
      key: ValueKey(MediaQuery.disableAnimationsOf(context)),
      tween: Tween(end: selected ? 1 : 0),
      duration: SGMotion.of(context, SGMotion.quick),
      curve: SGMotion.curve,
      builder: (context, selection, _) => _face(context, selection),
    ),
  );

  Widget _face(BuildContext context, double selection) {
    final p = pal(context);
    const radius = BorderRadius.all(Radius.circular(SGRadius.btn));
    return Material(
      color: Color.lerp(p.text.withValues(alpha: 0), p.text, selection),
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Center(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: SGText.body(
                14,
                color: Color.lerp(p.textDim, p.bg, selection),
                weight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ReportMetrics extends StatelessWidget {
  const _ReportMetrics({required this.metrics});

  final List<({String label, String value})> metrics;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        for (final metric in metrics)
          Expanded(
            child: SGPanel(
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(
                      metric.label,
                      style: SGText.body(13, color: p.textDim),
                    ),
                    Text(
                      metric.value,
                      style: SGText.display(25, color: p.text),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class BlockReportScreen extends ConsumerStatefulWidget {
  const BlockReportScreen({super.key, required this.meso});

  final Mesocycle meso;

  @override
  ConsumerState<BlockReportScreen> createState() => _BlockReportScreenState();
}

class _BlockReportScreenState extends ConsumerState<BlockReportScreen> {
  final _setsGrowth = SGCue();

  @override
  Widget build(BuildContext context) {
    final meso = widget.meso;
    final p = pal(context);
    final dateFormat = DateFormat('d MMM');
    final start = meso.startDate;
    final end = DateTime(
      start.year,
      start.month,
      start.day + meso.numWeeks * 7 - 1,
    );
    final deloadWeeks = meso.deloadWeeks
        .split(',')
        .map(int.tryParse)
        .nonNulls
        .toSet();
    final now = DateTime.now();
    final inProgress =
        DateTime(now.year, now.month, now.day).compareTo(end) <= 0;
    return Scaffold(
      appBar: sgAppBar(context, 'Plan report'),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: LayoutBuilder(
            builder: (context, constraints) => Consumer(
              builder: (context, ref, _) {
                final report = ref.watch(planWeeksProvider(meso));
                final weeks = report.value;
                final (:scheduled, :completed, :due) = blockAdherence(
                  meso,
                  weeks ?? const [],
                  now,
                );
                final sets =
                    weeks?.expand((w) => w.loggedSets).toList() ??
                    <ReportSet>[];
                final wide = constraints.maxWidth >= 820;
                final summary = ListView(
                  primary: false,
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
                  children: [
                    Text(
                      'PLAN REPORT / ${dateFormat.format(start).toUpperCase()} – ${dateFormat.format(end).toUpperCase()}',
                      style: SGText.mono(12, color: p.textDim, ls: 0.8),
                    ),
                    const SizedBox(height: 10),
                    Text(meso.name, style: SGText.display(31, color: p.text)),
                    const SizedBox(height: 24),
                    if (weeks == null && report.isLoading)
                      const LinearProgressIndicator()
                    else if (report.hasError)
                      SGButton.soft(
                        label: 'Could not load the report. Retry',
                        onTap: () => ref.invalidate(planWeeksProvider(meso)),
                      )
                    else if (weeks != null && weeks.isNotEmpty) ...[
                      _ReportMetrics(
                        metrics: [
                          (
                            label: 'Sessions',
                            value: '$completed of $scheduled',
                          ),
                          (
                            label: 'Adherence',
                            value: due == 0
                                ? '—'
                                : '${(completed * 100 / due).round()}%',
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Adherence: $completed completed of $due sessions due so far. '
                        'Rest days and upcoming sessions are excluded.',
                        style: SGText.body(13, color: p.textDim),
                      ),
                      const SizedBox(height: 16),
                      WeekChart(
                        title: 'Working sets · ${sets.length} total',
                        values: [for (final w in weeks) w.sets.toDouble()],
                        growth: _setsGrowth,
                        deloadWeeks: deloadWeeks,
                      ),
                      const SizedBox(height: 20),
                      const _RulesHeading(
                        title: 'Actual vs target',
                        sheetTitle: 'How the report counts',
                        rules: _blockRules,
                      ),
                      const SizedBox(height: 10),
                      SGListItem(
                        title: 'Reps per set',
                        trailing: Text(
                          _comparison(
                            sets,
                            (s) => s.entry.reps,
                            (s) => s.targetReps,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SGListItem(
                        title: 'Average RIR',
                        trailing: Text(
                          _comparison(
                            sets,
                            (s) => s.entry.rir,
                            (s) => s.targetRir,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Averages use completed sets with both a logged value and a target. '
                        '${_missingEffort(sets)}',
                        style: SGText.body(13, color: p.textDim),
                      ),
                      if (!wide) ...[
                        const SizedBox(height: 16),
                        SGListItem(
                          title: 'Exercise trends',
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => Scaffold(
                                appBar: sgAppBar(context, 'Exercise trends'),
                                body: ExerciseList(plan: meso),
                              ),
                            ),
                          ),
                        ),
                      ],
                      if (inProgress) ...[
                        const SizedBox(height: 16),
                        const SGListItem(
                          title: 'Report in progress',
                          subtitle: 'Totals reflect the sets logged so far.',
                        ),
                      ],
                    ],
                  ],
                );
                if (!wide || weeks == null || weeks.isEmpty) return summary;
                return Row(
                  children: [
                    Expanded(child: summary),
                    VerticalDivider(width: 1, color: p.border),
                    Expanded(child: ExerciseList(plan: meso)),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

String _comparison(
  List<ReportSet> sets,
  int? Function(ReportSet) actual,
  int? Function(ReportSet) target,
) {
  var count = 0, logged = 0, planned = 0;
  for (final set in sets) {
    final a = actual(set), t = target(set);
    if (a == null || t == null) continue;
    count++;
    logged += a;
    planned += t;
  }
  return count == 0
      ? '— / —'
      : '${(logged / count).toStringAsFixed(1)} / ${(planned / count).toStringAsFixed(1)}';
}

String _missingEffort(List<ReportSet> sets) {
  String lacking(int count, String value) =>
      '$count ${count == 1 ? 'has' : 'have'} no $value';
  final reps = sets.where((s) => s.entry.reps == null).length;
  final rir = sets.where((s) => s.entry.rir == null).length;
  return 'Of ${sets.length} completed sets, ${lacking(reps, 'reps')} and '
      '${lacking(rir, 'RIR')}.';
}

extension on ReviewSignal {
  String get label => switch (this) {
    ReviewSignal.fatigue => 'Possible fatigue',
    ReviewSignal.plateau => 'Possible plateau',
    ReviewSignal.progression => 'Ready to progress',
  };
}
