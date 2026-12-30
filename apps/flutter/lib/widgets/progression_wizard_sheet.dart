import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../db/queries.dart';
import '../providers.dart';
import '../theme/groups.dart';
import '../theme/sg_atoms.dart';
import '../theme/tokens.dart';

void showExerciseProgressionWizard(
  BuildContext context, {
  required String mesoId,
  required int numWeeks,
  required List<int> weeks,
  required String slotId,
  required String exerciseName,
  required MuscleGroup group,
  WeekTarget? initialTarget,
  Set<int> deloadWeeks = const {},
}) {
  showSGSheet<void>(
    context,
    isScrollControlled: true,
    maxHeightFraction: 0.92,
    child: ExerciseProgressionSheet(
      mesoId: mesoId,
      numWeeks: numWeeks,
      weeks: weeks,
      slotId: slotId,
      exerciseName: exerciseName,
      group: group,
      initialTarget: initialTarget,
      deloadWeeks: deloadWeeks,
    ),
  );
}

class _SetConfig {
  int startReps;
  int startRir;
  int endReps;
  int endRir;

  _SetConfig({
    required this.startReps,
    required this.startRir,
    int? endReps,
    int? endRir,
  }) : endReps = endReps ?? startReps,
       endRir = endRir ?? startRir;

  _SetConfig copyWith({
    int? startReps,
    int? startRir,
    int? endReps,
    int? endRir,
  }) => _SetConfig(
    startReps: startReps ?? this.startReps,
    startRir: startRir ?? this.startRir,
    endReps: endReps ?? this.endReps,
    endRir: endRir ?? this.endRir,
  );
}

int _progIdx(int weekIdx, Set<int> deloadWeeks) {
  var idx = 0;
  for (var w = 0; w < weekIdx; w++) {
    if (!deloadWeeks.contains(w)) idx++;
  }
  return idx;
}

int _lerp(int start, int end, int idx, int n, int lo, int hi) {
  if (n <= 1) return start.clamp(lo, hi);
  return (start + idx * (end - start) / (n - 1)).round().clamp(lo, hi);
}

int _repsAt(int startR, int endR, int progIdx, int numRepsWeeks) =>
    _lerp(startR, endR, progIdx ~/ 2 + 1, numRepsWeeks + 1, 1, 99);

int _rirAt(int startR, int endR, int progIdx, int numRirWeeks) {
  if (numRirWeeks == 0) return startR.clamp(0, 5);
  return _lerp(startR, endR, (progIdx + 1) ~/ 2, numRirWeeks + 1, 0, 5);
}

int _effectiveReps(
  _SetConfig config,
  int weekIdx,
  Set<int> deloadWeeks,
  int numActive,
) {
  final numRepsWeeks = (numActive + 1) ~/ 2;
  final isDeload = deloadWeeks.contains(weekIdx);
  final pIdx = _progIdx(weekIdx, deloadWeeks);
  final progIdx = isDeload ? (pIdx - 1).clamp(0, numActive - 1) : pIdx;
  return _repsAt(config.startReps, config.endReps, progIdx, numRepsWeeks);
}

int _effectiveRir(
  _SetConfig config,
  int weekIdx,
  Set<int> deloadWeeks,
  int numActive,
) {
  if (deloadWeeks.contains(weekIdx)) return 4;
  final numRirWeeks = numActive - (numActive + 1) ~/ 2;
  final pIdx = _progIdx(weekIdx, deloadWeeks);
  final prevWasDeload = weekIdx > 0 && deloadWeeks.contains(weekIdx - 1);
  final progIdx = prevWasDeload ? (pIdx - 1).clamp(0, numActive - 1) : pIdx;
  return _rirAt(config.startRir, config.endRir, progIdx, numRirWeeks);
}

class ExerciseProgressionSheet extends ConsumerStatefulWidget {
  final String mesoId;
  final int numWeeks;
  final List<int> weeks;
  final String slotId;
  final String exerciseName;
  final MuscleGroup group;
  final WeekTarget? initialTarget;
  final Set<int> deloadWeeks;

  const ExerciseProgressionSheet({
    super.key,
    required this.mesoId,
    required this.numWeeks,
    required this.weeks,
    required this.slotId,
    required this.exerciseName,
    required this.group,
    required this.initialTarget,
    this.deloadWeeks = const {},
  });

  @override
  ConsumerState<ExerciseProgressionSheet> createState() =>
      _ExerciseProgressionSheetState();
}

