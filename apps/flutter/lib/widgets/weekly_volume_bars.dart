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

    return Table(
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      columnWidths: const {
        0: FlexColumnWidth(2),
        1: FlexColumnWidth(3),
        2: IntrinsicColumnWidth(),
      },
      children: [
        for (final entry in groups)
          TableRow(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  entry.key.label,
                  style: SGText.body(15, color: p.text),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: SGProgressRail(
                  height: 9,
                  progress: entry.value.planned == 0
                      ? 0
                      : entry.value.completed / entry.value.planned,
                  color: entry.key.color,
                ),
              ),
              Text(
                '${entry.value.completed} / ${entry.value.planned}',
                textAlign: TextAlign.end,
                style: SGText.mono(15, color: p.text),
              ),
            ],
          ),
      ],
    );
  }
}
