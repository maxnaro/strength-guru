import 'package:flutter/material.dart';

import '../theme/tokens.dart';

const double kTimelineCellW = 54;
const double _timelineCellMinHeight = 44;
const double kTimelineCellMargin = 2;

double timelineCellWidth(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(kTimelineCellW);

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
  final VoidCallback? onTap;
  final bool logged;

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
    this.logged = false,
  });

  @override
  Widget build(BuildContext context) {
    final foreground = contrastRatio(bgColor, palette.text) >= 4.5
        ? palette.text
        : contrastForeground(bgColor);
    final secondary = contrastRatio(bgColor, palette.textDim) >= 4.5
        ? palette.textDim
        : foreground;
    return Semantics(
      button: onTap != null,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(SGRadius.card),
        onTap: onTap,
        child: Container(
          width: timelineCellWidth(context),
          constraints: const BoxConstraints(minHeight: _timelineCellMinHeight),
          padding: const EdgeInsets.symmetric(vertical: 5),
          margin: const EdgeInsets.symmetric(horizontal: kTimelineCellMargin),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(SGRadius.card),
            border: Border.all(color: borderColor, width: borderWidth),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (logged) Icon(SGIcons.check, size: 14, color: foreground),
              if (onTap == null)
                Text('–', style: SGText.body(12, color: secondary))
              else if (reps == null)
                Icon(Icons.add, size: 14, color: secondary)
              else ...[
                Text(
                  formatTimelineReps(reps!),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: SGText.display(12, color: foreground),
                ),
                Text(
                  formatTimelineRir(rir ?? const []),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: SGText.mono(10, color: secondary),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
