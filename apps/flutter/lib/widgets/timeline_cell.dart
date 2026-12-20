import 'package:flutter/material.dart';

import '../theme/tokens.dart';

const double kTimelineCellW = 60;
const double kTimelineCellH = 42;
const double kTimelineNameColW = 130;

String formatTimelineReps(List<int> reps) {
  if (reps.isEmpty) return '—';

  final allSame = reps.every((r) => r == reps.first);
  if (allSame) return '${reps.length}×${reps.first}';

  if (reps.length > 1) {
    final top = reps.first;
    final backoffs = reps.sublist(1);
    final allBackoffsSame = backoffs.every((r) => r == backoffs.first);
    if (allBackoffsSame) {
      return '$top + ${backoffs.length}×${backoffs.first}';
    }
  }

  final list = reps.join(',');
  if (list.length > 10) {
    return '${reps.first}..${reps.last}';
  }
  return list;
}

String formatTimelineRir(List<int> rir) {
  if (rir.isEmpty) return '—';
  final allSame = rir.every((r) => r == rir.first);
  if (allSame) return 'RIR ${rir.first}';
  return 'RIR ${rir.join(',')}';
}

class TimelineCell extends StatelessWidget {
  final String? label;
  final List<int>? reps;
  final List<int>? rir;
  final Color bgColor;
  final Color borderColor;
  final double borderWidth;
  final SGPalette palette;
  final VoidCallback onTap;

  const TimelineCell({
    super.key,
    this.label,
    required this.reps,
    required this.rir,
    required this.bgColor,
    required this.borderColor,
    required this.borderWidth,
    required this.palette,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(SGRadius.card),
        onTap: onTap,
        child: Container(
          width: kTimelineCellW,
          height: kTimelineCellH,
          margin: const EdgeInsets.symmetric(horizontal: 1),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(SGRadius.card),
            border: Border.all(color: borderColor, width: borderWidth),
          ),
          child: reps == null
              ? Icon(Icons.add, size: 14, color: palette.textFaint)
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      formatTimelineReps(reps!),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: SGText.display(11, color: palette.text),
                    ),
                    Text(
                      formatTimelineRir(rir ?? const []),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: SGText.mono(9, color: palette.textDim),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
