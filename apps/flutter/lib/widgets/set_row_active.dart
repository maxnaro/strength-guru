import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../providers.dart';
import '../theme/groups.dart';
import '../theme/tokens.dart';
import '../theme/sg_atoms.dart';

typedef SetDraft = ({double? weight, int reps, int rir});

class SetRowActive extends ConsumerStatefulWidget {
  final int setIndex;
  final String exerciseId;
  final String? sessionId;
  final int targetReps;
  final int targetRir;
  final double? suggestedWeight;
  final SetEntry? initialEntry;
  final SetEntry? recentSessionEntry;
  final SetDraft? draft;
  final ValueChanged<SetDraft> onDraft;
  final VoidCallback? onSkip;
  final MuscleGroup group;
  final Future<void> Function(double? weight, int reps, int rir) onLogSet;

  const SetRowActive({
    super.key,
    required this.setIndex,
    required this.exerciseId,
    required this.sessionId,
    required this.targetReps,
    required this.targetRir,
    required this.suggestedWeight,
    this.initialEntry,
    this.recentSessionEntry,
    this.draft,
    required this.onDraft,
    this.onSkip,
    required this.group,
    required this.onLogSet,
  });

  @override
  ConsumerState<SetRowActive> createState() => _SetRowActiveState();
}

class _SetRowActiveState extends ConsumerState<SetRowActive> {
  SetDraft? _draft;
  bool _showRirPicker = false;
  bool _logging = false;
  String? _error;

  bool get _editingSaved => widget.initialEntry != null;

  PrevSetKey get _suggestionKey =>
      PrevSetKey(widget.exerciseId, 0, widget.sessionId);

  @override
  void initState() {
    super.initState();
    _draft = widget.draft;
  }

