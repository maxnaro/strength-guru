import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import '../services/workout_layout.dart';
import '../theme/fitted_font_size.dart';
import '../theme/groups.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_motion.dart';
import '../theme/tokens.dart';
import '../util/set_description.dart';
import 'set_target.dart';
import 'system_text_field.dart';
import 'workout_action.dart';

const _fieldGap = 7.0;
const _fieldPadding = 8.0;
const _caretSpace = 4.0;
const _widestValue = '0000.0';

typedef SetEntryHeader = Widget Function(SetEntryFormState form);

class SetEntryFormKey extends GlobalKey<SetEntryFormState> {
  const SetEntryFormKey(this.day, this.slotId, this.setIndex)
    : super.constructor();

  final DayKey day;
  final String slotId;
  final int setIndex;

  @override
  bool operator ==(Object other) =>
      other is SetEntryFormKey &&
      other.day == day &&
      other.slotId == slotId &&
      other.setIndex == setIndex;

  @override
  int get hashCode => Object.hash(day, slotId, setIndex);
}

class SetEntryForm extends ConsumerStatefulWidget {
  const SetEntryForm({
    super.key,
    required this.request,
    required this.setCount,
    this.draft,
    required this.onDraft,
    this.onCancel,
    required this.onLogSet,
    this.header,
    this.fixedHeight = false,
  });

  final SetTargetRequest request;
  final int setCount;
  final SetInput? draft;
  final ValueChanged<SetInput> onDraft;
  final VoidCallback? onCancel;
  final Future<void> Function(double? weight, int reps, int rir) onLogSet;
  final SetEntryHeader? header;
  final bool fixedHeight;

  @override
  ConsumerState<SetEntryForm> createState() => SetEntryFormState();
}

class SetEntryFormState extends ConsumerState<SetEntryForm> {
  SetInput? _draft;
  late final bool _restoredDraft;
  final _weight = TextEditingController();
  final _reps = TextEditingController();
  final _rir = TextEditingController();
  final _weightInput = GlobalKey();
  final _repsInput = GlobalKey();
  final _rirInput = GlobalKey();
  SetInput? _displayed;
  bool _logging = false;
  String? _error;

  SetTargetRequest get _request => widget.request;

  bool get saving => _logging;

  String? get error => _error;

  String get heading => _request.editingSaved
      ? 'Edit set ${_request.setIndex + 1}'
      : 'Set ${_request.setIndex + 1} of ${widget.setCount}';

  String get _saveLabel => !_request.editingSaved
      ? 'Log set ${_request.setIndex + 1}'
      : widget.header == null
      ? 'Save changes'
      : 'Save set ${_request.setIndex + 1}';

  @override
  void initState() {
    super.initState();
    _draft = widget.draft;
    _restoredDraft = _draft != null;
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
    _display(_draft ?? watchSetTarget(ref, _request).prefill);
    final save = _logging ? null : _handleLogSet;
    if (widget.header case final header?) return _sections(header(this), save);

    return DecoratedBox(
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
                    heading,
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
            _fields(),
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
    );
  }

  Widget _sections(Widget header, VoidCallback? save) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      header,
      _section(
        setFieldsExtent,
        gaps: EdgeInsets.only(bottom: widget.fixedHeight ? 0 : 5),
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          label: '$heading fields',
          child: _fields(),
        ),
      ),
      _section(
        logButtonExtent,
        gaps: const EdgeInsets.only(top: 3, bottom: 8),
        child: _saveActions(save),
      ),
    ],
  );

  Widget _section(
    double extent, {
    required EdgeInsets gaps,
    required Widget child,
  }) {
    final scale = workoutLayoutScale(MediaQuery.textScalerOf(context));
    return SizedBox(
      height: widget.fixedHeight ? extent * scale : null,
      child: Padding(padding: gaps * scale, child: child),
    );
  }

  Widget _fields() => LayoutBuilder(
    builder: (context, bounds) {
      final stacked = !widget.fixedHeight && _stackControls(context, bounds);
      final valueStyle = widget.fixedHeight
          ? _fittedValueStyle(context, (bounds.maxWidth - 2 * _fieldGap) / 3)
          : _valueStyle;
      final fields = [
        _field(
          label: _request.perHand ? 'kg per hand' : 'Weight (kg)',
          controller: _weight,
          inputKey: _weightInput,
          decimal: true,
          stacked: stacked,
          valueStyle: valueStyle,
        ),
        _field(
          label: 'Reps',
          controller: _reps,
          inputKey: _repsInput,
          stacked: stacked,
          valueStyle: valueStyle,
        ),
        _field(
          label: 'RIR',
          controller: _rir,
          inputKey: _rirInput,
          stacked: stacked,
          valueStyle: valueStyle,
        ),
      ];
      if (stacked) return Column(spacing: 10, children: fields);
      final row = Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: _fieldGap,
        children: [for (final field in fields) Expanded(child: field)],
      );
      if (!widget.fixedHeight) return row;
      return Align(alignment: Alignment.topCenter, child: row);
    },
  );

  TextStyle get _valueStyle =>
      SGText.body(22, weight: FontWeight.w800, color: pal(context).text);

  TextStyle _fittedValueStyle(BuildContext context, double fieldWidth) =>
      fitTextStyle(
        context,
        _widestValue,
        Theme.of(context).textTheme.bodyLarge!.merge(_valueStyle),
        Size(fieldWidth - 2 * _fieldPadding - _caretSpace, double.infinity),
        maxLines: 1,
      );

  bool _stackControls(BuildContext context, BoxConstraints bounds) =>
      bounds.maxWidth < 280 || MediaQuery.textScalerOf(context).scale(16) >= 20;

  Widget _saveActions(VoidCallback? save) {
    final p = pal(context);
    final saveButton = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 49),
      child: _setTextEntry(
        WorkoutAction(
          label: _logging ? 'Saving set ${_request.setIndex + 1}' : _saveLabel,
          color: p.accent,
          onTap: save,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Text(
              _logging ? 'Saving…' : _saveLabel,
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
    if (!_request.editingSaved || widget.onCancel == null) return saveButton;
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
    required GlobalKey inputKey,
    required bool stacked,
    required TextStyle valueStyle,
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
      key: inputKey,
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
        style: valueStyle,
        decoration: InputDecoration(
          constraints: BoxConstraints(minHeight: stacked ? 48 : 49),
          isDense: true,
          filled: !stacked,
          fillColor: p.inputBg,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: _fieldPadding,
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
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.fixedHeight)
          FittedBox(fit: BoxFit.scaleDown, child: caption)
        else
          caption,
        const SizedBox(height: 3),
        input,
      ],
    );
  }

  Widget _setTextEntry(Widget saveAction) {
    if (_logging) return saveAction;
    return Semantics(
      hint: 'Long press to enter a set description',
      onLongPress: describeSet,
      child: GestureDetector(
        excludeFromSemantics: true,
        onLongPress: describeSet,
        child: saveAction,
      ),
    );
  }

  Future<void> describeSet() async {
    if (_logging || !mounted) return;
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
              color: _request.group.color,
              onTap: apply,
            ),
          ],
        );
      },
    );
    final draft = await Navigator.of(context, rootNavigator: true).push(route);
    route.completed.whenComplete(description.dispose);
    if (mounted && draft != null && !_logging) {
      _display(setInput(draft));
      _change();
    }
  }

  void discardDraft() => setState(() {
    _draft = null;
    _error = null;
  });

  void showError(String message) => setState(() => _error = message);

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
}
