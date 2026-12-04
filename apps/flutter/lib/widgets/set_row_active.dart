import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../providers.dart';
import '../theme/groups.dart';
import '../theme/tokens.dart';

typedef SetDraft = ({String weight, String reps, String rir});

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
  late final TextEditingController _weight;
  late final TextEditingController _reps;
  late final TextEditingController _rir;
  late final bool _editingSaved;
  late SetDraft _lastText;
  bool _prefilling = false;
  bool _dirty = false;
  bool _logging = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _editingSaved = widget.initialEntry != null;
    _dirty = widget.draft != null;
    _weight = TextEditingController();
    _reps = TextEditingController();
    _rir = TextEditingController();
    final draft = widget.draft;
    if (draft != null) {
      _weight.text = draft.weight;
      _reps.text = draft.reps;
      _rir.text = draft.rir;
    } else {
      _prefill(ref.read(suggestedSetProvider(_suggestionKey)).value);
    }
    _lastText = _text;
    for (final controller in [_weight, _reps, _rir]) {
      controller.addListener(_changed);
    }
  }

  SetDraft get _text =>
      (weight: _weight.text, reps: _reps.text, rir: _rir.text);

  void _changed() {
    final current = _text;
    if (_prefilling || current == _lastText) return;
    _lastText = current;
    _dirty = true;
    widget.onDraft(current);
    if (_error != null) setState(() => _error = null);
  }

  PrevSetKey get _suggestionKey =>
      PrevSetKey(widget.exerciseId, 0, widget.sessionId);

  void _prefill(SetEntry? suggestion) {
    final previous = widget.recentSessionEntry ?? suggestion;
    final saved = widget.initialEntry;
    final weight = saved != null
        ? saved.weight
        : previous?.weight ?? widget.suggestedWeight;
    _prefilling = true;
    _weight.text = weight == null ? '' : _format(weight);
    _reps.text = '${saved?.reps ?? previous?.reps ?? widget.targetReps}';
    _rir.text = '${saved?.rir ?? previous?.rir ?? widget.targetRir}';
    _lastText = _text;
    _prefilling = false;
  }

  @override
  void didUpdateWidget(SetRowActive oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dirty &&
        !_editingSaved &&
        (oldWidget.suggestedWeight != widget.suggestedWeight ||
            oldWidget.targetReps != widget.targetReps ||
            oldWidget.targetRir != widget.targetRir ||
            oldWidget.recentSessionEntry != widget.recentSessionEntry)) {
      _prefill(ref.read(suggestedSetProvider(_suggestionKey)).value);
    }
  }

  @override
  void dispose() {
    _weight.dispose();
    _reps.dispose();
    _rir.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(suggestedSetProvider(_suggestionKey), (_, next) {
      if (!_dirty && !_editingSaved && next.hasValue) _prefill(next.value);
    });
    final p = pal(context);
    return Container(
      color: widget.group.tint(Theme.of(context).brightness),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Set ${widget.setIndex + 1} · Target ${widget.targetReps} reps · RIR ${widget.targetRir}',
            style: SGText.body(13, color: p.text),
          ),
          const SizedBox(height: 8),
          Row(
            spacing: 8,
            children: [
              _field('Kg', _weight, decimal: true),
              _field('Reps', _reps),
              _field('RIR', _rir),
            ],
          ),
          if (_error case final error?)
            Semantics(
              liveRegion: true,
              child: Text(error, style: SGText.body(13, color: p.warn)),
            ),
          FilledButton(
            onPressed: _logging ? null : _logSet,
            child: Text(
              _editingSaved
                  ? 'Save set ${widget.setIndex + 1}'
                  : 'Log set ${widget.setIndex + 1}',
            ),
          ),
          if (widget.onSkip case final skip?)
            TextButton(
              onPressed: _logging ? null : skip,
              child: const Text('Skip set'),
            ),
        ],
      ),
    );
  }

  Widget _field(
    String name,
    TextEditingController controller, {
    bool decimal = false,
  }) {
    return Expanded(
      child: TextField(
        controller: controller,
        keyboardType: TextInputType.numberWithOptions(decimal: decimal),
        decoration: InputDecoration(
          labelText: name,
          border: const OutlineInputBorder(),
        ),
        enabled: !_logging,
        onSubmitted: (_) => _logSet(),
      ),
    );
  }

  Future<void> _logSet() async {
    if (_logging) return;
    final rawWeight = _weight.text.trim();
    final weight = double.tryParse(rawWeight);
    final reps = int.tryParse(_reps.text.trim());
    final rir = int.tryParse(_rir.text.trim());
    String? problem;
    if (rawWeight.isNotEmpty &&
        (weight == null || !weight.isFinite || weight < 0 || weight > 500)) {
      problem = 'Enter a weight between 0 and 500 kg.';
    } else if (reps == null || reps < 1 || reps > 50) {
      problem = 'Enter a whole number of reps between 1 and 50.';
    } else if (rir == null || rir < 0 || rir > 5) {
      problem = 'Enter a whole number for RIR between 0 and 5.';
    }
    if (problem != null || reps == null || rir == null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _logging = true;
      _error = null;
    });
    try {
      await widget.onLogSet(weight, reps, rir);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _logging = false);
    }
  }

  static String _format(double value) =>
      value == value.truncateToDouble() ? '${value.toInt()}' : '$value';
}
