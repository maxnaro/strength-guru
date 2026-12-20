import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:strength_guru_core/sync/protocol.dart';

import '../db/database.dart';
import '../providers.dart';
import '../services/api.dart';
import '../services/weekly_review.dart';
import '../theme/groups.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_list.dart';
import '../theme/tokens.dart';
import '../widgets/week_target_editor.dart';
import '../widgets/weekly_volume_bars.dart';

class WeeklyReviewScreen extends ConsumerStatefulWidget {
  const WeeklyReviewScreen({super.key, required this.meso, this.initialWeek});

  final int? initialWeek;

  final Mesocycle meso;

  @override
  ConsumerState<WeeklyReviewScreen> createState() => _WeeklyReviewScreenState();
}

class _WeeklyReviewScreenState extends ConsumerState<WeeklyReviewScreen> {
  late int _week;
  late Future<WeeklyReview> _review;
  bool _saving = false;
  bool _interpreting = false;
  String? _interpretation;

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
    _review = _load();
  }

  Future<WeeklyReview> _load() =>
      loadWeeklyReview(ref.read(dbProvider), widget.meso, _week);

  Future<void> _save(
    ReviewRecommendation recommendation,
    String decision,
    List<int> reps,
    List<int> rir,
  ) async {
    setState(() => _saving = true);
    try {
      final db = ref.read(dbProvider);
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
      if (db.hasDispatcher) {
        await db.dispatch<void>('saveWeeklyReview', payload);
      } else {
        await executeCommand(db, 'saveWeeklyReview', payload);
      }
      if (!mounted) return;
      ref.invalidate(weekTargetsProvider(WeekKey(widget.meso.id, _week + 1)));
      setState(() => _review = _load());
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

  Future<void> _interpret(WeeklyReview review) async {
    setState(() => _interpreting = true);
    try {
      final response = await ref
          .read(apiProvider)
          .json(
            'POST',
            'ai/weekly-review',
            body: {
              'summary': [
                '${review.sets} completed sets and ${review.plannedSets} planned sets across ${review.sessions} logged sessions.',
                for (final item in review.byGroup.entries)
                  '${item.key.label}: ${item.value.completed} completed of ${item.value.planned} planned sets.',
                for (final item in review.recommendations.take(12))
                  '${item.name}: ${item.signal.label}. ${item.reason}',
              ].join('\n'),
            },
          );
      if (mounted) {
        setState(() => _interpretation = response['interpretation'] as String);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('AI interpretation is unavailable. Try again later.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _interpreting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final meso = widget.meso;
    final palette = pal(context);
    final canPop = Navigator.canPop(context);
    final deloadWeeks = meso.deloadWeeks.split(',').map(int.tryParse).nonNulls;
    final isDeload = deloadWeeks.contains(_week);
    return Scaffold(
      appBar: canPop ? sgAppBar(context, 'Weekly training review') : null,
      bottomNavigationBar: SafeArea(
        top: false,
        bottom: canPop,
        minimum: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: SGButton.solid(
          label: 'View block report',
          color: palette.accent,
          fullWidth: true,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => _BlockReportScreen(meso: meso),
            ),
          ),
        ),
      ),
      body: FutureBuilder<WeeklyReview>(
        future: _review,
        builder: (context, snapshot) {
          final review = snapshot.data;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            children: [
              Text(
                'PROGRESS / ${meso.name.toUpperCase()}',
                style: SGText.body(13, color: palette.textDim),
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
                onWeekChanged: _saving || _interpreting ? null : _selectWeek,
              ),
              const SizedBox(height: 16),
              if (snapshot.connectionState == ConnectionState.waiting)
                const LinearProgressIndicator()
              else if (snapshot.hasError)
                SGButton.soft(
                  label: 'Could not load the review. Retry',
                  onTap: () => setState(() => _review = _load()),
                )
              else if (review != null) ...[
                _volumeSummary(review),
                _workingSetsHeading(),
                if (review.byGroup.isEmpty)
                  const SGListMessage('No working sets planned or logged.')
                else
                  WeeklyVolumeBars(review: review),
                _sectionHeading('Training signals'),
                Text(
                  review.sessions == 1
                      ? '1 logged session'
                      : '${review.sessions} logged sessions',
                  style: SGText.body(13, color: palette.textDim),
                ),
                const SizedBox(height: 10),
                if (review.sets == 0)
                  const SGListMessage(
                    'Log completed sets to start a weekly review.',
                  )
                else if (review.recommendations.isEmpty &&
                    review.feedback.isEmpty)
                  const SGListMessage(
                    'There are no recommendations for the sets logged this week.',
                  ),
                for (final recommendation in review.recommendations)
                  _recommendationCard(recommendation),
                for (final feedback in review.feedback.values)
                  SGListItem(
                    title: feedback,
                    trailing: const Icon(Icons.history),
                  ),
                if (review.sets > 0) ...[
                  const SizedBox(height: 12),
                  SGButton.soft(
                    label: _interpreting
                        ? 'Getting interpretation…'
                        : 'Send review summary for AI interpretation',
                    onTap: _interpreting ? null : () => _interpret(review),
                  ),
                ],
                if (_interpretation case final interpretation?)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(interpretation),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }

  void _selectWeek(int week) {
    if (week == _week) return;
    setState(() {
      _week = week;
      _interpretation = null;
      _review = _load();
    });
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

  Widget _workingSetsHeading() {
    final p = pal(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Working sets',
              style: SGText.display(18, color: p.text),
            ),
          ),
          SGButton.ghost(
            label: 'Counting rules',
            color: p.accent,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
            onTap: _showCountingRules,
          ),
        ],
      ),
    );
  }

  void _showCountingRules() {
    showSGSheet<void>(
      context,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          Text(
            'How sets count',
            style: SGText.display(24, color: pal(context).text),
          ),
          const SGListItem(
            title: 'Working sets',
            subtitle:
                'Each completed working set counts once toward its primary muscle group.',
          ),
          const SGListItem(
            title: 'Compound lifts',
            subtitle:
                'A bench press counts for chest. Secondary muscle groups receive no additional sets.',
          ),
          const SGListItem(
            title: 'Custom exercises',
            subtitle: 'Unassigned exercises appear under Other.',
          ),
          const SGListItem(
            title: 'Deload weeks',
            subtitle:
                'Completed sets are compared with the prescription for the selected week.',
          ),
        ],
      ),
    );
  }

  Widget _sectionHeading(String title) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 10),
    child: Text(title, style: SGText.display(18, color: pal(context).text)),
  );

  Widget _recommendationCard(ReviewRecommendation item) {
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
                        : () => _save(item, 'Accepted', item.reps, item.rir),
                  ),
                if (item.canEdit)
                  SGButton.soft(
                    label: 'Edit',
                    onTap: _saving ? null : () => _edit(item),
                  ),
                SGButton.ghost(
                  label: 'Dismiss',
                  onTap: _saving
                      ? null
                      : () => _save(item, 'Dismissed', [], []),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _edit(ReviewRecommendation item) async {
    await showSGSheet<void>(
      context,
      child: WeekTargetEditor.fixedSets(
        exerciseName: item.name,
        group: item.group,
        weekIdx: _week + 1,
        reps: item.reps,
        rir: item.rir,
        onSave: (reps, rir, _) => _save(item, 'Edited', reps, rir),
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
                    child: Semantics(
                      label:
                          'Week ${i + 1}${deloadWeeks.contains(i) ? ', deload' : ''}',
                      selected: i == week,
                      button: true,
                      excludeSemantics: true,
                      onTap: onWeekChanged == null
                          ? null
                          : () => onWeekChanged!(i),
                      child: Material(
                        color: i == week ? p.text : Colors.transparent,
                        borderRadius: radius,
                        child: InkWell(
                          onTap: onWeekChanged == null
                              ? null
                              : () => onWeekChanged!(i),
                          borderRadius: radius,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 44),
                            child: Center(
                              child: Text(
                                '${i + 1}${deloadWeeks.contains(i) ? ' D' : ''}',
                                textAlign: TextAlign.center,
                                style: SGText.body(
                                  14,
                                  color: i == week ? p.bg : p.textDim,
                                  weight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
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

class _BlockReportScreen extends ConsumerStatefulWidget {
  const _BlockReportScreen({required this.meso});

  final Mesocycle meso;

  @override
  ConsumerState<_BlockReportScreen> createState() => _BlockReportScreenState();
}

class _BlockReportScreenState extends ConsumerState<_BlockReportScreen> {
  late Future<List<WeeklyReview>> _weeks;

  @override
  void initState() {
    super.initState();
    _weeks = _load();
  }

  Future<List<WeeklyReview>> _load() async {
    final db = ref.read(dbProvider);
    final meso = widget.meso;
    return [
      for (var week = 0; week < meso.numWeeks; week++)
        await loadWeeklyReview(db, meso, week),
    ];
  }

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
      appBar: sgAppBar(context, 'Block report'),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: FutureBuilder<List<WeeklyReview>>(
            future: _weeks,
            builder: (context, snapshot) {
              final weeks = snapshot.data;
              return ListView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
                children: [
                  Text(
                    'BLOCK REPORT / ${dateFormat.format(start).toUpperCase()} – ${dateFormat.format(end).toUpperCase()}',
                    style: SGText.body(13, color: p.textDim),
                  ),
                  const SizedBox(height: 10),
                  Text(meso.name, style: SGText.display(31, color: p.text)),
                  const SizedBox(height: 24),
                  if (snapshot.connectionState == ConnectionState.waiting)
                    const LinearProgressIndicator()
                  else if (snapshot.hasError)
                    SGButton.soft(
                      label: 'Could not load the report. Retry',
                      onTap: () => setState(() => _weeks = _load()),
                    )
                  else if (weeks != null && weeks.isNotEmpty) ...[
                    _ReportMetrics(
                      metrics: [
                        (
                          label: 'Logged sessions',
                          value:
                              '${weeks.fold(0, (sum, week) => sum + week.sessions)}',
                        ),
                        (
                          label: 'Working sets',
                          value:
                              '${weeks.fold(0, (sum, week) => sum + week.sets)}',
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _WorkingSetsChart(weeks: weeks, deloadWeeks: deloadWeeks),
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
            },
          ),
        ),
      ),
    );
  }
}

class _WorkingSetsChart extends StatelessWidget {
  const _WorkingSetsChart({required this.weeks, required this.deloadWeeks});

  final List<WeeklyReview> weeks;
  final Set<int> deloadWeeks;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final maxSets = weeks
        .map((week) => week.sets)
        .reduce((a, b) => a > b ? a : b);
    return SGPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Text(
            'Working sets by week',
            style: SGText.display(18, color: p.text),
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final minWidth = MediaQuery.textScalerOf(context).scale(45);
              final columnWidth = (constraints.maxWidth / weeks.length).clamp(
                minWidth,
                double.infinity,
              );
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final (index, week) in weeks.indexed)
                      Semantics(
                        label:
                            'Week ${index + 1}${deloadWeeks.contains(index) ? ', deload' : ''}: ${week.sets} working sets',
                        excludeSemantics: true,
                        child: SizedBox(
                          width: columnWidth,
                          child: Column(
                            children: [
                              Text(
                                '${week.sets}',
                                style: SGText.body(13, color: p.text),
                              ),
                              const SizedBox(height: 4),
                              Container(
                                height: maxSets == 0
                                    ? 0
                                    : 78 * week.sets / maxSets,
                                width: columnWidth * .6,
                                decoration: BoxDecoration(
                                  color: deloadWeeks.contains(index)
                                      ? p.accent
                                      : p.textDim,
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(3),
                                  ),
                                ),
                              ),
                              Divider(height: 1, color: p.border),
                              const SizedBox(height: 8),
                              Text(
                                '${index + 1}${deloadWeeks.contains(index) ? ' D' : ''}',
                                style: SGText.body(13, color: p.textDim),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
          if (deloadWeeks.isNotEmpty)
            Text('D · Deload week', style: SGText.body(13, color: p.textDim)),
        ],
      ),
    );
  }
}

extension on ReviewSignal {
  String get label => switch (this) {
    ReviewSignal.fatigue => 'Possible fatigue',
    ReviewSignal.plateau => 'Possible plateau',
    ReviewSignal.progression => 'Ready to progress',
  };
}
