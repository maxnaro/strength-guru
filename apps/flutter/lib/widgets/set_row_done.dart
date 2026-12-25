import 'package:flutter/material.dart';

import '../db/database.dart';
import '../theme/sg_motion.dart';
import '../theme/tokens.dart';
import 'set_target.dart';

String savedSetSummary(SetEntry entry, {required bool perHand}) {
  final weight = entry.weight;
  final reps = entry.reps ?? '—';
  final rir = entry.rir ?? '—';
  return weight == null
      ? '$reps reps · $rir RIR'
      : '${formatWeight(weight)} ${perHand ? 'kg/hand' : 'kg'} × $reps · $rir RIR';
}

class SetRowDone extends StatelessWidget {
  final int setIndex;
  final SetEntry entry;
  final int targetRir;
  final bool perHand;
  final String? syncLabel;
  final VoidCallback? onTap;
  final SGCue? checkCue;

  const SetRowDone({
    super.key,
    required this.setIndex,
    required this.entry,
    required this.targetRir,
    this.onTap,
    this.perHand = false,
    this.syncLabel,
    this.checkCue,
  });

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final rir = entry.rir;
    final belowTarget = rir != null && rir < targetRir;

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
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 1),
            child: Row(
              children: [
                SGDrawnCheck(cue: checkCue, size: 14, color: p.accentText),
                const SizedBox(width: 4),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      style: SGText.body(12, color: p.textDim),
                      children: [
                        TextSpan(
                          text: 'Set ${setIndex + 1}  ',
                          style: SGText.body(
                            12,
                            weight: FontWeight.w800,
                            color: p.text,
                          ),
                        ),
                        TextSpan(
                          text: savedSetSummary(entry, perHand: perHand),
                          style: belowTarget ? TextStyle(color: p.warn) : null,
                        ),
                        if (syncLabel != null)
                          TextSpan(text: '  ·  $syncLabel'),
                      ],
                    ),
                  ),
                ),
                if (onTap != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Text(
                      'Edit',
                      style: SGText.body(
                        14,
                        weight: FontWeight.w800,
                        color: p.accentText,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