  SetDraft _prefill(SetEntry? suggestion) {
    final saved = widget.initialEntry;
    final previous = widget.recentSessionEntry ?? suggestion;
    return (
      weight: saved != null
          ? saved.weight
          : previous?.weight ?? widget.suggestedWeight,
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
    final brightness = Theme.of(context).brightness;
    final groupColor = widget.group.color;
    final groupTint = widget.group.tint(brightness);

    // Suggested set (first set of last session)
    final suggested = ref.watch(suggestedSetProvider(_suggestionKey)).value;
    final values = _draft ?? _prefill(suggested);
    final hintWeight = suggested?.weight;
    final hintReps = suggested?.reps;
    final hintRir = suggested?.rir;
    final VoidCallback? save = _logging ? null : () => _handleLogSet(values);

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: groupTint,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header row
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: groupColor.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Center(
                  child: Text(
                    '${widget.setIndex + 1}',
                    style: SGText.mono(11, color: groupColor),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Set ${widget.setIndex + 1}',
                style: SGText.body(13, weight: FontWeight.w600, color: p.text),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'TARGET ${widget.targetReps} reps · RIR ${widget.targetRir}',
                  style: SGText.mono(10, color: p.textDim),
                  textAlign: TextAlign.right,
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (suggested != null) ...[
            Text(
              'Last: ${hintWeight != null ? "${_fmt(hintWeight)}kg" : "—"} x '
              '${hintReps ?? "—"} · '
              'RIR ${hintRir ?? "—"}',
              style: SGText.body(
                12,
                color: p.textFaint,
                style: FontStyle.italic,
              ),
            ),
            const SizedBox(height: 10),
          ],
          // Steppers
          Row(
            children: [
              Expanded(
                child: SGStepper(
                  value: values.weight,
                  min: 0,
                  max: 500,
                  step: 2.5,
                  label: 'WEIGHT (KG)',
                  accentColor: groupColor,
                  enabled: !_logging,
                  validateInput: _validateWeight,
                  onClear: () => _change((
                    weight: null,
                    reps: values.reps,
                    rir: values.rir,
                  )),
                  onChanged: (v) => _change((
                    weight: v.toDouble(),
                    reps: values.reps,
                    rir: values.rir,
                  )),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SGStepper(
                  value: values.reps,
                  min: 1,
                  max: 50,
                  step: 1,
                  label: 'REPS',
                  accentColor: groupColor,
                  enabled: !_logging,
                  validateInput: _validateReps,
                  onChanged: (v) => _change((
                    weight: values.weight,
                    reps: v.toInt(),
                    rir: values.rir,
                  )),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // RIR section
          if (!_showRirPicker)
            Row(
              children: [
                InkWell(
                  onTap: _logging
                      ? null
                      : () => setState(() => _showRirPicker = true),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: p.chipBg,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'Adjust RIR',
                      style: SGText.body(13, color: p.textDim),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Semantics(
                    button: true,
                    enabled: !_logging,
                    excludeSemantics: true,
                    onTap: save,
                    label:
                        '${_editingSaved ? 'Save' : 'Log'} set ${widget.setIndex + 1}',
                    child: InkWell(
                      onTap: save,
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: groupColor,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              child: Text(
                                _editingSaved ? 'Save set' : 'Log set',
                                style: SGText.body(
                                  15,
                                  weight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                'RIR ${values.rir}',
                                style: SGText.mono(9, color: Colors.white),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            )
          else
            _RirPicker(
              selectedRir: values.rir,
              targetRir: widget.targetRir,
              groupColor: groupColor,
              onSelect: (rir) => _change((
                weight: values.weight,
                reps: values.reps,
                rir: rir,
              ), closePicker: true),
            ),
          if (_error case final error?)
            Semantics(
              liveRegion: true,
              child: Text(error, style: SGText.body(13, color: p.warn)),
            ),
          if (widget.onSkip case final skip?)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _logging ? null : skip,
                child: Text(
                  'Skip set',
                  style: SGText.body(13, color: p.textDim),
                ),
              ),
            ),
        ],
      ),
    );
  }

  String? _validateWeight(String text) {
    final value = double.tryParse(text);
    if (text.trim().isNotEmpty &&
        (value == null || !value.isFinite || value < 0 || value > 500)) {
      return 'Enter a weight between 0 and 500 kg.';
    }
    return null;
  }

  String? _validateReps(String text) {
    final value = int.tryParse(text.trim());
    if (value == null || value < 1 || value > 50) {
      return 'Enter a whole number of reps between 1 and 50.';
    }
    return null;
  }

  Future<void> _handleLogSet(SetDraft values) async {
    if (_logging) return;
    final problem =
        _validateWeight(values.weight?.toString() ?? '') ??
        _validateReps(values.reps.toString()) ??
        (values.rir < 0 || values.rir > 5
            ? 'Choose an RIR between 0 and 5.'
            : null);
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

class _RirPicker extends StatelessWidget {
  final int selectedRir;
  final int targetRir;
  final Color groupColor;
  final ValueChanged<int> onSelect;

  const _RirPicker({
    required this.selectedRir,
    required this.targetRir,
    required this.groupColor,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('ADJUST RIR', style: SGText.mono(10, color: p.textFaint)),
        const SizedBox(height: 6),
        Row(
          children: List.generate(6, (i) {
            final isPlan = i == targetRir;
            final isSelected = i == selectedRir;
            return Expanded(
              child: Semantics(
                button: true,
                selected: isSelected,
                label: 'RIR $i',
                excludeSemantics: true,
                onTap: () => onSelect(i),
                child: InkWell(
                  onTap: () => onSelect(i),
                  child: Container(
                    margin: EdgeInsets.only(right: i < 5 ? 6 : 0),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? groupColor.withValues(alpha: 0.2)
                          : p.chipBg,
                      borderRadius: BorderRadius.circular(10),
                      border: isPlan
                          ? Border.all(color: groupColor, width: 1.5)
                          : isSelected
                          ? Border.all(color: groupColor, width: 1.5)
                          : null,
                    ),
                    child: Column(
                      children: [
                        Text(
                          '$i',
                          style: SGText.display(
                            16,
                            color: isSelected ? groupColor : p.text,
                          ),
                        ),
                        if (isPlan)
                          Text(
                            'PLAN',
                            style: SGText.mono(7, color: groupColor),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      ],
    );
  }
}
