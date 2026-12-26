import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../providers.dart';
import '../services/body_weight_load.dart';
import '../services/guidance_dismissal.dart';
import '../services/set_guidance.dart';
import '../theme/fitted_font_size.dart';
import '../theme/groups.dart';
import '../theme/sg_motion.dart';
import '../theme/tokens.dart';
import '../util/set_description.dart';

typedef SetInput = ({String weight, String reps, String rir});

typedef SetTargetView = ({
  double? weight,
  SetEntry? previous,
  String? guidance,
  bool dismissed,
  SetInput prefill,
});

String prescription(int reps, int rir) => '$reps reps at $rir RIR';

class SetTargetRequest {
  const SetTargetRequest({
    required this.setIndex,
    required this.exerciseId,
    required this.sessionId,
    required this.targetReps,
    required this.targetRir,
    required this.suggestedWeight,
    this.initialEntry,
    this.recentSessionEntry,
    required this.group,
    this.perHand = false,
    this.fullBodyWeight = false,
    this.deload = false,
    this.guidanceEnabled = true,
    this.guidanceKey,
  });

  final int setIndex;
  final String exerciseId;
  final String? sessionId;
  final int targetReps;
  final int targetRir;
  final double? suggestedWeight;
  final SetEntry? initialEntry;
  final SetEntry? recentSessionEntry;
  final MuscleGroup group;
  final bool perHand;
  final bool fullBodyWeight;
  final bool deload;
  final bool guidanceEnabled;
  final String? guidanceKey;

  bool get editingSaved => initialEntry != null;

  String get targetLine => 'Target · ${prescription(targetReps, targetRir)}';
}

SetTargetView watchSetTarget(WidgetRef ref, SetTargetRequest request) {
  final suggestionKey = PrevSetKey(
    request.exerciseId,
    request.setIndex,
    request.sessionId,
  );
  final suggested = ref.watch(suggestedSetProvider(suggestionKey)).value;
  final dismissals = ref.watch(dismissedGuidanceProvider).value;
  final dismissed = dismissals?.contains(request.guidanceKey) ?? false;
  final guided = request.guidanceEnabled && dismissals != null && !dismissed;
  final evidence = SetEvidence.from(
    ref.watch(exerciseHistoryProvider(suggestionKey)).value ?? const [],
    setIndex: request.setIndex,
  );
  final afterDeload = evidence.afterDeload && !request.deload;
  final basis = afterDeload ? evidence.basis : suggested;
  final now = DateTime.now();
  final bodyWeight = request.fullBodyWeight && guided && basis != null
      ? watchBodyWeightEstimate(
          ref,
          previous: basis,
          targetReps: request.targetReps,
          targetRir: request.targetRir,
          now: now,
        )
      : null;
  final targetWeight = guided && basis != null
      ? suggestedSetLoad(
          previous: basis,
          targetReps: request.targetReps,
          targetRir: request.targetRir,
          deload: request.deload,
          now: now,
          lastTrained: suggested?.loggedAt,
          bodyWeight: bodyWeight,
        )
      : suggested?.weight;
  final guidance = request.editingSaved || !guided
      ? null
      : setGuidance(
          previous: basis,
          targetReps: request.targetReps,
          targetRir: request.targetRir,
          deload: request.deload,
          now: now,
          lastTrained: suggested?.loggedAt,
          afterDeload: afterDeload,
          plateau: evidence.plateau,
          bodyWeight: bodyWeight,
        );

  return (
    weight: targetWeight,
    previous: request.initialEntry ?? suggested,
    guidance: guidance,
    dismissed: dismissed && request.guidanceEnabled && !request.editingSaved,
    prefill: _prefill(request, suggested, targetWeight),
  );
}

SetInput setInput(SetDraft values) => (
  weight: values.weight == null ? '' : formatWeight(values.weight!),
  reps: '${values.reps}',
  rir: '${values.rir}',
);

SetInput _prefill(
  SetTargetRequest request,
  SetEntry? suggestion,
  double? targetWeight,
) {
  final saved = request.initialEntry;
  final source = saved ?? suggestion ?? request.recentSessionEntry;
  return setInput((
    weight: source == null && request.setIndex == 0
        ? request.suggestedWeight
        : saved == null && suggestion != null
        ? targetWeight
        : source?.weight,
    reps: saved?.reps ?? request.targetReps,
    rir: saved?.rir ?? request.targetRir,
  ));
}

String formatWeight(double weight) => weight == weight.truncateToDouble()
    ? weight.toInt().toString()
    : weight.toString();

class SetTargetCards extends StatelessWidget {
  const SetTargetCards({
    super.key,
    required this.request,
    required this.target,
    this.fixedHeight = false,
    this.onShowGuidance,
  });

  final SetTargetRequest request;
  final SetTargetView target;
  final bool fixedHeight;
  final VoidCallback? onShowGuidance;

