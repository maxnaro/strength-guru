import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../providers.dart';
import '../theme/groups.dart';
import '../theme/sg_atoms.dart';
import '../theme/tokens.dart';
import '../util/set_description.dart';
import 'workout_action.dart';

export '../util/set_description.dart' show SetDraft;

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
  final SetDraft? draft;
  final ValueChanged<SetDraft> onDraft;
  final MuscleGroup group;
  final bool perHand;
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
    this.onCancel,
    required this.onLogSet,
  });

  @override
  ConsumerState<SetRowActive> createState() => _SetRowActiveState();
}

class _SetRowActiveState extends ConsumerState<SetRowActive> {
  SetDraft? _draft;
  late final bool _restoredDraft;
  bool _showRirPicker = false;
  bool _logging = false;
  String? _error;

  bool get _editingSaved => widget.initialEntry != null;

  PrevSetKey get _suggestionKey =>
      PrevSetKey(widget.exerciseId, widget.setIndex, widget.sessionId);

  @override
  void initState() {
    super.initState();
    _draft = widget.draft;
    _restoredDraft = _draft != null;
  }

  SetDraft _prefill(SetEntry? suggestion) {
    final saved = widget.initialEntry;
    final previous = suggestion ?? widget.recentSessionEntry;
    final source = saved ?? previous;
    return (
      weight: source == null && widget.setIndex == 0
          ? widget.suggestedWeight
          : source?.weight,
      reps: saved?.reps ?? previous?.reps ?? widget.targetReps,
      rir: saved?.rir ?? previous?.rir ?? widget.targetRir,
    );
  }

