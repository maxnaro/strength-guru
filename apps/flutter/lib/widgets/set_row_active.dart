import 'package:flutter/material.dart';
import 'package:strength_guru/widgets/system_text_field.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../providers.dart';
import '../services/body_weight_load.dart';
import '../services/guidance_dismissal.dart';
import '../services/set_guidance.dart';
import '../theme/groups.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_motion.dart';
import '../theme/tokens.dart';
import '../util/set_description.dart';
import 'workout_action.dart';

export '../util/set_description.dart' show SetDraft;

typedef SetInput = ({String weight, String reps, String rir});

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
  SetInput? _draft;
  late final bool _restoredDraft;
  final _weight = TextEditingController();
  final _reps = TextEditingController();
  final _rir = TextEditingController();
  SetInput? _displayed;
  bool _showReason = false;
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

  SetInput _input(SetDraft values) => (
    weight: values.weight == null ? '' : _fmt(values.weight!),
    reps: '${values.reps}',
    rir: '${values.rir}',
  );

  SetInput _prefill(SetEntry? suggestion, double? targetWeight) {
    final saved = widget.initialEntry;
    final source = saved ?? suggestion ?? widget.recentSessionEntry;
    return _input((
      weight: source == null && widget.setIndex == 0
          ? widget.suggestedWeight
          : saved == null && suggestion != null
          ? targetWeight
          : source?.weight,
      reps: saved?.reps ?? widget.targetReps,
      rir: saved?.rir ?? widget.targetRir,
    ));
  }

  @override
  void dispose() {
    _weight.dispose();
    _reps.dispose();
    _rir.dispose();
    super.dispose();
  }

  void _display(SetInput values) {
    if (_displayed == values) return;
    _displayed = values;
    _weight.text = values.weight;
    _reps.text = values.reps;
    _rir.text = values.rir;
  }

  void _change() {
    final values = (weight: _weight.text, reps: _reps.text, rir: _rir.text);
    _displayed = values;
    setState(() {
      _draft = values;
      _error = null;
    });
    widget.onDraft(values);
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final suggested = ref.watch(suggestedSetProvider(_suggestionKey)).value;
    final dismissals = ref.watch(dismissedGuidanceProvider).value;
    final dismissed = dismissals?.contains(widget.guidanceKey) ?? false;
    final guided = widget.guidanceEnabled && dismissals != null && !dismissed;
    final evidence = SetEvidence.from(
      ref.watch(exerciseHistoryProvider(_suggestionKey)).value ?? const [],
      setIndex: widget.setIndex,
    );
    final afterDeload = evidence.afterDeload && !widget.deload;
    final basis = afterDeload ? evidence.basis : suggested;
    final now = DateTime.now();
    final bodyWeight = widget.fullBodyWeight && guided && basis != null
        ? watchBodyWeightEstimate(
            ref,
            previous: basis,
            targetReps: widget.targetReps,
            targetRir: widget.targetRir,
            now: now,
          )
        : null;
    final targetWeight = guided && basis != null
        ? suggestedSetLoad(
            previous: basis,
            targetReps: widget.targetReps,
            targetRir: widget.targetRir,
            deload: widget.deload,
            now: now,
            lastTrained: suggested?.loggedAt,
            bodyWeight: bodyWeight,
          )
        : suggested?.weight;
    final values = _draft ?? _prefill(suggested, targetWeight);
    _display(values);
    final previous = widget.initialEntry ?? suggested;
    final previousWeight = previous?.weight;
    final guidance = _editingSaved || !guided
        ? null
        : setGuidance(
            previous: basis,
            targetReps: widget.targetReps,
            targetRir: widget.targetRir,
            deload: widget.deload,
            now: now,
            lastTrained: suggested?.loggedAt,
            afterDeload: afterDeload,
            plateau: evidence.plateau,
            bodyWeight: bodyWeight,
          );
    final previousValue = previous == null
        ? 'No entry'
        : _readout(previousWeight, previous.reps, previous.rir);

    final save = _logging ? null : _handleLogSet;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _SetComparison(
                  label: 'Target',
                  readout: _readout(
                    targetWeight,
                    widget.targetReps,
                    widget.targetRir,
                  ),
                  tint: widget.group.color,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: _SetComparison(
                  label: _editingSaved ? 'Saved' : 'Last session',
                  readout: previousValue,
                  semanticLabel: !_editingSaved && suggested != null
                      ? 'Last: ${previousWeight == null ? "—" : "${_fmt(previousWeight)} $_weightUnit"} x '
                            '${suggested.reps ?? "—"} · RIR ${suggested.rir ?? "—"}'
                      : null,
                ),
              ),
            ],
          ),
        ),
        if (guidance != null) ...[
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: MediaQuery.textScalerOf(context).scale(8),
            runSpacing: MediaQuery.textScalerOf(context).scale(8),
            children: [
              Semantics(
                expanded: _showReason,
                child: _guidanceButton(
                  'Why this target?',
                  icon: _showReason ? Icons.expand_less : Icons.expand_more,
                  onPressed: () => setState(() => _showReason = !_showReason),
                ),
              ),
              if (widget.guidanceKey != null)
                _guidanceButton('Dismiss', onPressed: () => _dismiss(true)),
            ],
          ),
          SGDisclosure(
            open: _showReason,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: Text(guidance, style: SGText.body(14, color: p.textDim)),
            ),
          ),
        ] else if (dismissed && widget.guidanceEnabled && !_editingSaved)
          Align(
            alignment: Alignment.centerLeft,
            child: _guidanceButton(
              'Show suggestion',
              onPressed: () => _dismiss(false),
            ),
          )
        else
          const SizedBox(height: 8),
        DecoratedBox(
          decoration: BoxDecoration(
            color: p.surface,
            border: Border.all(color: p.border),
            borderRadius: BorderRadius.circular(SGRadius.card),
          ),
          child: Padding(
            padding: const EdgeInsets.all(13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _editingSaved
                            ? 'Edit set ${widget.setIndex + 1}'
                            : 'Set ${widget.setIndex + 1} of ${widget.setCount}',
                        style: SGText.display(17, ls: -.51, color: p.text),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _restoredDraft ? 'DRAFT RESTORED' : 'ACTUAL',
                        style: SGText.mono(
                          12,
                          weight: FontWeight.w800,
                          ls: 1.44,
                          color: p.accentText,
                        ),
                        textAlign: TextAlign.end,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                LayoutBuilder(
                  builder: (context, bounds) {
                    final stacked = _stackControls(context, bounds);
                    final fields = [
                      _field(
                        label: widget.perHand ? 'kg per hand' : 'Weight (kg)',
                        controller: _weight,
                        decimal: true,
                        stacked: stacked,
                      ),
                      _field(
                        label: 'Reps',
                        controller: _reps,
                        stacked: stacked,
                      ),
                      _field(label: 'RIR', controller: _rir, stacked: stacked),
                    ];
                    if (stacked) return Column(spacing: 10, children: fields);
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      spacing: 7,
                      children: [
                        for (final field in fields) Expanded(child: field),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 8),
                _saveActions(save),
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

  Widget _guidanceButton(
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

  Future<void> _dismiss(bool dismissed) async {
    try {
      await ref
          .read(dismissedGuidanceProvider.notifier)
          .setDismissed(widget.guidanceKey!, dismissed);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  bool _stackControls(BuildContext context, BoxConstraints bounds) =>
      bounds.maxWidth < 280 || MediaQuery.textScalerOf(context).scale(16) >= 20;

  Widget _saveActions(VoidCallback? save) {
    final p = pal(context);
    final saveButton = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 49),
      child: _setTextEntry(
        WorkoutAction(
          label: _logging
              ? 'Saving set ${widget.setIndex + 1}'
              : _editingSaved
              ? 'Save changes'
              : 'Log set ${widget.setIndex + 1}',
          color: p.accent,
          onTap: save,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Text(
              _logging
                  ? 'Saving…'
                  : _editingSaved
                  ? 'Save changes'
                  : 'Log set ${widget.setIndex + 1}',
              textAlign: TextAlign.center,
              style: SGText.body(
                16,
                weight: FontWeight.w900,
                color: p.onAccent,
              ),
            ),
          ),
        ),
      ),
    );
    if (!_editingSaved || widget.onCancel == null) return saveButton;
    final cancelButton = OutlinedButton(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        backgroundColor: p.inputBg,
        foregroundColor: p.text,
        side: BorderSide(color: p.border),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SGRadius.btn),
        ),
      ),
      onPressed: _logging ? null : widget.onCancel,
      child: Text('Cancel', style: SGText.body(14, weight: FontWeight.w800)),
    );
    return LayoutBuilder(
      builder: (context, bounds) {
        if (_stackControls(context, bounds)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 7,
            children: [saveButton, cancelButton],
          );
        }
        return Row(
          spacing: 7,
          children: [
            Expanded(child: saveButton),
            cancelButton,
          ],
        );
      },
    );
  }

  Widget _field({
    required String label,
    required TextEditingController controller,
    required bool stacked,
    bool decimal = false,
  }) {
    final p = pal(context);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(SGRadius.card),
      borderSide: BorderSide(color: p.border),
    );
    final caption = ExcludeSemantics(
      child: Text(
        label,
        style: SGText.body(
          stacked ? 16 : 12,
          weight: FontWeight.w700,
          color: p.textDim,
        ),
      ),
    );
    final input = Semantics(
      label: label,
      child: TextField(
        key: ValueKey(label),
        controller: controller,
        enabled: !_logging,
        keyboardType: TextInputType.numberWithOptions(decimal: decimal),
        textInputAction: identical(controller, _rir)
            ? TextInputAction.done
            : TextInputAction.next,
        onChanged: (_) => _change(),
        textAlign: stacked ? TextAlign.end : TextAlign.start,
        style: SGText.body(22, weight: FontWeight.w800, color: p.text),
        decoration: InputDecoration(
          constraints: BoxConstraints(minHeight: stacked ? 48 : 49),
          isDense: true,
          filled: !stacked,
          fillColor: p.inputBg,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 10,
          ),
          border: stacked ? InputBorder.none : border,
          enabledBorder: stacked ? InputBorder.none : border,
          disabledBorder: stacked ? InputBorder.none : border,
          focusedBorder: border.copyWith(
            borderSide: BorderSide(color: p.accent, width: 2),
          ),
        ),
      ),
    );
    if (stacked) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: p.inputBg,
          border: Border.all(color: p.border),
          borderRadius: BorderRadius.circular(SGRadius.card),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 62),
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 12),
            child: Row(
              children: [
                Expanded(child: caption),
                Expanded(child: input),
              ],
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [caption, const SizedBox(height: 3), input],
    );
  }

  String get _weightUnit => widget.perHand ? 'kg per hand' : 'kg';

  String _readout(double? weight, int? reps, int? rir) =>
      '${weight == null ? '${reps ?? '—'} reps' : '${_fmt(weight)} $_weightUnit × ${reps ?? '—'}'} · ${rir ?? '—'} RIR';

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
    final description = TextEditingController();
    SetDraft? preview;
    final route = DialogRoute<SetDraft>(
      context: context,
      animationStyle: SGMotion.dialog(context),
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
            child: FormField<String>(
              builder: (field) => SystemTextField(
                controller: description,
                style: SGText.body(16, color: pal(dialogContext).text),
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'Set description',
                  hintText: '80 kg for 8 at 2 RIR',
                  errorMaxLines: 3,
                  errorText: field.errorText,
                ),
                onChanged: field.didChange,
                onSubmitted: (_) => apply(),
              ),
              validator: (text) {
                try {
                  preview = parseSetDescription(text ?? '');
                  return null;
                } on FormatException catch (error) {
                  return error.message;
                }
              },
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
    final draft = await Navigator.of(context, rootNavigator: true).push(route);
    route.completed.whenComplete(description.dispose);
    if (mounted && draft != null && !_logging) {
      _display(_input(draft));
      _change();
    }
  }

  Future<void> _handleLogSet() async {
    if (_logging) return;
    final problem =
        validateSetWeight(_weight.text) ??
        validateSetReps(_reps.text) ??
        validateSetRir(_rir.text);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _logging = true;
      _error = null;
    });
    try {
      await widget.onLogSet(
        double.tryParse(_weight.text),
        int.parse(_reps.text),
        int.parse(_rir.text),
      );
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
    this.tint,
    this.semanticLabel,
  });

  final String label;
  final String readout;
  final Color? tint;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Semantics(
      label: semanticLabel,
      excludeSemantics: semanticLabel != null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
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
            Text(
              label.toUpperCase(),
              style: SGText.mono(
                12,
                weight: FontWeight.w800,
                ls: 1.44,
                color: tint == null ? p.textDim : p.readableGroupColor(tint!),
              ),
            ),
            const SizedBox(height: 4),
            Text(readout, style: SGText.display(14, ls: -.28, color: p.text)),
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
