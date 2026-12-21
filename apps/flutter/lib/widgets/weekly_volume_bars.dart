import 'package:flutter/material.dart';

import '../services/weekly_review.dart';
import '../theme/groups.dart';
import '../theme/sg_atoms.dart';
import '../theme/tokens.dart';

class WeeklyVolumeBars extends StatelessWidget {
  const WeeklyVolumeBars({super.key, required this.review});

  final WeeklyReview review;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final groups = review.byGroup.entries.toList()
      ..sort((a, b) => b.value.planned.compareTo(a.value.planned));

    return Column(
      children: [
        for (final entry in groups)
          Semantics(
            button: true,
            label:
                '${entry.key.label}, ${entry.value.completed} completed, '
                '${entry.value.planned} planned. Show sets',
            excludeSemantics: true,
            onTap: () => _showSets(context, entry.key),
            child: InkWell(
              onTap: () => _showSets(context, entry.key),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: Text(
                        entry.key.label,
                        style: SGText.body(15, color: p.text),
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: SGProgressRail(
                          height: 9,
                          progress: entry.value.planned == 0
                              ? 0
                              : entry.value.completed / entry.value.planned,
                          color: entry.key.color,
                        ),
                      ),
                    ),
                    Text(
                      '${entry.value.completed} / ${entry.value.planned}',
                      style: SGText.mono(15, color: p.text),
                    ),
                    Icon(Icons.chevron_right, size: 18, color: p.textDim),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  void _showSets(BuildContext context, MuscleGroup group) {
    showSGSheet<void>(
      context,
      child: _VolumeSources(
        group: group,
        completed: review.completedByGroup[group] ?? const [],
        planned: review.plannedByGroup[group] ?? const [],
      ),
    );
  }
}

class _VolumeSources extends StatelessWidget {
  const _VolumeSources({
    required this.group,
    required this.completed,
    required this.planned,
  });

  final MuscleGroup group;
  final List<VolumeSet> completed;
  final List<VolumeSet> planned;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Text('${group.label} sets', style: SGText.display(22, color: p.text)),
        Text(
          'Each working set counts once for the exercise’s primary muscle, '
          'including compound lifts and custom exercises. '
          'Leave warmups unlogged to exclude them.',
          style: SGText.body(14, color: p.textDim),
        ),
        for (final (label, sets) in [
          ('Completed', completed),
          ('Planned', planned),
        ]) ...[
          Text(
            '$label (${sets.length})',
            style: SGText.display(17, color: p.text),
          ),
          for (final set in sets)
            Text(
              [
                'Day ${set.day + 1}',
                set.exercise,
                'Set ${set.index + 1}',
                if (set.weight case final weight?)
                  '${weight.toString().replaceFirst(RegExp(r'\.0$'), '')} kg',
                if (set.reps case final reps?) '$reps reps',
                if (set.rir case final rir?) '$rir RIR',
              ].join(' · '),
              style: SGText.body(14, color: p.text),
            ),
        ],
        SGButton.soft(label: 'Close', onTap: () => Navigator.pop(context)),
      ],
    );
  }
}