  void _change(SetDraft draft, {bool closePicker = false}) {
    setState(() {
      _draft = draft;
      _error = null;
      if (closePicker) _showRirPicker = false;
    });
    widget.onDraft(draft);
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final groupColor = widget.group.color;

    final suggested = ref.watch(suggestedSetProvider(_suggestionKey)).value;
    final values = _draft ?? _prefill(suggested);
    final previous = widget.initialEntry ?? suggested;
    final VoidCallback? save = _logging ? null : () => _handleLogSet(values);
    final weightStepper = SGStepper(
      value: values.weight,
      min: 0,
      max: 500,
      step: 2.5,
      label: widget.perHand ? 'KG PER HAND' : 'WEIGHT (KG)',
      accentColor: groupColor,
      enabled: !_logging,
      validateInput: validateSetWeight,
      onClear: () =>
          _change((weight: null, reps: values.reps, rir: values.rir)),
      onChanged: (v) =>
          _change((weight: v.toDouble(), reps: values.reps, rir: values.rir)),
    );
    final repsStepper = SGStepper(
      value: values.reps,
      min: 1,
      max: 50,
      step: 1,
      label: 'REPS',
      accentColor: groupColor,
      enabled: !_logging,
      validateInput: validateSetReps,
      onChanged: (v) =>
          _change((weight: values.weight, reps: v.toInt(), rir: values.rir)),
    );

    final previousWeight = previous?.weight;
    final explainRepIncrease =
        !_editingSaved &&
        suggested?.reps == widget.targetReps - 1 &&
        suggested?.rir == widget.targetRir + 1;
    final previousValue = previous == null
        ? 'No entry'
        : [
            if (previousWeight != null)
              '${_fmt(previousWeight)} ${widget.perHand ? 'kg/hand' : 'kg'}',
            '${previous.reps ?? '—'} reps',
            '${previous.rir ?? '—'} RIR',
          ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _SetComparison(
                label: 'Target',
                readout: [
                  '${widget.targetReps} reps',
                  '${widget.targetRir} RIR',
                ].join(' · '),
                emphasized: true,
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: _SetComparison(
                label: _editingSaved ? 'Saved' : 'Last session',
                readout: previousValue,
                semanticLabel: !_editingSaved && suggested != null
                    ? 'Last: ${previousWeight == null ? "—" : "${_fmt(previousWeight)}kg"} x '
                          '${suggested.reps ?? "—"} · RIR ${suggested.rir ?? "—"}'
                    : null,
              ),
            ),
          ],
        ),
        if (explainRepIncrease)
          ExpansionTile(
            expansionAnimationStyle: MediaQuery.disableAnimationsOf(context)
                ? AnimationStyle.noAnimation
                : null,
            tilePadding: EdgeInsets.zero,
            dense: true,
            collapsedIconColor: p.accentText,
            title: Text(
              'Why one more rep?',
              style: SGText.body(
                13,
                weight: FontWeight.w700,
                color: p.accentText,
              ),
            ),
            children: [
              Text(
                'Last session you finished with ${suggested!.rir} reps in reserve. '
                'At the same weight, one more rep would bring that to about ${widget.targetRir}.',
                style: SGText.body(13, color: p.textDim),
              ),
            ],
          ),
        const SizedBox(height: 10),
        DecoratedBox(
          decoration: BoxDecoration(
            color: p.surface,
            border: Border.all(color: p.border),
            borderRadius: BorderRadius.circular(SGRadius.card),
          ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _editingSaved
                            ? 'Edit set ${widget.setIndex + 1}'
                            : 'Set ${widget.setIndex + 1} of ${widget.setCount}',
                        style: SGText.display(17, color: p.text),
                      ),
                    ),
                    Text(
                      _restoredDraft ? 'Draft restored' : 'Actual',
                      style: SGText.body(
                        12,
                        weight: FontWeight.w800,
                        color: p.accentText,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                LayoutBuilder(
                  builder: (context, constraints) => constraints.maxWidth < 260
                      ? Column(
                          children: [
                            weightStepper,
                            const SizedBox(height: 8),
                            repsStepper,
                          ],
                        )
                      : Row(
                          children: [
                            Expanded(child: weightStepper),
                            const SizedBox(width: 8),
                            Expanded(child: repsStepper),
                          ],
                        ),
                ),
                const SizedBox(height: 8),
                _actions(values, save),
                if (_editingSaved && widget.onCancel != null)
                  Align(
                    alignment: Alignment.centerRight,
                    child: SGButton.ghost(
                      label: 'Cancel',
                      onTap: _logging ? null : widget.onCancel,
                    ),
                  ),
                if (_error case final error?)
                  Semantics(
                    liveRegion: true,
                    child: Text(error, style: SGText.body(13, color: p.warn)),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _actions(SetDraft values, VoidCallback? save) {
    final p = pal(context);
    final groupColor = p.accent;
    final ink =
        ThemeData.estimateBrightnessForColor(groupColor) == Brightness.dark
        ? Colors.white
        : p.bg.computeLuminance() < .4
        ? p.bg
        : p.text;
    final height = MediaQuery.textScalerOf(context).scale(16) * 1.4 + 24;
    final rowHeight = height.clamp(48.0, double.infinity);
    if (_showRirPicker) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth < 276 ? 3 : 6;
          return Column(
            children: [
              for (var start = 0; start < 6; start += columns) ...[
                if (start > 0) const SizedBox(height: 6),
                SizedBox(
                  height: rowHeight,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = start; i < start + columns; i++)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 1),
                            child: WorkoutAction(
                              label: 'RIR $i',
                              selected: values.rir == i,
                              color: values.rir == i ? groupColor : p.chipBg,
                              onTap: () => _change((
                                weight: values.weight,
                                reps: values.reps,
                                rir: i,
                              ), closePicker: true),
                              child: Text(
                                '$i',
                                style: SGText.display(
                                  16,
                                  color: values.rir == i ? ink : p.text,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      );
    }
    return SizedBox(
      height: rowHeight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 1,
            child: WorkoutAction(
              label: 'Adjust RIR',
              value: '${values.rir}',
              color: p.chipBg,
              onTap: _logging
                  ? null
                  : () => setState(() => _showRirPicker = true),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'RIR ${values.rir}',
                      style: SGText.body(
                        15,
                        weight: FontWeight.w600,
                        color: p.text,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(Icons.expand_more, size: 18, color: p.textDim),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: _setTextEntry(
              WorkoutAction(
                label: _logging
                    ? 'Saving set ${widget.setIndex + 1}'
                    : '${_editingSaved ? 'Save' : 'Log'} set ${widget.setIndex + 1}',
                color: groupColor,
                onTap: save,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!_logging) ...[
                        Icon(SGIcons.check, size: 20, color: ink),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        _logging
                            ? 'Saving…'
                            : _editingSaved
                            ? 'Save changes'
                            : 'Log set ${widget.setIndex + 1}',
                        style: SGText.body(
                          16,
                          weight: FontWeight.w700,
                          color: ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _setTextEntry(Widget saveAction) {
    if (_logging) return saveAction;
    return Semantics(
      hint: 'Long press to enter a set description',
      onLongPress: _showSetDescription,
      child: GestureDetector(
        excludeFromSemantics: true,
        onLongPress: _showSetDescription,
        child: saveAction,
      ),
    );
  }

  Future<void> _showSetDescription() async {
    if (_logging) return;
    final formKey = GlobalKey<FormState>();
    SetDraft? preview;
    final draft = await showDialog<SetDraft>(
      context: context,
      builder: (dialogContext) {
        void apply() {
          if (formKey.currentState?.validate() ?? false) {
            Navigator.pop(dialogContext, preview);
          }
        }

        return AlertDialog(
          backgroundColor: pal(dialogContext).surface,
          scrollable: true,
          title: const Text('Enter a set description'),
          content: Form(
            key: formKey,
            child: TextFormField(
              autofocus: true,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: 'Set description',
                hintText: '80 kg for 8 at 2 RIR',
                errorMaxLines: 3,
              ),
              validator: (text) {
                try {
                  preview = parseSetDescription(text ?? '');
                  return null;
                } on FormatException catch (error) {
                  return error.message;
                }
              },
              onFieldSubmitted: (_) => apply(),
            ),
          ),
          actions: [
            SGButton.ghost(
              label: 'Cancel',
              onTap: () => Navigator.pop(dialogContext),
            ),
            SGButton.solid(
              label: 'Review set',
              color: widget.group.color,
              onTap: apply,
            ),
          ],
        );
      },
    );
    if (mounted && draft != null && !_logging) {
      _change(draft, closePicker: true);
    }
  }

  Future<void> _handleLogSet(SetDraft values) async {
    if (_logging) return;
    final problem =
        validateSetWeight(values.weight?.toString() ?? '') ??
        validateSetReps(values.reps.toString()) ??
        validateSetRir(values.rir.toString());
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _logging = true;
      _error = null;
    });
    try {
      await widget.onLogSet(values.weight, values.reps, values.rir);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _logging = false);
    }
  }

  static String _fmt(double v) {
    if (v == v.truncateToDouble()) return v.toInt().toString();
    return v.toString();
  }
}

class _SetComparison extends StatelessWidget {
  const _SetComparison({
    required this.label,
    required this.readout,
    this.emphasized = false,
    this.semanticLabel,
  });

  final String label;
  final String readout;
  final bool emphasized;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Semantics(
      label: semanticLabel,
      excludeSemantics: semanticLabel != null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(SGRadius.card),
          border: Border.all(
            color: emphasized
                ? Color.lerp(p.borderStrong, p.accent, .5)!
                : p.border,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: SGText.body(
                12,
                weight: FontWeight.w800,
                color: emphasized ? p.accentText : p.textDim,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              readout,
              style: SGText.body(13, weight: FontWeight.w700, color: p.text),
            ),
          ],
        ),
      ),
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
