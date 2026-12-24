import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../theme/sg_list.dart';
import '../theme/sg_motion.dart';
import '../theme/tokens.dart';

class WeekChart extends StatelessWidget {
  const WeekChart({
    super.key,
    required this.title,
    required this.values,
    required this.growth,
    required this.deloadWeeks,
  });

  final List<double?> values;
  final SGCue growth;
  final String title;
  final Set<int> deloadWeeks;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final peak = values.nonNulls.fold(0.0, (a, b) => a > b ? a : b);
    final format = NumberFormat('0.#');
    return SGPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Text(title, style: SGText.display(18, color: p.text)),
          LayoutBuilder(
            builder: (context, constraints) {
              final minWidth = MediaQuery.textScalerOf(context).scale(45);
              final columnWidth = (constraints.maxWidth / values.length).clamp(
                minWidth,
                double.infinity,
              );
              final barHeight = peak == 0 ? 0.0 : 78.0;
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: RepaintBoundary(
                  child: SGBarMotion(
                    growth: growth,
                    fractions: {
                      for (final (index, value) in values.indexed)
                        index: peak == 0 ? 0 : (value ?? 0) / peak,
                    },
                    builder: (context, fraction) => Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (final (index, value) in values.indexed)
                          Semantics(
                            label:
                                'Week ${index + 1}${deloadWeeks.contains(index) ? ', deload' : ''}: ${value == null ? 'No data' : format.format(value)}',
                            excludeSemantics: true,
                            child: SizedBox(
                              width: columnWidth,
                              child: Column(
                                children: [
                                  AnimatedBuilder(
                                    animation: fraction(index),
                                    builder: (context, label) =>
                                        Transform.translate(
                                          offset: Offset(
                                            0,
                                            barHeight *
                                                (1 - fraction(index).value),
                                          ),
                                          child: label,
                                        ),
                                    child: Text(
                                      value == null
                                          ? '—'
                                          : format.format(value),
                                      style: SGText.body(13, color: p.text),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  SGBar.vertical(
                                    height: barHeight,
                                    width: columnWidth * .6,
                                    fraction: fraction(index),
                                    color: deloadWeeks.contains(index)
                                        ? p.accent
                                        : p.textDim,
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
                  ),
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