  @override
  Widget build(BuildContext context) {
    final previous = target.previous;
    final cards = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: _SetComparison(
            label: 'Target',
            readout: _readout(
              target.weight,
              request.targetReps,
              request.targetRir,
            ),
            tint: request.group.color,
            fixedHeight: fixedHeight,
            suggested: target.guidance != null,
            onShowGuidance: onShowGuidance,
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: _SetComparison(
            label: request.editingSaved ? 'Saved' : 'Last session',
            readout: previous == null
                ? 'No entry'
                : _readout(previous.weight, previous.reps, previous.rir),
            semanticLabel: !request.editingSaved && previous != null
                ? 'Last: ${previous.weight == null ? "—" : "${formatWeight(previous.weight!)} $_weightUnit"} x '
                      '${previous.reps ?? "—"} · RIR ${previous.rir ?? "—"}'
                : null,
            fixedHeight: fixedHeight,
          ),
        ),
      ],
    );
    return fixedHeight ? cards : IntrinsicHeight(child: cards);
  }

  String get _weightUnit => request.perHand ? 'kg per hand' : 'kg';

  String _readout(double? weight, int? reps, int? rir) =>
      '${weight == null ? '${reps ?? '—'} reps' : '${formatWeight(weight)} $_weightUnit × ${reps ?? '—'}'} · ${rir ?? '—'} RIR';
}

class SetGuidance extends ConsumerWidget {
  const SetGuidance({
    super.key,
    required this.target,
    required this.guidanceKey,
    required this.showReason,
    required this.onToggleReason,
    required this.onError,
  });

  final SetTargetView target;
  final String? guidanceKey;
  final bool showReason;
  final VoidCallback onToggleReason;
  final ValueChanged<String> onError;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (target.guidance case final guidance?) {
      return _suggestion(context, ref, guidance);
    }
    if (!target.dismissed) return const SizedBox(height: 8);
    return Align(
      alignment: Alignment.centerLeft,
      child: _guidanceButton(
        context,
        'Show suggestion',
        onPressed: () => _dismiss(ref, false),
      ),
    );
  }

  Widget _suggestion(BuildContext context, WidgetRef ref, String guidance) =>
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: MediaQuery.textScalerOf(context).scale(8),
            runSpacing: MediaQuery.textScalerOf(context).scale(8),
            children: [
              Semantics(
                expanded: showReason,
                child: _guidanceButton(
                  context,
                  'Why this target?',
                  icon: showReason ? Icons.expand_less : Icons.expand_more,
                  onPressed: onToggleReason,
                ),
              ),
              if (guidanceKey != null)
                _guidanceButton(
                  context,
                  'Dismiss',
                  onPressed: () => _dismiss(ref, true),
                ),
            ],
          ),
          SGDisclosure(
            open: showReason,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: Text(
                guidance,
                style: SGText.body(14, color: pal(context).textDim),
              ),
            ),
          ),
        ],
      );

  Widget _guidanceButton(
    BuildContext context,
    String label, {
    IconData? icon,
    required VoidCallback onPressed,
  }) => TextButton(
    style: TextButton.styleFrom(
      minimumSize: const Size(48, 48),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      foregroundColor: pal(context).accentText,
    ),
    onPressed: onPressed,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(label, style: SGText.body(14, weight: FontWeight.w800)),
        ),
        if (icon != null) ...[const SizedBox(width: 5), Icon(icon, size: 13)],
      ],
    ),
  );

  Future<void> _dismiss(WidgetRef ref, bool dismissed) =>
      setGuidanceDismissed(ref, guidanceKey!, dismissed, onError);
}

Future<void> setGuidanceDismissed(
  WidgetRef ref,
  String key,
  bool dismissed,
  ValueChanged<String> onError,
) async {
  try {
    await ref
        .read(dismissedGuidanceProvider.notifier)
        .setDismissed(key, dismissed);
  } catch (error) {
    onError('$error');
  }
}

class _SetComparison extends StatelessWidget {
  const _SetComparison({
    required this.label,
    required this.readout,
    this.tint,
    this.semanticLabel,
    this.fixedHeight = false,
    this.suggested = false,
    this.onShowGuidance,
  });

  final String label;
  final String readout;
  final Color? tint;
  final String? semanticLabel;
  final bool fixedHeight;
  final bool suggested;
  final VoidCallback? onShowGuidance;

  @override
  Widget build(BuildContext context) {
    final onShowGuidance = this.onShowGuidance;
    if (onShowGuidance == null) return _card(context);
    return Semantics(
      container: true,
      button: true,
      label: '${label.toUpperCase()} $readout',
      hint: 'Why this target?',
      excludeSemantics: true,
      onTap: onShowGuidance,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onShowGuidance,
        child: _card(context),
      ),
    );
  }

  Widget _card(BuildContext context) {
    final p = pal(context);
    final caption = Text(
      label.toUpperCase(),
      style: SGText.mono(
        12,
        weight: FontWeight.w800,
        ls: 1.44,
        color: tint == null ? p.textDim : p.readableGroupColor(tint!),
      ),
    );
    return Semantics(
      label: semanticLabel,
      excludeSemantics: semanticLabel != null,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: 10,
          vertical: fixedHeight ? 5 : 9,
        ),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(SGRadius.card),
          border: Border.all(
            color: tint == null ? p.border : Color.lerp(p.border, tint, .45)!,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (onShowGuidance == null)
              caption
            else
              Row(
                children: [
                  Expanded(child: caption),
                  Icon(
                    Icons.lightbulb_outline,
                    size: 14,
                    color: suggested ? p.accentText : p.textDim,
                  ),
                ],
              ),
            SizedBox(height: fixedHeight ? 1 : 4),
            if (fixedHeight)
              Expanded(
                child: FittedText(
                  readout,
                  maxLines: 2,
                  style: SGText.display(14, ls: -.28, lh: 1.2, color: p.text),
                ),
              )
            else
              Text(readout, style: SGText.display(14, ls: -.28, color: p.text)),
          ],
        ),
      ),
    );
  }
}
