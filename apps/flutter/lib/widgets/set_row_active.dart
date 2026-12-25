import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../theme/groups.dart';
import '../theme/tokens.dart';
import 'set_entry_form.dart';
import 'set_target.dart';

export '../util/set_description.dart' show SetDraft;
export 'set_target.dart' show SetInput;

class SetRowActive extends ConsumerStatefulWidget {
  final int setIndex;
  final int setCount;
  final String exerciseId;
  final String? sessionId;
  final int targetReps;
  final int targetRir;
  final double? suggestedWeight;
  final SetEntry? initialEntry;
  final SetEntry? recentSessionEntry;
  final SetInput? draft;
  final ValueChanged<SetInput> onDraft;
  final MuscleGroup group;
  final bool perHand;
  final bool fullBodyWeight;
  final bool deload;
  final bool guidanceEnabled;
  final String? guidanceKey;
  final VoidCallback? onCancel;
  final Future<void> Function(double? weight, int reps, int rir) onLogSet;

  const SetRowActive({
    super.key,
    required this.setIndex,
    required this.setCount,
    required this.exerciseId,
    required this.sessionId,
    required this.targetReps,
    required this.targetRir,
    required this.suggestedWeight,
    this.initialEntry,
    this.recentSessionEntry,
    this.draft,
    required this.onDraft,
    required this.group,
    this.perHand = false,
    this.fullBodyWeight = false,
    this.deload = false,
    this.guidanceEnabled = true,
    this.guidanceKey,
    this.onCancel,
    required this.onLogSet,
  });

  @override
  ConsumerState<SetRowActive> createState() => _SetRowActiveState();
}

class _SetRowActiveState extends ConsumerState<SetRowActive> {
  final _form = GlobalKey<SetEntryFormState>();
  bool _showReason = false;

  SetTargetRequest get _request => SetTargetRequest(
    setIndex: widget.setIndex,
    exerciseId: widget.exerciseId,
    sessionId: widget.sessionId,
    targetReps: widget.targetReps,
    targetRir: widget.targetRir,
    suggestedWeight: widget.suggestedWeight,
    initialEntry: widget.initialEntry,
    recentSessionEntry: widget.recentSessionEntry,
    group: widget.group,
    perHand: widget.perHand,
    fullBodyWeight: widget.fullBodyWeight,
    deload: widget.deload,
    guidanceEnabled: widget.guidanceEnabled,
    guidanceKey: widget.guidanceKey,
  );

  @override
  Widget build(BuildContext context) {
    final request = _request;
    final target = watchSetTarget(ref, request);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SetTargetCards(request: request, target: target),
        SetGuidance(
          target: target,
          guidanceKey: request.guidanceKey,
          showReason: _showReason,
          onToggleReason: () => setState(() => _showReason = !_showReason),
          onError: (error) => _form.currentState?.showError(error),
        ),
        SetEntryForm(
          key: _form,
          request: request,
          setCount: widget.setCount,
          draft: widget.draft,
          onDraft: widget.onDraft,
          onCancel: widget.onCancel,
          onLogSet: widget.onLogSet,
        ),
      ],
    );
  }
}

/// Keep the same size animator across row swaps without retaining an outgoing
/// editor, its focus, or its provider subscriptions.
class SetRowTransition extends StatefulWidget {
  const SetRowTransition({
    super.key,
    required this.animate,
    required this.highlight,
    required this.child,
  });

  final bool animate;
  final Color? highlight;
  final Widget child;

  @override
  State<SetRowTransition> createState() => _SetRowTransitionState();
}

class _SetRowTransitionState extends State<SetRowTransition> {
  static const _duration = Duration(milliseconds: 170);
  int _generation = 0;

  @override
  void didUpdateWidget(SetRowTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Start with fresh size measurements on automatic advancement. A zero
    // duration AnimatedSize can invalidate its own layout synchronously.
    if (!widget.animate &&
        (oldWidget.highlight == null) != (widget.highlight == null)) {
      _generation++;
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final tint = widget.highlight;
    Widget row = widget.child;
    if (tint != null) {
      Widget decorate(Color? color, Widget? editor) => DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(SGRadius.card),
        ),
        child: editor,
      );
      row = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: reduced
            ? decorate(tint, row)
            : TweenAnimationBuilder<Color?>(
                duration: _duration,
                curve: Curves.easeOutCubic,
                tween: ColorTween(
                  begin: widget.animate ? tint.withValues(alpha: 0) : tint,
                  end: tint,
                ),
                builder: (_, color, editor) => decorate(color, editor),
                child: row,
              ),
      );
    }
    if (reduced) return row;
    return AnimatedSize(
      key: ValueKey(_generation),
      duration: _duration,
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: row,
    );
  }
}