class _ExerciseProgressionSheetState
    extends ConsumerState<ExerciseProgressionSheet> {
  late List<_SetConfig> _sets;
  bool _applying = false;

  late final _deloadPositions = {
    for (final (position, week) in widget.weeks.indexed)
      if (widget.deloadWeeks.contains(week)) position,
  };

  int get _numActive => (widget.weeks.length - _deloadPositions.length).clamp(
    1,
    widget.weeks.length,
  );

  int get _firstActiveWeek =>
      widget.weeks.firstWhere(
        (week) => !widget.deloadWeeks.contains(week),
        orElse: () => widget.weeks.first,
      ) +
      1;

  /// One active week has no finish of its own.
  List<_SetConfig> get _arc => _numActive > 1
      ? _sets
      : [
          for (final set in _sets)
            _SetConfig(startReps: set.startReps, startRir: set.startRir),
        ];

  int get _lastActiveWeek =>
      (widget.weeks.lastWhereOrNull(
            (week) => !widget.deloadWeeks.contains(week),
          ) ??
          widget.weeks.first) +
      1;

  @override
  void initState() {
    super.initState();
    final t = widget.initialTarget;
    if (t != null && t.reps.isNotEmpty) {
      _sets = List.generate(
        t.reps.length,
        (i) => _SetConfig(
          startReps: t.reps[i],
          startRir: t.rir.length > i ? t.rir[i] : 3,
        ),
      );
    } else {
      _sets = [_SetConfig(startReps: 8, startRir: 3)];
    }
  }

  Future<void> _apply() async {
    setState(() => _applying = true);
    try {
      final db = ref.read(dbProvider);
      await db.applyExerciseProgression(
        mesoId: widget.mesoId,
        numWeeks: widget.numWeeks,
        slotId: widget.slotId,
        sets: _arc
            .map(
              (s) => (
                startReps: s.startReps,
                startRir: s.startRir,
                endReps: s.endReps,
                endRir: s.endRir,
              ),
            )
            .toList(),
        deloadWeeks: widget.deloadWeeks,
      );
      for (var w = 0; w < widget.numWeeks; w++) {
        ref.invalidate(weekTargetsProvider(WeekKey(widget.mesoId, w)));
      }
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final groupColor = widget.group.color;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            SGGroupDot(widget.group, size: 8),
            const SizedBox(width: 6),
            const SGSectionLabel('Progression arc'),
          ],
        ),
        const SizedBox(height: 6),
        Text(widget.exerciseName, style: SGText.display(20, color: p.text)),
        const SizedBox(height: 20),

        Text('Working sets', style: SGText.display(15, color: p.text)),
        const SizedBox(height: 10),
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              children: [
                for (int i = 0; i < _sets.length; i++)
                  _SetRow(
                    index: i,
                    config: _sets[i],
                    firstActiveWeek: _firstActiveWeek,
                    lastActiveWeek: _lastActiveWeek,
                    groupColor: groupColor,
                    palette: p,
                    canDelete: _sets.length > 1,
                    onDelete: () => setState(() => _sets.removeAt(i)),
                    onChanged: (updated) => setState(() => _sets[i] = updated),
                  ),
                const SizedBox(height: 8),
                SGButton.ghost(
                  label: '+ Add set',
                  color: p.textDim,
                  onTap: () => setState(
                    () => _sets.add(
                      _SetConfig(
                        startReps: _sets.last.startReps,
                        startRir: _sets.last.startRir,
                        endReps: _sets.last.endReps,
                        endRir: _sets.last.endRir,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),

                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Preview',
                    style: SGText.display(15, color: p.text),
                  ),
                ),
                const SizedBox(height: 8),
                _ProgressionPreview(
                  weeks: widget.weeks,
                  numActive: _numActive,
                  sets: _arc,
                  groupColor: groupColor,
                  palette: p,
                  deloadPositions: _deloadPositions,
                ),
                const SizedBox(height: 20),
                SGButton.solid(
                  label: _applying ? 'Applying…' : 'Apply arc',
                  color: groupColor,
                  fullWidth: true,
                  onTap: _applying ? null : _apply,
                ),
                const SizedBox(height: 4),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SetRow extends StatelessWidget {
  final int index;
  final _SetConfig config;
  final int firstActiveWeek;
  final int lastActiveWeek;
  final Color groupColor;
  final SGPalette palette;
  final bool canDelete;
  final VoidCallback onDelete;
  final ValueChanged<_SetConfig> onChanged;

  const _SetRow({
    required this.index,
    required this.config,
    required this.firstActiveWeek,
    required this.lastActiveWeek,
    required this.groupColor,
    required this.palette,
    required this.canDelete,
    required this.onDelete,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.chipBg,
        borderRadius: BorderRadius.circular(SGRadius.card),
        border: Border.all(color: palette.border, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SGSectionLabel('Set ${index + 1}'),
              const Spacer(),
              if (canDelete)
                GestureDetector(
                  onTap: onDelete,
                  child: Icon(Icons.close, size: 16, color: palette.textFaint),
                ),
            ],
          ),
          const SizedBox(height: 10),

          SGSectionLabel('Start · W$firstActiveWeek'),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: SGStepper(
                  value: config.startReps,
                  min: 1,
                  max: 99,
                  step: 1,
                  label: 'REPS',
                  accentColor: groupColor,
                  onChanged: (v) =>
                      onChanged(config.copyWith(startReps: v.toInt())),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SGStepper(
                  value: config.startRir,
                  min: 0,
                  max: 5,
                  step: 1,
                  label: 'RIR',
                  accentColor: groupColor,
                  onChanged: (v) =>
                      onChanged(config.copyWith(startRir: v.toInt())),
                ),
              ),
            ],
          ),
          if (firstActiveWeek != lastActiveWeek) ...[
            const SizedBox(height: 10),
            SGSectionLabel('Finish · W$lastActiveWeek'),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: SGStepper(
                    value: config.endReps,
                    min: 1,
                    max: 99,
                    step: 1,
                    label: 'REPS',
                    accentColor: groupColor,
                    onChanged: (v) =>
                        onChanged(config.copyWith(endReps: v.toInt())),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SGStepper(
                    value: config.endRir,
                    min: 0,
                    max: 5,
                    step: 1,
                    label: 'RIR',
                    accentColor: groupColor,
                    onChanged: (v) =>
                        onChanged(config.copyWith(endRir: v.toInt())),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ProgressionPreview extends StatelessWidget {
  final List<int> weeks;
  final int numActive;
  final List<_SetConfig> sets;
  final Color groupColor;
  final SGPalette palette;
  final Set<int> deloadPositions;

  const _ProgressionPreview({
    required this.weeks,
    required this.numActive,
    required this.sets,
    required this.groupColor,
    required this.palette,
    required this.deloadPositions,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: List.generate(weeks.length, (position) {
          final isDeload = deloadPositions.contains(position);
          return Container(
            margin: const EdgeInsets.only(right: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: palette.chipBg,
              borderRadius: BorderRadius.circular(SGRadius.card),
              border: Border.all(
                color: isDeload
                    ? palette.warn.withValues(alpha: 0.4)
                    : palette.border,
                width: 0.5,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'W${weeks[position] + 1}',
                      style: SGText.mono(11, color: palette.textFaint),
                    ),
                    if (isDeload) ...[
                      const SizedBox(width: 4),
                      Text('DL', style: SGText.mono(11, color: palette.warn)),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                for (int i = 0; i < sets.length; i++) ...[
                  if (i > 0) const SizedBox(height: 2),
                  _WeekSetChip(
                    setIdx: i,
                    weekIdx: position,
                    config: sets[i],
                    numActive: numActive,
                    groupColor: groupColor,
                    palette: palette,
                    deloadWeeks: deloadPositions,
                  ),
                ],
              ],
            ),
          );
        }),
      ),
    );
  }
}

class _WeekSetChip extends StatelessWidget {
  final int setIdx;
  final int weekIdx;
  final _SetConfig config;
  final int numActive;
  final Color groupColor;
  final SGPalette palette;
  final Set<int> deloadWeeks;

  const _WeekSetChip({
    required this.setIdx,
    required this.weekIdx,
    required this.config,
    required this.numActive,
    required this.groupColor,
    required this.palette,
    this.deloadWeeks = const {},
  });

  @override
  Widget build(BuildContext context) {
    final reps = _effectiveReps(config, weekIdx, deloadWeeks, numActive);
    final rir = _effectiveRir(config, weekIdx, deloadWeeks, numActive);
    final isDeload = deloadWeeks.contains(weekIdx);
    final hasProgression =
        config.startReps != config.endReps || config.startRir != config.endRir;
    final valueColor = isDeload
        ? palette.warn
        : (hasProgression ? groupColor : palette.textDim);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'S${setIdx + 1} ',
          style: SGText.mono(11, color: palette.textFaint),
        ),
        Text(
          '$reps@$rir',
          style: SGText.body(
            12,
            color: valueColor,
            weight: (hasProgression || isDeload)
                ? FontWeight.w600
                : FontWeight.normal,
          ),
        ),
      ],
    );
  }
}
