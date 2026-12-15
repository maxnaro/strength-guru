import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:strength_guru_core/sync/protocol.dart';

import '../db/database.dart';
import '../providers.dart';
import '../services/api.dart';
import '../services/weekly_review.dart';
import '../theme/groups.dart';

class WeeklyReviewScreen extends ConsumerStatefulWidget {
  const WeeklyReviewScreen({super.key, required this.meso});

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
    _week = (days ~/ 7 - 1).clamp(0, meso.numWeeks - 1).toInt();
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
      appBar: AppBar(title: const Text('Weekly training review')),
      body: FutureBuilder<WeeklyReview>(
        future: _review,
        builder: (context, snapshot) {
          final review = snapshot.data;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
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
                TextButton(
                  onPressed: () => setState(() => _review = _load()),
                  child: const Text('Could not load the review. Retry'),
                )
              else if (review != null) ...[
                Text(
                  '${review.sets} of ${review.plannedSets} planned sets completed'
                  ' · ${review.sessions} logged sessions',
                ),
                if (review.byGroup.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      review.byGroup.entries
                          .map(
                            (item) =>
                                '${item.key.label} ${item.value.completed}/${item.value.planned}',
                          )
                          .join(' · '),
                      semanticsLabel: review.byGroup.entries
                          .map(
                            (item) =>
                                '${item.key.label}, ${item.value.completed} completed, ${item.value.planned} planned',
                          )
                          .join('. '),
                    ),
                  ),
                if (review.sets == 0)
                  const Text('Log completed sets to start a weekly review.')
                else if (review.recommendations.isEmpty &&
                    review.feedback.isEmpty)
                  const Text(
                    'There are no recommendations for the sets logged this week.',
                  ),
                for (final recommendation in review.recommendations)
                  _recommendationCard(recommendation),
                for (final feedback in review.feedback.values)
                  ListTile(
                    leading: const Icon(Icons.history),
                    title: Text(feedback),
                  ),
                if (review.sets > 0) ...[
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: _interpreting ? null : () => _interpret(review),
                    child: Text(
                      _interpreting
                          ? 'Getting interpretation…'
                          : 'Send review summary for AI interpretation',
                    ),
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

  Widget _recommendationCard(ReviewRecommendation item) {
    final target = item.target;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(item.name, style: Theme.of(context).textTheme.titleMedium),
            Text(item.signal.label),
            const SizedBox(height: 8),
            Text(item.reason),
            if (target != null) ...[
              const SizedBox(height: 8),
              Text(
                'Week ${_week + 2} reps ${target.reps.join('/')} → ${item.reps.join('/')}'
                ' · RIR ${target.rir.join('/')} → ${item.rir.join('/')}',
              ),
            ],
            Wrap(
              children: [
                if (target != null) ...[
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => _save(item, 'Accepted', item.reps, item.rir),
                    child: const Text('Accept'),
                  ),
                  TextButton(
                    onPressed: _saving ? null : () => _edit(item),
                    child: const Text('Edit'),
                  ),
                ],
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => _save(item, 'Dismissed', [], []),
                  child: const Text('Dismiss'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _edit(ReviewRecommendation item) async {
    final form = GlobalKey<FormState>();
    var reps = item.reps.join(',');
    var rir = item.rir.join(',');
    List<int>? parse(String input, int count, int minimum) {
      final values = input
          .split(',')
          .map((value) => int.tryParse(value.trim()))
          .toList();
      if (values.length != count ||
          values.any((value) => value == null || value < minimum)) {
        return null;
      }
      return values.cast<int>();
    }

    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Edit ${item.name} targets'),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                initialValue: reps,
                decoration: const InputDecoration(
                  labelText: 'Reps, separated by commas',
                ),
                onChanged: (text) => reps = text,
                validator: (text) =>
                    parse(text ?? '', item.reps.length, 1) == null
                    ? 'Enter ${item.reps.length} positive numbers.'
                    : null,
              ),
              TextFormField(
                initialValue: rir,
                decoration: const InputDecoration(
                  labelText: 'RIR, separated by commas',
                ),
                onChanged: (text) => rir = text,
                validator: (text) =>
                    parse(text ?? '', item.rir.length, 0) == null
                    ? 'Enter ${item.rir.length} nonnegative numbers.'
                    : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(context, true);
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    if (accepted == true && mounted) {
      await _save(
        item,
        'Edited',
        parse(reps, item.reps.length, 1)!,
        parse(rir, item.rir.length, 0)!,
      );
    }
  }
}

extension on ReviewSignal {
  String get label => switch (this) {
    ReviewSignal.fatigue => 'Possible fatigue',
    ReviewSignal.plateau => 'Possible plateau',
    ReviewSignal.progression => 'Ready to progress',
  };
}
