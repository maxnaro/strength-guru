import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../db/queries.dart';
import '../providers.dart';
import '../services/athlete_profile.dart';
import '../services/exercise_alternatives.dart';
import '../theme/groups.dart';
import '../theme/tokens.dart';
import '../theme/sg_atoms.dart';
import 'exercise_picker.dart';

final _profileProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(athleteProfileStoreProvider).read(),
);

final _exerciseHistoryProvider = StreamProvider.autoDispose((ref) {
  final db = ref.watch(dbProvider);
  return db
      .customSelect(
        'SELECT exercise_id, MAX(logged_at) AS last_done FROM set_entries '
        'WHERE done = 1 GROUP BY exercise_id',
        readsFrom: {db.setEntries},
      )
      .watch()
      .map(
        (rows) => {
          for (final row in rows)
            row.read<String>('exercise_id'):
                row.readNullable<DateTime>('last_done'),
        },
      );
});

enum SwapScope { sessionOnly, weekForward }

class SwapMenu extends ConsumerStatefulWidget {
  final Exercise currentExercise;
  final String slotId;
  final DayKey dayKey;
  final Mesocycle meso;
  final ValueChanged<String> onSwapped;
  final VoidCallback onCancel;

  const SwapMenu({
    super.key,
    required this.currentExercise,
    required this.slotId,
    required this.dayKey,
    required this.meso,
    required this.onSwapped,
    required this.onCancel,
  });

  @override
  ConsumerState<SwapMenu> createState() => _SwapMenuState();
}

class _SwapMenuState extends ConsumerState<SwapMenu> {
  SwapScope _scope = SwapScope.sessionOnly;
  bool _swapping = false;
  String? _error;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final currentGroup = MuscleGroupX.fromString(widget.currentExercise.group);

    final exercises = ref.watch(allExercisesProvider).value ?? const [];
    final profile = ref.watch(_profileProvider).value;
    final history = ref.watch(_exerciseHistoryProvider).value ?? const {};
    final plan = ref.watch(dayPlanProvider(widget.dayKey)).value ?? const [];
    final alternatives = profile == null ? const <ExerciseAlternative>[] : rankExerciseAlternatives(
      current: widget.currentExercise,
      exercises: exercises,
      profile: profile,
      history: history,
      plannedIds: plan.map((item) => item.exerciseId).toSet(),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Swap ${widget.currentExercise.name}',
          style: SGText.display(20, color: p.text),
        ),
        const Text('Sets already logged stay as they are.'),
        if (_error case final error?)
          Text(error, style: SGText.body(13, color: p.warn)),
        const SizedBox(height: 12),
        _ScopeToggle(
          selected: _scope,
          onChanged: (s) => setState(() => _scope = s),
          palette: p,
        ),
        const SizedBox(height: 16),
        ExercisePicker(
          defaultGroup: currentGroup,
          excludeIds: {widget.currentExercise.id},
          showLastDone: true,
          alternatives: alternatives,
          onSelected: _handleSwap,
        ),
        const SizedBox(height: 16),
        SGButton.ghost(
          label: 'Cancel',
          fullWidth: true,
          onTap: _swapping ? null : widget.onCancel,
        ),
      ],
    );
  }

  Future<void> _handleSwap(Exercise newExercise) async {
    if (_swapping) return;
    final scope = _scope;
    setState(() {
      _swapping = true;
      _error = null;
    });
    try {
      await _swap(newExercise, scope);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _swapping = false);
    }
  }

  Future<void> _swap(Exercise newExercise, SwapScope scope) async {
    final db = ref.read(dbProvider);
    final key = widget.dayKey;

    // 1. Create a NEW slot for the new exercise
    final newSlot = await db.createExerciseSlot(widget.meso.id, newExercise.id);

    // 2. Baseline targets from the old slot
    final oldTarget = await db.getWeekTarget(
      widget.meso.id,
      key.weekIdx,
      widget.slotId,
    );
    if (oldTarget != null) {
      if (scope == SwapScope.sessionOnly) {
        await db.upsertWeekTarget(
          mesoId: widget.meso.id,
          weekIdx: key.weekIdx,
          slotId: newSlot.id,
          reps: oldTarget.reps,
          rir: oldTarget.rir,
        );
      } else {
        await db.applyWeekTargetForward(
          mesoId: widget.meso.id,
          fromWeekIdx: key.weekIdx,
          numWeeks: widget.meso.numWeeks,
          slotId: newSlot.id,
          reps: oldTarget.reps,
          rir: oldTarget.rir,
        );
      }
    }

    // 3. Fetch current slot list for this day and swap the ID
    final currentItems = await ref.read(dayPlanProvider(key).future);
    final newSlotIds = currentItems
        .map(
          (item) => item.slot.id == widget.slotId ? newSlot.id : item.slot.id,
        )
        .toList();

    if (scope == SwapScope.sessionOnly) {
      await db.setDayOverride(key.mesoId, key.weekIdx, key.dayIdx, newSlotIds);
    } else {
      await db.setWeekForwardOverride(
        key.mesoId,
        key.weekIdx,
        widget.meso.numWeeks,
        key.dayIdx,
        newSlotIds,
      );
      if (key.weekIdx == 0) {
        await db.setDayOverride(key.mesoId, -1, key.dayIdx, newSlotIds);
      }
    }

    if (scope == SwapScope.sessionOnly) {
      ref.invalidate(dayPlanProvider(key));
      ref.invalidate(weekTargetsProvider(WeekKey(key.mesoId, key.weekIdx)));
    } else {
      // Invalidate the timeline program view
      ref.invalidate(
        programDayExercisesProvider(ProgramDayKey(key.mesoId, key.dayIdx)),
      );

      // Invalidate all forward weeks
      for (int w = key.weekIdx; w < widget.meso.numWeeks; w++) {
        ref.invalidate(dayPlanProvider(DayKey(key.mesoId, w, key.dayIdx)));
        ref.invalidate(weekTargetsProvider(WeekKey(key.mesoId, w)));
      }
    }

    if (mounted) {
      widget.onSwapped(newSlot.id);
    }
  }
}

// ── Sub-widgets ───────────────────────────────────────────────────────────────

class _ScopeToggle extends StatelessWidget {
  final SwapScope selected;
  final ValueChanged<SwapScope> onChanged;
  final SGPalette palette;

  const _ScopeToggle({
    required this.selected,
    required this.onChanged,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: palette.chipBg,
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(4),
      child: Row(
        children: [
          _ToggleItem(
            label: 'This session',
            selected: selected == SwapScope.sessionOnly,
            palette: palette,
            onTap: () => onChanged(SwapScope.sessionOnly),
          ),
          _ToggleItem(
            label: 'Rest of plan',
            selected: selected == SwapScope.weekForward,
            palette: palette,
            onTap: () => onChanged(SwapScope.weekForward),
          ),
        ],
      ),
    );
  }
}

class _ToggleItem extends StatelessWidget {
  final String label;
  final bool selected;
  final SGPalette palette;
  final VoidCallback onTap;

  const _ToggleItem({
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected ? palette.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Center(
            child: Text(
              label,
              style: SGText.body(
                13,
                weight: FontWeight.w600,
                color: selected ? palette.text : palette.textDim,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
