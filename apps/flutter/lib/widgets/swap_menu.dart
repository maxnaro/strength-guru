import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../db/queries.dart';
import '../providers.dart';
import '../services/athlete_profile.dart';
import '../services/exercise_alternatives.dart';
import '../theme/groups.dart';
import '../theme/tokens.dart';
import '../theme/sg_forms.dart';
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
            row.read<String>('exercise_id'): row.readNullable<DateTime>(
              'last_done',
            ),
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

  const SwapMenu({
    super.key,
    required this.currentExercise,
    required this.slotId,
    required this.dayKey,
    required this.meso,
    required this.onSwapped,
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
    final currentGroup = MuscleGroupX.fromString(widget.currentExercise.group);

    final exercises = ref.watch(allExercisesProvider).value ?? const [];
    final profile = ref.watch(_profileProvider).value;
    final history = ref.watch(_exerciseHistoryProvider).value ?? const {};
    final plan = ref.watch(dayPlanProvider(widget.dayKey)).value ?? const [];
    final alternatives = profile == null
        ? const <ExerciseAlternative>[]
        : rankExerciseAlternatives(
            current: widget.currentExercise,
            exercises: exercises,
            profile: profile,
            history: history,
            plannedIds: plan.map((item) => item.exerciseId).toSet(),
          );

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(child: _header(context)),
        ExercisePicker(
          defaultGroup: currentGroup,
          excludeIds: {widget.currentExercise.id},
          showLastDone: true,
          alternatives: alternatives,
          onSelected: _handleSwap,
        ),
      ],
    );
  }

  Widget _header(BuildContext context) {
    final p = pal(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Swap ${widget.currentExercise.name}',
            style: SGText.display(20, color: p.text),
          ),
        ),
        Text(
          'Sets already logged stay as they are.',
          style: SGText.body(14, color: p.textDim),
        ),
        if (_error case final error?)
          Text(error, style: SGText.body(13, color: p.warn)),
        const SizedBox(height: 12),
        SGChoiceRow<SwapScope>(
          options: const [
            (SwapScope.sessionOnly, 'This session', 'Once'),
            (SwapScope.weekForward, 'Rest of plan', 'This week onward'),
          ],
          value: _scope,
          onChanged: (scope) => setState(() => _scope = scope),
        ),
        const SizedBox(height: 16),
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

    final newSlot = await db.createExerciseSlot(widget.meso.id, newExercise.id);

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

    await db.swapInSupersets(
      key.mesoId,
      key.dayIdx,
      widget.slotId,
      newSlot.id,
    );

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
      ref.invalidate(
        programDayExercisesProvider(ProgramDayKey(key.mesoId, key.dayIdx)),
      );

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
