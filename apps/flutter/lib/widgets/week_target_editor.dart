import 'package:flutter/material.dart';

import '../theme/groups.dart';
import '../theme/sg_atoms.dart';
import '../theme/tokens.dart';

class WeekTargetEditor extends StatefulWidget {
  const WeekTargetEditor({
    super.key,
    required this.exerciseName,
    required this.group,
    required this.weekIdx,
    required this.reps,
    required this.rir,
    required this.defaultRir,
    required this.hasLaterTargets,
    required this.onSave,
  });

  const WeekTargetEditor.fixedSets({
    super.key,
    required this.exerciseName,
    required this.group,
    required this.weekIdx,
    required this.reps,
    required this.rir,
    required this.onSave,
  }) : defaultRir = 2,
       hasLaterTargets = null;

  final String exerciseName;
  final MuscleGroup group;
  final int weekIdx;
  final List<int> reps;
  final List<int> rir;
  final int defaultRir;
  final Future<bool> Function(List<int> reps, List<int> rir)? hasLaterTargets;
  final Future<void> Function(List<int> reps, List<int> rir, bool forward)
  onSave;

  @override
  State<WeekTargetEditor> createState() => _WeekTargetEditorState();
}

class _WeekTargetEditorState extends State<WeekTargetEditor> {
  late List<int> _reps = List.of(widget.reps);
  late List<int> _rir = List.of(widget.rir);
  bool _saving = false;

  bool get _isCurrent => ModalRoute.isCurrentOf(context) == true;

  Future<void> _apply({required bool forward}) async {
    if (_saving) return;
    setState(() => _saving = true);
    final reps = List.of(_reps);
    final rir = List.of(_rir);
    try {
      final checkLaterTargets = widget.hasLaterTargets;
      if (forward &&
          checkLaterTargets != null &&
          await checkLaterTargets(reps, rir)) {
        if (!mounted || !_isCurrent) return;
        final overwrite = await showSGConfirmation(
          context,
          title: 'Replace later week targets?',
          message:
              'Applying from week ${widget.weekIdx + 1} will replace existing targets for ${widget.exerciseName} in later weeks.',
          confirmLabel: 'Replace targets',
        );
        if (overwrite != true) return;
      }
      if (!mounted || !_isCurrent) return;
      await widget.onSave(reps, rir, forward);
      if (mounted && _isCurrent) Navigator.of(context).pop();
    } catch (_) {
      if (!mounted || !_isCurrent) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not save targets. Please try again.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _updateSets(int count) {
    setState(() {
      if (count > _reps.length) {
        final lastReps = _reps.lastOrNull ?? 8;
        final lastRir = _rir.lastOrNull ?? widget.defaultRir;
        _reps.addAll(List.filled(count - _reps.length, lastReps));
        _rir.addAll(List.filled(count - _rir.length, lastRir));
      } else if (count < _reps.length) {
        _reps = _reps.take(count).toList();
        _rir = _rir.take(count).toList();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final groupColor = widget.group.color;
    final allSame =
        _reps.every((r) => r == _reps.first) &&
        _rir.every((r) => r == _rir.first);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            SGGroupDot(widget.group, size: 8),
            const SizedBox(width: 6),
            Text(
              'WEEK ${widget.weekIdx + 1}',
              style: SGText.mono(11, color: p.textDim),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(widget.exerciseName, style: SGText.display(20, color: p.text)),
        const SizedBox(height: 16),
        if (widget.hasLaterTargets != null) ...[
          SGStepper(
            enabled: !_saving,
            value: _reps.length,
            min: 1,
            max: 10,
            step: 1,
            label: 'SETS',
            accentColor: groupColor,
            onChanged: (v) => _updateSets(v.toInt()),
          ),
          const SizedBox(height: 16),
        ],
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              children: [
                for (int i = 0; i < _reps.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 44,
                          child: Text(
                            'SET ${i + 1}',
                            style: SGText.mono(10, color: p.textFaint),
                          ),
                        ),
                        Expanded(
                          child: SGStepper(
                            enabled: !_saving,
                            value: _reps[i],
                            min: 1,
                            max: 99,
                            step: 1,
                            label: 'REPS',
                            accentColor: groupColor,
                            onChanged: (v) =>
                                setState(() => _reps[i] = v.toInt()),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: SGStepper(
                            enabled: !_saving,
                            value: _rir[i],
                            min: 0,
                            max: 5,
                            step: 1,
                            label: 'RIR',
                            accentColor: groupColor,
                            onChanged: (v) =>
                                setState(() => _rir[i] = v.toInt()),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (_reps.length > 1 && !allSame)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SGButton.ghost(
              label: 'Match all sets to set 1',
              color: p.textDim,
              fullWidth: true,
              onTap: _saving
                  ? null
                  : () => setState(() {
                      _reps = List.filled(
                        _reps.length,
                        _reps.first,
                        growable: true,
                      );
                      _rir = List.filled(
                        _rir.length,
                        _rir.first,
                        growable: true,
                      );
                    }),
            ),
          ),
        const SizedBox(height: 20),
        if (widget.hasLaterTargets != null) ...[
          SGButton.ghost(
            label: 'Apply from week ${widget.weekIdx + 1}',
            color: p.textDim,
            fullWidth: true,
            onTap: _saving ? null : () => _apply(forward: true),
          ),
          const SizedBox(height: 10),
        ],
        SGButton.solid(
          label: 'Done',
          color: groupColor,
          fullWidth: true,
          onTap: _saving ? null : () => _apply(forward: false),
        ),
      ],
    );
  }
}
