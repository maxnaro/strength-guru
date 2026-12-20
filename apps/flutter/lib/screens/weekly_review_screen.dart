import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
    return Scaffold(
      appBar: AppBar(
        title: Text(
          Navigator.canPop(context) ? 'Weekly training review' : 'Progress',
        ),
      ),
      body: FutureBuilder<WeeklyReview>(
        future: _review,
        builder: (context, snapshot) {
          final review = snapshot.data;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Text(
                'Weekly volume',
                style: SGText.display(24, color: pal(context).text),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: _week,
                decoration: const InputDecoration(labelText: 'Review week'),
                items: [
                  for (var i = 0; i < widget.meso.numWeeks; i++)
                    DropdownMenuItem(value: i, child: Text('Week ${i + 1}')),
                ],
                onChanged: _saving || _interpreting
                    ? null
                    : (week) {
                        if (week == null) return;
                        setState(() {
                          _week = week;
                          _interpretation = null;
                          _review = _load();
                        });
                      },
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
                if (review.byGroup.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  WeeklyVolumeBars(review: review),
                ],
                _sectionHeading('Training signals'),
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

  Widget _volumeSummary(WeeklyReview review) {
    final p = pal(context);
    final ratio = review.plannedSets == 0
        ? 0.0
        : (review.sets / review.plannedSets).clamp(0.0, 1.0);
    return SGPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('${review.sets}', style: SGText.display(34, color: p.text)),
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Text(
                  ' / ${review.plannedSets} sets',
                  style: SGText.body(14, color: p.textDim),
                ),
              ),
              const Spacer(),
              Text(
                '${(ratio * 100).round()}%',
                style: SGText.mono(12, color: p.accentText),
              ),
            ],
          ),
          SGProgressRail(progress: ratio, color: p.accent),
          Row(
            children: [
              Icon(Icons.calendar_month_outlined, size: 16, color: p.textDim),
              const SizedBox(width: 6),
              Text(
                review.sessions == 1
                    ? '1 logged session'
                    : '${review.sessions} logged sessions',
                style: SGText.body(13, color: p.textDim),
              ),
            ],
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

extension on ReviewSignal {
  String get label => switch (this) {
    ReviewSignal.fatigue => 'Possible fatigue',
    ReviewSignal.plateau => 'Possible plateau',
    ReviewSignal.progression => 'Ready to progress',
  };
}
