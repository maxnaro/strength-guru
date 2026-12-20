import 'package:flutter/material.dart';

import '../db/database.dart';
import '../theme/tokens.dart';

class SetRowDone extends StatelessWidget {
  final int setIndex;
  final SetEntry entry;
  final int targetRir;
  final bool perHand;
  final VoidCallback? onTap;

  const SetRowDone({
    super.key,
    required this.setIndex,
    required this.entry,
    required this.targetRir,
    this.onTap,
    this.perHand = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final rir = entry.rir;
    final belowTarget = rir != null && rir < targetRir;

    final summary = [
      if (entry.weight case final weight?)
        '${_fmt(weight)} ${perHand ? 'kg/hand' : 'kg'}',
      '${entry.reps ?? '—'} reps',
      '${rir ?? '—'} RIR',
    ].join(' · ');

    return Semantics(
      label: 'Set ${setIndex + 1} saved',
      button: onTap != null,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        excludeFromSemantics: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              children: [
                Icon(SGIcons.check, size: 16, color: p.success),
                const SizedBox(width: 5),
                Text(
                  'Set ${setIndex + 1}',
                  style: SGText.body(
                    12,
                    weight: FontWeight.w800,
                    color: p.text,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    summary,
                    style: SGText.body(
                      12,
                      color: belowTarget ? p.warn : p.textDim,
                    ),
                  ),
                ),
                if (onTap != null)
                  Text(
                    'Edit',
                    style: SGText.body(
                      12,
                      weight: FontWeight.w800,
                      color: p.accentText,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _fmt(double v) {
    if (v == v.truncateToDouble()) return v.toInt().toString();
    return v.toString();
  }
}
