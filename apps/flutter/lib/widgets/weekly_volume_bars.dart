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
      spacing: 10,
      children: [
        for (final entry in groups)
          Row(
            spacing: 12,
            children: [
              Expanded(
                child: Text(
                  entry.key.label,
                  style: SGText.body(13, color: p.text),
                ),
              ),
              Expanded(
                flex: 2,
                child: SGProgressRail(
                  progress: entry.value.planned == 0
                      ? 0
                      : entry.value.completed / entry.value.planned,
                  color: entry.key.color,
                ),
              ),
              SizedBox(
                width: 58,
                child: Text(
                  '${entry.value.completed} / ${entry.value.planned}',
                  textAlign: TextAlign.end,
                  style: SGText.mono(11, color: p.textDim),
                ),
              ),
            ],
          ),
      ],
    );
  }
}
