import 'dart:convert';
import 'package:drift/drift.dart';
import '../models/history_import_data.dart';
import '../models/meso_import_data.dart';
import '../services/supersets.dart';
import '../sync/deload.dart';
import '../sync/protocol.dart';
import '../util/ids.dart';
import 'package:uuid/uuid.dart';
import 'database.dart';

typedef LoggedSet = ({SetEntry entry, bool deload});

// ── Exercise queries ──────────────────────────────────────────────────────────

extension ExerciseQueries on AppDatabase {
  Future<List<Exercise>> exercisesByNames(List<String> names) {
    if (names.isEmpty) return Future.value([]);
    return (select(exercises)
          ..where((t) => t.name.isIn(names))
          ..orderBy([
            (t) => OrderingTerm(
              expression: CustomExpression(
                'CASE name '
                '${names.indexed.map((e) => "WHEN '${e.$2.replaceAll("'", "''")}' THEN ${e.$1}").join(' ')} '
                'ELSE ${names.length} END',
              ),
            ),
          ]))
        .get();
  }

  Future<List<Exercise>> exercisesByIds(List<String> ids) {
    if (ids.isEmpty) return Future.value([]);
    return (select(exercises)..where((t) => t.id.isIn(ids))).get();
  }

  Future<List<Exercise>> allExercises() {
    return (select(
      exercises,
    )..orderBy([(t) => OrderingTerm.asc(t.name)])).get();
  }

  Future<Exercise> findOrCreateExerciseByName(String name, String group) async {
    if (hasDispatcher)
      return dispatch<Exercise>('findOrCreateExerciseByName', {
        'name': name,
        'group': group,
      }, (v) => Exercise.fromJson(Map<String, dynamic>.from(v as Map)));
    final existing =
        await (select(exercises)
              ..where((t) => t.name.equals(name))
              ..orderBy([(t) => OrderingTerm.asc(t.id)])
              ..limit(1))
            .getSingleOrNull();
    if (existing != null) return existing;
    final id = newId();
    await into(
      exercises,
    ).insert(ExercisesCompanion.insert(id: id, name: name, group: group));
    return (select(exercises)..where((t) => t.id.equals(id))).getSingle();
  }

  Future<ExerciseSlot> findOrCreateExerciseSlot(
    String mesoId,
    String exerciseId,
  ) async {
    if (hasDispatcher)
      return dispatch<ExerciseSlot>('findOrCreateExerciseSlot', {
        'mesoId': mesoId,
        'exerciseId': exerciseId,
      }, (v) => ExerciseSlot.fromJson(Map<String, dynamic>.from(v as Map)));
    final existing =
        await (select(exerciseSlots)..where(
              (t) =>
                  t.mesocycleId.equals(mesoId) &
                  t.exerciseId.equals(exerciseId),
            ))
            .getSingleOrNull();
    if (existing != null) return existing;

    return createExerciseSlot(mesoId, exerciseId);
  }

  Future<ExerciseSlot> createExerciseSlot(
    String mesoId,
    String exerciseId,
  ) async {
    if (hasDispatcher)
      return dispatch<ExerciseSlot>('createExerciseSlot', {
        'mesoId': mesoId,
        'exerciseId': exerciseId,
      }, (v) => ExerciseSlot.fromJson(Map<String, dynamic>.from(v as Map)));
    final id = newId();
    await into(exerciseSlots).insert(
      ExerciseSlotsCompanion.insert(
        id: id,
        mesocycleId: mesoId,
        exerciseId: exerciseId,
      ),
    );
    return (select(exerciseSlots)..where((t) => t.id.equals(id))).getSingle();
  }

  Future<List<ExerciseSlot>> getSlotsByIds(List<String> ids) {
    if (ids.isEmpty) return Future.value([]);
    return (select(exerciseSlots)..where((t) => t.id.isIn(ids))).get();
  }
}

// ── Mesocycle queries ─────────────────────────────────────────────────────────

extension MesoQueries on AppDatabase {
  Stream<Mesocycle?> watchActiveMesocycle() {
    return (select(mesocycles)
          ..where((t) => t.isActive.equals(true))
          ..limit(1))
        .watchSingleOrNull();
  }

  Future<Mesocycle?> getActiveMesocycle() {
    return (select(mesocycles)
          ..where((t) => t.isActive.equals(true))
          ..limit(1))
        .getSingleOrNull();
  }

  Stream<List<Mesocycle>> watchAllMesocycles() {
    return (select(
      mesocycles,
    )..orderBy([(t) => OrderingTerm.desc(t.startDate)])).watch();
  }

  Future<void> activateMeso(String id) async {
    if (hasDispatcher) return dispatch<void>('activateMeso', {'id': id});
    await transaction(() async {
      await (update(mesocycles)..where((t) => t.isActive.equals(true))).write(
        const MesocyclesCompanion(isActive: Value(false)),
      );
      await (update(mesocycles)..where((t) => t.id.equals(id))).write(
        const MesocyclesCompanion(isActive: Value(true)),
      );
    });
  }

  Future<Mesocycle> createMeso(String name) async {
    if (hasDispatcher)
      return dispatch<Mesocycle>('createMeso', {
        'name': name,
      }, (v) => Mesocycle.fromJson(Map<String, dynamic>.from(v as Map)));
    final id = newId();
    await transaction(() async {
      await (update(mesocycles)..where((t) => t.isActive.equals(true))).write(
        const MesocyclesCompanion(isActive: Value(false)),
      );
      await into(mesocycles).insert(
        MesocyclesCompanion.insert(
          id: id,
          name: name,
          startDate: DateTime.now(),
          isActive: const Value(true),
        ),
      );
    });
    return (select(mesocycles)..where((t) => t.id.equals(id))).getSingle();
  }

  Future<void> deleteMeso(String id) async {
    if (hasDispatcher) return dispatch<void>('deleteMeso', {'id': id});
    await transaction(() async {
      final meso = await (select(
        mesocycles,
      )..where((t) => t.id.equals(id))).getSingle();
      await (delete(mesocycles)..where((t) => t.id.equals(id))).go();
      await _deleteSettings('supersets:$id:');
      await _deleteSettings('workout_supersets:$id:');
      await _deleteSettings('swapped_slot:$id:');
      await _deleteSettings('replaced_slot:$id:');
      await _storeSetting(deletedWeeksKey(id), null);

      if (meso.isActive) {
        final newestFirst = select(mesocycles)
          ..orderBy([(t) => OrderingTerm.desc(t.startDate)]);
        final next = (await newestFirst.get())
            .where((block) => !isHistoryBlock(block.id))
            .firstOrNull;
        if (next != null) {
          await (update(mesocycles)..where((t) => t.id.equals(next.id))).write(
            const MesocyclesCompanion(isActive: Value(true)),
          );
        }
      }
    });
  }

  Future<void> renameMeso(String id, String name) async {
    if (hasDispatcher)
      return dispatch<void>('renameMeso', {'id': id, 'name': name});
    await (update(mesocycles)..where((t) => t.id.equals(id))).write(
      MesocyclesCompanion(name: Value(name)),
    );
  }

  Future<void> duplicateMeso(String id, String newName) async {
    if (hasDispatcher)
      return dispatch<void>('duplicateMeso', {'id': id, 'newName': newName});
    final meso = await (select(
      mesocycles,
    )..where((t) => t.id.equals(id))).getSingle();
    final pDays = await (select(
      programDays,
    )..where((t) => t.mesocycleId.equals(id))).get();
    final slots = await (select(
      exerciseSlots,
    )..where((t) => t.mesocycleId.equals(id))).get();
    final wTargets = await (select(
      weekTargets,
    )..where((t) => t.mesocycleId.equals(id))).get();
    final dOverrides = await (select(
      dayOverrides,
    )..where((t) => t.mesocycleId.equals(id))).get();

    final newId_ = newId();
    await transaction(() async {
      await (update(mesocycles)..where((t) => t.isActive.equals(true))).write(
        const MesocyclesCompanion(isActive: Value(false)),
      );

      await into(mesocycles).insert(
        MesocyclesCompanion.insert(
          id: newId_,
          name: newName,
          startDate: DateTime.now(),
          isActive: const Value(true),
          numWeeks: Value(meso.numWeeks),
          deloadWeeks: Value(meso.deloadWeeks),
        ),
      );

      for (final r in pDays) {
        await into(programDays).insert(
          ProgramDaysCompanion.insert(
            mesocycleId: newId_,
            dayIdx: r.dayIdx,
            label: Value(r.label),
          ),
        );
      }

      final slotMap = <String, String>{};
      for (final r in slots) {
        final newSlotId = newId();
        await into(exerciseSlots).insert(
          ExerciseSlotsCompanion.insert(
            id: newSlotId,
            mesocycleId: newId_,
            exerciseId: r.exerciseId,
          ),
        );
        slotMap[r.id] = newSlotId;
      }

      for (final r in wTargets) {
        await into(weekTargets).insert(
          WeekTargetsCompanion.insert(
            mesocycleId: newId_,
            weekIdx: r.weekIdx,
            slotId: slotMap[r.slotId]!,
            reps: r.reps,
            rir: r.rir,
          ),
        );
      }

      for (final r in dOverrides) {
        final slotIds = r.exerciseIdsCsv
            .split(',')
            .where((s) => s.isNotEmpty)
            .map((s) => slotMap[s]!)
            .join(',');
        await into(dayOverrides).insert(
          DayOverridesCompanion.insert(
            mesocycleId: newId_,
            weekIdx: r.weekIdx,
            dayIdx: r.dayIdx,
            exerciseIdsCsv: slotIds,
          ),
        );
      }

      for (var day = 0; day < 7; day++) {
        await _storeSupersets(supersetsKey(newId_, day), [
          for (final group in await _supersets(supersetsKey(id, day)))
            [for (final slotId in group) ?slotMap[slotId]],
        ]);
      }
      for (final MapEntry(key: slotId, value: copiedId) in slotMap.entries) {
        final original = slotMap[await getSetting(swappedSlotKey(id, slotId))];
        if (original != null) {
          await setSetting(swappedSlotKey(newId_, copiedId), original);
        }
        await _storeReplacedSlots(newId_, copiedId, [
          for (final replaced in await _replacedSlots(id, slotId))
            ?slotMap[replaced],
        ]);
      }
    });
  }

  Future<void> setMesoCurrentWeek(
    String id,
    int targetWeekIdx, {
    DateTime? startDate,
  }) async {
    _requireAllowedOnHistory('setMesoCurrentWeek', id);
    if (hasDispatcher)
      return dispatch<void>('setMesoCurrentWeek', {
        'id': id,
        'targetWeekIdx': targetWeekIdx,
        'startDate': _startOfBlockIn(targetWeekIdx).toUtc().toIso8601String(),
      });
    final expected = _startOfBlockIn(targetWeekIdx);
    final start = startDate ?? expected;
    // Another time zone can be in the next week, and a retry can arrive late.
    if (start.isAfter(expected.add(const Duration(days: 8))) ||
        start.isBefore(expected.subtract(const Duration(days: 60)))) {
      throw const ProtocolException('invalid_value', 'Invalid startDate.');
    }

    await (update(mesocycles)..where((t) => t.id.equals(id))).write(
      MesocyclesCompanion(startDate: Value(start)),
    );
  }
}

// ── WeekTarget queries ────────────────────────────────────────────────────────

extension WeekTargetQueries on AppDatabase {
  Future<Map<String, WeekTarget>> getWeekTargets(
    String mesoId,
    int weekIdx,
  ) async {
    final rows =
        await (select(weekTargets)..where(
              (t) => t.mesocycleId.equals(mesoId) & t.weekIdx.equals(weekIdx),
            ))
            .get();
    return {for (final r in rows) r.slotId: r};
  }

  Future<WeekTarget?> getWeekTarget(String mesoId, int weekIdx, String slotId) {
    return (select(weekTargets)..where(
          (t) =>
              t.mesocycleId.equals(mesoId) &
              t.weekIdx.equals(weekIdx) &
              t.slotId.equals(slotId),
        ))
        .getSingleOrNull();
  }

  Future<void> upsertWeekTarget({
    required String mesoId,
    required int weekIdx,
    required String slotId,
    required List<int> reps,
    required List<int> rir,
  }) {
    if (hasDispatcher)
      return dispatch<void>('upsertWeekTarget', {
        'mesoId': mesoId,
        'weekIdx': weekIdx,
        'slotId': slotId,
        'reps': reps,
        'rir': rir,
      });
    return into(weekTargets).insertOnConflictUpdate(
      WeekTargetsCompanion.insert(
        mesocycleId: mesoId,
        weekIdx: weekIdx,
        slotId: slotId,
        reps: reps,
        rir: rir,
      ),
    );
  }

  Future<void> applyWeekTargetForward({
    required String mesoId,
    required int fromWeekIdx,
    required int numWeeks,
    required String slotId,
    required List<int> reps,
    required List<int> rir,
  }) async {
    if (hasDispatcher)
      return dispatch<void>('applyWeekTargetForward', {
        'mesoId': mesoId,
        'fromWeekIdx': fromWeekIdx,
        'numWeeks': numWeeks,
        'slotId': slotId,
        'reps': reps,
        'rir': rir,
      });
    await transaction(() async {
      for (var w = fromWeekIdx; w < numWeeks; w++) {
        await upsertWeekTarget(
          mesoId: mesoId,
          weekIdx: w,
          slotId: slotId,
          reps: reps,
          rir: rir,
        );
      }
      await _clearDefaultTarget(mesoId, slotId, fromWeekIdx, numWeeks);
    });
  }

  /// Lets added weeks take the target edited from [fromWeekIdx] up to
  /// [numWeeks], if that includes the training week they take after.
  Future<void> _clearDefaultTarget(
    String mesoId,
    String slotId,
    int fromWeekIdx,
    int numWeeks,
  ) async {
    final meso = await (select(
      mesocycles,
    )..where((t) => t.id.equals(mesoId))).getSingle();
    if (numWeeks < meso.numWeeks || fromWeekIdx > _sourceWeeks(meso).last) {
      return;
    }
    await (delete(weekTargets)..where(
          (t) =>
              t.mesocycleId.equals(mesoId) &
              t.weekIdx.equals(-1) &
              t.slotId.equals(slotId),
        ))
        .go();
  }

  Future<void> applyExerciseProgression({
    required String mesoId,
    required int numWeeks,
    required String slotId,
    required List<({int startReps, int startRir, int endReps, int endRir})>
    sets,
    Set<int> deloadWeeks = const {},
  }) async {
    if (hasDispatcher)
      return dispatch<void>('applyExerciseProgression', {
        'mesoId': mesoId,
        'numWeeks': numWeeks,
        'slotId': slotId,
        'sets': sets
            .map(
              (s) => {
                'startReps': s.startReps,
                'endReps': s.endReps,
                'startRir': s.startRir,
                'endRir': s.endRir,
              },
            )
            .toList(),
        'deloadWeeks': deloadWeeks.toList(),
      });
    final scheduled = (await weeksTraining(
      mesoId,
      slotId,
    )).where((week) => week < numWeeks).toList();
    final trained = scheduled.isEmpty
        ? [for (var week = 0; week < numWeeks; week++) week]
        : scheduled;
    final numActive = trained
        .where((week) => !deloadWeeks.contains(week))
        .length
        .clamp(1, trained.length);
    // Even active-week indices advance reps; odd advance RIR.
    // numRirWeeks == 0 means only 1 active week — fall through to simultaneous lerp.
    final numRepsWeeks = (numActive + 1) ~/ 2;
    final numRirWeeks = numActive - numRepsWeeks;

    int lerp(int start, int end, int idx, int n, int lo, int hi) => n <= 1
        ? start.clamp(lo, hi)
        : (start + idx * (end - start) / (n - 1)).round().clamp(lo, hi);

    // Reps advance every 2 active weeks (indices 0, 2, 4, …).
    // idx +1 offset ensures startReps is never shown — the arc starts moving immediately.
    int repsAt(int startR, int endR, int progIdx) =>
        lerp(startR, endR, progIdx ~/ 2 + 1, numRepsWeeks + 1, 1, 99);

    // RIR advances on odd active-week indices (1, 3, 5, …).
    // (progIdx + 1) ~/ 2 maps: 0→0 (no change yet), 1→1, 2→1 (hold), 3→2, …
    // Index 0 resolves to startRir; index numRirWeeks resolves to endRir.
    int rirAt(int startR, int endR, int progIdx) {
      if (numRirWeeks == 0) return startR.clamp(0, 5);
      return lerp(startR, endR, (progIdx + 1) ~/ 2, numRirWeeks + 1, 0, 5);
    }

    await transaction(() async {
      var progressionIdx = 0;
      for (final (index, w) in trained.indexed) {
        final isDeload = deloadWeeks.contains(w);
        final prevWasDeload =
            index > 0 && deloadWeeks.contains(trained[index - 1]);
        final preIdx = (progressionIdx - 1).clamp(0, numActive - 1);

        await upsertWeekTarget(
          mesoId: mesoId,
          weekIdx: w,
          slotId: slotId,
          reps: sets
              .map<int>(
                (s) => repsAt(
                  s.startReps,
                  s.endReps,
                  isDeload ? preIdx : progressionIdx,
                ),
              )
              .toList(),
          rir: sets.map<int>((s) {
            if (isDeload) return 4;
            return rirAt(
              s.startRir,
              s.endRir,
              prevWasDeload ? preIdx : progressionIdx,
            );
          }).toList(),
        );

        if (!isDeload) progressionIdx++;
      }

      final trainedHard = trained
          .where((week) => !deloadWeeks.contains(week))
          .toList();
      for (var week = 0; week < numWeeks; week++) {
        if (trained.contains(week)) continue;
        final source =
            trainedHard.where((other) => other < week).lastOrNull ??
            trainedHard.firstOrNull ??
            trained.first;
        final target = (await getWeekTarget(mesoId, source, slotId))!;
        await into(weekTargets).insertOnConflictUpdate(
          target.copyWith(
            weekIdx: week,
            rir: [
              for (final (index, set) in sets.indexed)
                if (deloadWeeks.contains(week))
                  4
                else if (trainedHard.isEmpty)
                  set.startRir.clamp(0, 5)
                else
                  target.rir[index],
            ],
          ),
        );
      }
      await _clearDefaultTarget(mesoId, slotId, 0, numWeeks);
    });
  }
}

// ── DayOverride queries ───────────────────────────────────────────────────────

extension DayOverrideQueries on AppDatabase {
  /// Resolves the calendar from one reactive snapshot of overrides and slots.
  Stream<Map<(int, int), List<String>>> watchCalendarDayGroups(
    String mesoId,
    int numWeeks,
  ) {
    return customSelect(
      '''
      SELECT o.week_idx, o.day_idx, e."group" AS muscle_group
      FROM day_overrides AS o
      JOIN json_each('[' || replace(json_quote(o.exercise_ids_csv), ',', '","') || ']') AS ids
      LEFT JOIN exercise_slots AS s ON s.id = ids.value AND ids.value != ''
      LEFT JOIN exercises AS e ON e.id = s.exercise_id
      WHERE o.mesocycle_id = ?
      ORDER BY o.week_idx, o.day_idx, ids.key
      ''',
      variables: [Variable.withString(mesoId)],
      readsFrom: {dayOverrides, exerciseSlots, exercises},
    ).watch().map((rows) {
      final overrides = <(int, int), List<String>>{};
      for (final row in rows) {
        final day = (row.read<int>('week_idx'), row.read<int>('day_idx'));
        final groups = overrides.putIfAbsent(day, () => []);
        final group = row.readNullable<String>('muscle_group');
        if (group != null) groups.add(group);
      }
      return {
        for (var week = 0; week < numWeeks; week++)
          for (var day = 0; day < 7; day++)
            (week, day):
                overrides[(week, day)] ??
                overrides[(-1, day)] ??
                const <String>[],
      };
    });
  }

  Future<DayOverride?> getDayOverride(String mesoId, int weekIdx, int dayIdx) {
    return (select(dayOverrides)..where(
          (t) =>
              t.mesocycleId.equals(mesoId) &
              t.weekIdx.equals(weekIdx) &
              t.dayIdx.equals(dayIdx),
        ))
        .getSingleOrNull();
  }

  Future<List<DayOverride>> getOverridesForDay(String mesoId, int dayIdx) {
    return (select(
          dayOverrides,
        )..where((t) => t.mesocycleId.equals(mesoId) & t.dayIdx.equals(dayIdx)))
        .get();
  }

  Future<void> setDayOverride(
    String mesoId,
    int weekIdx,
    int dayIdx,
    List<String> slotIds, {
    String? swappedOut,
    String? swappedIn,
  }) async {
    if (hasDispatcher)
      return dispatch<void>('setDayOverride', {
        'mesoId': mesoId,
        'weekIdx': weekIdx,
        'dayIdx': dayIdx,
        'slotIds': slotIds,
        'swappedOut': ?swappedOut,
        'swappedIn': ?swappedIn,
      });
    if (swappedOut != null && swappedIn != null) {
      await setSetting(
        swappedSlotKey(mesoId, swappedIn),
        await getSetting(swappedSlotKey(mesoId, swappedOut)) ?? swappedOut,
      );
    }
    await into(dayOverrides).insertOnConflictUpdate(
      DayOverridesCompanion.insert(
        mesocycleId: mesoId,
        weekIdx: weekIdx,
        dayIdx: dayIdx,
        exerciseIdsCsv: slotIds.join(','),
      ),
    );
  }

  Future<void> setWeekForwardOverride(
    String mesoId,
    int fromWeek,
    int numWeeks,
    int dayIdx,
    List<String> slotIds,
  ) async {
    if (hasDispatcher)
      return dispatch<void>('setWeekForwardOverride', {
        'mesoId': mesoId,
        'fromWeek': fromWeek,
        'numWeeks': numWeeks,
        'dayIdx': dayIdx,
        'slotIds': slotIds,
      });
    await transaction(() async {
      final planned = await _supersets(supersetsKey(mesoId, dayIdx));
      final workouts = await _workoutSupersets(mesoId, dayIdx);
      for (var w = fromWeek; w < numWeeks; w++) {
        if (workouts.containsKey(w)) {
          await _rebaseWorkout(
            mesoId,
            w,
            dayIdx,
            before: planned,
            after: planned,
            newSchedule: slotIds,
          );
        }
        await setDayOverride(mesoId, w, dayIdx, slotIds);
      }
      if (fromWeek == 0) await _keepSwaps(mesoId, slotIds);
    });
  }

  /// Returns the schedule that weeks added later use, after giving the weeks
  /// before [fromWeek] their own copy so that changing it leaves them alone.
  Future<List<String>?> _separateAddedWeeks(
    String mesoId,
    int fromWeek,
    int dayIdx,
  ) async {
    final added = await _schedule(mesoId, -1, dayIdx);
    if (added == null) return null;
    for (var week = 0; week < fromWeek; week++) {
      if (await getDayOverride(mesoId, week, dayIdx) == null) {
        await setDayOverride(mesoId, week, dayIdx, added);
      }
    }
    return added;
  }

  /// Replaces a slot from [fromWeekIdx] on. If the slot is a one-week swap,
  /// [promoteSwap] also replaces the slot it stands in for.
  Future<void> replaceSlotForward({
    required String mesoId,
    required int fromWeekIdx,
    required int numWeeks,
    required int dayIdx,
    required String oldSlotId,
    required String newSlotId,
    bool promoteSwap = true,
  }) async {
    if (hasDispatcher)
      return dispatch<void>('replaceSlotForward', {
        'mesoId': mesoId,
        'fromWeekIdx': fromWeekIdx,
        'numWeeks': numWeeks,
        'dayIdx': dayIdx,
        'oldSlotId': oldSlotId,
        'newSlotId': newSlotId,
        if (!promoteSwap) 'promoteSwap': false,
      });
    await transaction(() async {
      final planned = await _supersets(supersetsKey(mesoId, dayIdx));
      final workouts = await _workoutSupersets(mesoId, dayIdx);
      final defaults = await _separateAddedWeeks(mesoId, fromWeekIdx, dayIdx);
      final schedules = <int, List<String>>{
        -1: ?defaults,
        for (var week = fromWeekIdx; week < numWeeks; week++)
          week: ?await _schedule(mesoId, week, dayIdx) ?? defaults,
      };
      final standsFor = await getSetting(swappedSlotKey(mesoId, oldSlotId));
      final original = promoteSwap ? standsFor : null;
      if (!promoteSwap && standsFor != null) {
        await setSetting(swappedSlotKey(mesoId, newSlotId), standsFor);
      }
      await _storeReplacedSlots(mesoId, newSlotId, [
        oldSlotId,
        ...await _replacedSlots(mesoId, oldSlotId),
        if (original != null) ...[
          original,
          ...await _replacedSlots(mesoId, original),
        ],
      ]);
      for (final MapEntry(key: week, value: schedule) in schedules.entries) {
        for (final slotId in schedule) {
          final standsInFor = await getSetting(swappedSlotKey(mesoId, slotId));
          if (slotId == oldSlotId ||
              standsInFor == null ||
              standsInFor != oldSlotId && standsInFor != original) {
            continue;
          }
          await setSetting(swappedSlotKey(mesoId, slotId), newSlotId);
          await _copyWeekTarget(mesoId, week, standsInFor, newSlotId);
        }
        final replaced = schedule.contains(oldSlotId) ? oldSlotId : original;
        if (!schedule.contains(replaced)) continue;
        final updated = [
          for (final id in schedule) id == replaced ? newSlotId : id,
        ];
        if (workouts.containsKey(week)) {
          await _rebaseWorkout(
            mesoId,
            week,
            dayIdx,
            before: planned,
            after: planned,
            newSchedule: updated,
          );
        }
        await setDayOverride(mesoId, week, dayIdx, updated);
        await _copyWeekTarget(mesoId, week, replaced!, newSlotId);
      }
    });
  }

  /// Forgets what these slots stood in for, now that every week has them.
  Future<void> _keepSwaps(String mesoId, List<String> slotIds) async {
    for (final slotId in slotIds) {
      await _storeSetting(swappedSlotKey(mesoId, slotId), null);
    }
  }

  /// The slots that [slotId] took the place of for the rest of the plan.
  Future<List<String>> _replacedSlots(String mesoId, String slotId) async =>
      (await getSetting(replacedSlotsKey(mesoId, slotId)))?.split(',') ??
      const [];

  Future<void> _storeReplacedSlots(
    String mesoId,
    String slotId,
    List<String> replaced,
  ) => _storeSetting(
    replacedSlotsKey(mesoId, slotId),
    replaced.isEmpty ? null : replaced.join(','),
  );

  Future<void> _copyWeekTarget(
    String mesoId,
    int weekIdx,
    String fromSlotId,
    String toSlotId,
  ) async {
    final target = await getWeekTarget(mesoId, weekIdx, fromSlotId);
    if (target == null) return;
    await upsertWeekTarget(
      mesoId: mesoId,
      weekIdx: weekIdx,
      slotId: toSlotId,
      reps: target.reps,
      rir: target.rir,
    );
  }

  /// The weeks in which any day trains this slot.
  Future<List<int>> weeksTraining(String mesoId, String slotId) async {
    final meso = await (select(
      mesocycles,
    )..where((t) => t.id.equals(mesoId))).getSingle();
    final rows = await (select(
      dayOverrides,
    )..where((t) => t.mesocycleId.equals(mesoId))).get();
    final schedules = {
      for (final row in rows)
        (row.weekIdx, row.dayIdx): row.exerciseIdsCsv.split(','),
    };
    return [
      for (var week = 0; week < meso.numWeeks; week++)
        if ([
          for (var day = 0; day < 7; day++)
            schedules[(week, day)] ?? schedules[(-1, day)] ?? const <String>[],
        ].any((slots) => slots.contains(slotId)))
          week,
    ];
  }

  Future<List<String>?> _schedule(
    String mesoId,
    int weekIdx,
    int dayIdx,
  ) async {
    final row = await getDayOverride(mesoId, weekIdx, dayIdx);
    return row?.exerciseIdsCsv.split(',').where((id) => id.isNotEmpty).toList();
  }

  Future<void> clearProgramDay(String mesoId, int dayIdx) {
    if (hasDispatcher)
      return dispatch<void>('clearProgramDay', {
        'mesoId': mesoId,
        'dayIdx': dayIdx,
      });
    return transaction(() async {
      await _clearSupersets(mesoId, dayIdx);
      await (delete(dayOverrides)..where(
            (t) => t.mesocycleId.equals(mesoId) & t.dayIdx.equals(dayIdx),
          ))
          .go();
    });
  }
}

// ── SessionLog queries ────────────────────────────────────────────────────────

extension SessionLogQueries on AppDatabase {
  Future<SessionLog?> getSessionLog(String mesoId, int weekIdx, int dayIdx) {
    return (select(sessionLogs)..where(
          (t) =>
              t.mesocycleId.equals(mesoId) &
              t.weekIdx.equals(weekIdx) &
              t.dayIdx.equals(dayIdx),
        ))
        .getSingleOrNull();
  }

  Future<SessionLog> getOrCreateSessionLog(
    String mesoId,
    int weekIdx,
    int dayIdx, {
    DateTime? startedAt,
  }) async {
    if (hasDispatcher)
      return dispatch<SessionLog>('getOrCreateSessionLog', {
        'mesoId': mesoId,
        'weekIdx': weekIdx,
        'dayIdx': dayIdx,
        'startedAt': startedAt?.toUtc().toIso8601String(),
      }, (v) => SessionLog.fromJson(Map<String, dynamic>.from(v as Map)));
    final existing = await getSessionLog(mesoId, weekIdx, dayIdx);
    if (existing != null) return existing;
    final id = await _unusedSessionLogId(mesoId, weekIdx, dayIdx);
    await into(sessionLogs).insert(
      SessionLogsCompanion.insert(
        id: id,
        mesocycleId: mesoId,
        weekIdx: weekIdx,
        dayIdx: dayIdx,
        startedAt: Value(startedAt ?? DateTime.now()),
      ),
    );
    return (select(sessionLogs)..where((t) => t.id.equals(id))).getSingle();
  }

  Future<String> _unusedSessionLogId(
    String mesoId,
    int weekIdx,
    int dayIdx,
  ) async {
    const namespace = '6ba7b811-9dad-11d1-80b4-00c04fd430c8';
    final baseName = 'strength-guru/session/$mesoId/$weekIdx/$dayIdx';
    for (var suffix = 0; ; suffix++) {
      final name = suffix == 0 ? baseName : '$baseName/$suffix';
      final id = const Uuid().v5(namespace, name);
      final taken = await (select(
        sessionLogs,
      )..where((t) => t.id.equals(id))).getSingleOrNull();
      if (taken == null) return id;
    }
  }
}

// ── SetEntry queries ──────────────────────────────────────────────────────────

extension SetEntryQueries on AppDatabase {
  Stream<List<SetEntry>> watchSetsForSession(String sessionId) {
    return (select(setEntries)
          ..where((t) => t.sessionId.equals(sessionId))
          ..orderBy([
            (t) => OrderingTerm.asc(t.slotId),
            (t) => OrderingTerm.asc(t.setIndex),
          ]))
        .watch();
  }

  Future<List<SetEntry>> getSetsForSession(String sessionId) {
    return (select(setEntries)
          ..where((t) => t.sessionId.equals(sessionId))
          ..orderBy([
            (t) => OrderingTerm.asc(t.slotId),
            (t) => OrderingTerm.asc(t.setIndex),
          ]))
        .get();
  }

  Future<void> upsertSetEntry({
    required String sessionId,
    required String exerciseId,
    required String slotId,
    required int setIndex,
    double? weight,
    int? reps,
    int? rir,
    required bool done,
    DateTime? loggedAt,
  }) async {
    if (hasDispatcher)
      return dispatch<void>('upsertSetEntry', {
        'sessionId': sessionId,
        'exerciseId': exerciseId,
        'slotId': slotId,
        'setIndex': setIndex,
        'weight': weight,
        'reps': reps,
        'rir': rir,
        'done': done,
        'loggedAt': loggedAt?.toUtc().toIso8601String(),
      });
    final existing =
        await (select(setEntries)..where(
              (t) =>
                  t.sessionId.equals(sessionId) &
                  t.slotId.equals(slotId) &
                  t.setIndex.equals(setIndex),
            ))
            .getSingleOrNull();

    if (existing != null) {
      await (update(setEntries)..where((t) => t.id.equals(existing.id))).write(
        SetEntriesCompanion(
          weight: Value(weight),
          reps: Value(reps),
          rir: Value(rir),
          done: Value(done),
          loggedAt: Value(done ? (loggedAt ?? DateTime.now()) : null),
        ),
      );
    } else {
      await into(setEntries).insert(
        SetEntriesCompanion.insert(
          id: const Uuid().v5(
            '6ba7b811-9dad-11d1-80b4-00c04fd430c8',
            'strength-guru/set/$sessionId/$slotId/$setIndex',
          ),
          sessionId: sessionId,
          exerciseId: exerciseId,
          slotId: Value(slotId),
          setIndex: setIndex,
          weight: Value(weight),
          reps: Value(reps),
          rir: Value(rir),
          done: Value(done),
          loggedAt: Value(done ? (loggedAt ?? DateTime.now()) : null),
        ),
      );
    }
  }

  Future<double?> lastLoggedWeight(String exerciseId) async {
    final entry =
        await (select(setEntries)
              ..where(
                (t) =>
                    t.exerciseId.equals(exerciseId) &
                    t.done.equals(true) &
                    t.weight.isNotNull(),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.loggedAt)])
              ..limit(1))
            .getSingleOrNull();
    return entry?.weight;
  }

  Future<void> deleteSetEntry(String id) {
    if (hasDispatcher) return dispatch<void>('deleteSetEntry', {'id': id});
    return (delete(setEntries)..where((t) => t.id.equals(id))).go();
  }

  Future<SetEntry?> previousSetEntry({
    required String exerciseId,
    required int setIndex,
    String? excludingSessionId,
  }) =>
      _previousSet(exerciseId, setIndex, excludingSessionId).getSingleOrNull();

  Stream<SetEntry?> watchPreviousSetEntry({
    required String exerciseId,
    required int setIndex,
    String? excludingSessionId,
  }) => _previousSet(
    exerciseId,
    setIndex,
    excludingSessionId,
  ).watchSingleOrNull();

  Stream<List<LoggedSet>> watchExerciseHistory(
    String exerciseId, {
    String? excludingSessionId,
  }) {
    final query =
        select(setEntries).join([
            innerJoin(
              sessionLogs,
              sessionLogs.id.equalsExp(setEntries.sessionId),
            ),
            innerJoin(
              mesocycles,
              mesocycles.id.equalsExp(sessionLogs.mesocycleId),
            ),
          ])
          ..where(
            setEntries.exerciseId.equals(exerciseId) &
                setEntries.done.equals(true) &
                (excludingSessionId == null
                    ? const Constant<bool>(true)
                    : setEntries.sessionId.equals(excludingSessionId).not()),
          )
          ..orderBy([OrderingTerm.desc(setEntries.loggedAt)])
          ..limit(200);
    return query.watch().map(
      (rows) => [
        for (final row in rows)
          (
            entry: row.readTable(setEntries),
            deload: row
                .readTable(mesocycles)
                .deloadWeeks
                .split(',')
                .contains('${row.readTable(sessionLogs).weekIdx}'),
          ),
      ],
    );
  }

  Selectable<SetEntry> _previousSet(
    String exerciseId,
    int setIndex,
    String? excludingSessionId,
  ) {
    return select(setEntries)
      ..where(
        (t) =>
            t.exerciseId.equals(exerciseId) &
            t.setIndex.equals(setIndex) &
            t.done.equals(true) &
            (excludingSessionId == null
                ? const Constant<bool>(true)
                : t.sessionId.equals(excludingSessionId).not()),
      )
      ..orderBy([(t) => OrderingTerm.desc(t.loggedAt)])
      ..limit(1);
  }
}

// ── ProgramDay queries ────────────────────────────────────────────────────────

extension ProgramDayQueries on AppDatabase {
  Stream<ProgramDay?> watchProgramDay(String mesoId, int dayIdx) {
    return (select(
          programDays,
        )..where((t) => t.mesocycleId.equals(mesoId) & t.dayIdx.equals(dayIdx)))
        .watchSingleOrNull();
  }

  Future<void> upsertProgramDay(String mesoId, int dayIdx, String? label) {
    if (hasDispatcher)
      return dispatch<void>('upsertProgramDay', {
        'mesoId': mesoId,
        'dayIdx': dayIdx,
        'label': label,
      });
    return into(programDays).insertOnConflictUpdate(
      ProgramDaysCompanion.insert(
        mesocycleId: mesoId,
        dayIdx: dayIdx,
        label: Value(label),
      ),
    );
  }
}

// ── Meso mutation queries ─────────────────────────────────────────────────────

/// Noon keeps the calendar date the same on a server in a nearby time zone.
DateTime _startOfBlockIn(int weekIdx) {
  final now = DateTime.now();
  final daysSince = weekIdx * 7 + now.weekday - DateTime.monday;
  return DateTime(now.year, now.month, now.day - daysSince, 12);
}

extension MesoMutationQueries on AppDatabase {
  Future<void> toggleDeloadWeek(String mesoId, int weekIdx) async {
    if (hasDispatcher)
      return dispatch<void>('toggleDeloadWeek', {
        'mesoId': mesoId,
        'weekIdx': weekIdx,
      });
    final meso = await (select(
      mesocycles,
    )..where((t) => t.id.equals(mesoId))).getSingle();
    final deloads = meso.deloadWeeks
        .split(',')
        .where((s) => s.isNotEmpty)
        .toSet();
    final key = weekIdx.toString();
    if (deloads.contains(key)) {
      deloads.remove(key);
    } else {
      deloads.add(key);
    }
    await (update(mesocycles)..where((t) => t.id.equals(mesoId))).write(
      MesocyclesCompanion(deloadWeeks: Value(deloads.join(','))),
    );
  }

  /// Synced copies of a weight can differ in their last digits, and Dart prints
  /// whole doubles differently on the web.
  int? _milligrams(double? kilograms) =>
      kilograms == null ? null : (kilograms * 1000000).round();

  /// Identifies a week by its content and the number of weeks deleted so far, as
  /// its number changes when an earlier week is deleted.
  Future<String> weekState(String mesoId, int weekIdx) async {
    final meso = await (select(
      mesocycles,
    )..where((t) => t.id.equals(mesoId))).getSingle();
    final sessions =
        await (select(sessionLogs)..where(
              (t) => t.mesocycleId.equals(mesoId) & t.weekIdx.equals(weekIdx),
            ))
            .get();
    final schedules = [
      for (var day = 0; day < 7; day++)
        await getDayOverride(mesoId, weekIdx, day) ??
            await getDayOverride(mesoId, -1, day),
    ].nonNulls;
    final sets =
        await (select(setEntries)..where(
              (t) => t.sessionId.isIn([
                for (final session in sessions) session.id,
              ]),
            ))
            .get();
    final targets = await getWeekTargets(mesoId, weekIdx);
    final effort = await getSetting(weekEffortKey(mesoId, weekIdx));
    final isDeload = meso.deloadWeeks.split(',').contains('$weekIdx');
    final deletedWeeks = await getSetting(deletedWeeksKey(mesoId)) ?? '0';
    final content = [
      for (final set in sets)
        [
          set.id,
          _milligrams(set.weight),
          set.reps,
          set.rir,
          set.done,
          set.loggedAt?.millisecondsSinceEpoch,
        ].join(':'),
      for (final session in sessions) '${session.dayIdx}:${session.id}',
      for (final day in schedules) '${day.dayIdx}:${day.exerciseIdsCsv}',
      for (final target in targets.values)
        '${target.slotId}:${target.reps}:${target.rir}',
    ]..sort();
    return const Uuid().v5(
      Namespace.url.value,
      '$mesoId;$weekIdx;${meso.numWeeks};$deletedWeeks;$isDeload;${effort ?? ''};${content.join(';')}',
    );
  }

  /// Covers everything that deleting a week removes, including its rating,
  /// review decisions, workout supersets and deload.
  Future<String> weekDeletionState(String mesoId, int weekIdx) async {
    final weekKey = RegExp(
      '^(workout_supersets|weekly-effort|weekly-review|deload-guidance)'
      ':${RegExp.escape(mesoId)}:$weekIdx(:|\$)',
    );
    final content = [
      for (final row in await select(settings).get())
        if (weekKey.hasMatch(row.key)) '${row.key}=${row.value}',
    ]..sort();
    return const Uuid().v5(
      Namespace.url.value,
      '${await weekState(mesoId, weekIdx)};${content.join(';')}',
    );
  }

  Future<void> rateWeek(
    String mesoId,
    int weekIdx,
    String effort, {
    required String expectedState,
  }) async {
    if (hasDispatcher)
      return dispatch<void>('rateWeek', {
        'mesoId': mesoId,
        'weekIdx': weekIdx,
        'effort': effort,
        'expectedState': expectedState,
      });
    if (!const {'easier', 'as_planned', 'harder', ''}.contains(effort)) {
      throw const ProtocolException('invalid_value', 'Invalid effort.');
    }
    await transaction(() async {
      final meso = await (select(
        mesocycles,
      )..where((t) => t.id.equals(mesoId))).getSingle();
      if (weekIdx < 0 ||
          weekIdx >= meso.numWeeks ||
          expectedState != await weekState(mesoId, weekIdx)) {
        throw weekChanged;
      }
      await setSetting(weekEffortKey(mesoId, weekIdx), effort);
    });
  }

  Future<void> deleteWeek(
    String mesoId,
    int weekIdx, {
    String? expectedState,
  }) async {
    _requireAllowedOnHistory('deleteWeek', mesoId);
    if (hasDispatcher)
      return dispatch<void>('deleteWeek', {
        'mesoId': mesoId,
        'weekIdx': weekIdx,
        'expectedState': ?expectedState,
      });
    await transaction(() async {
      final meso = await (select(
        mesocycles,
      )..where((t) => t.id.equals(mesoId))).getSingle();
      if (weekIdx < 0 || weekIdx >= meso.numWeeks || meso.numWeeks == 1) {
        throw weekChanged;
      }
      if (expectedState != null &&
          expectedState != await weekDeletionState(mesoId, weekIdx)) {
        throw weekChanged;
      }
      // 1. Delete data for the target week
      await (delete(weekTargets)..where(
            (t) => t.mesocycleId.equals(mesoId) & t.weekIdx.equals(weekIdx),
          ))
          .go();
      await (delete(dayOverrides)..where(
            (t) => t.mesocycleId.equals(mesoId) & t.weekIdx.equals(weekIdx),
          ))
          .go();
      await (delete(sessionLogs)..where(
            (t) => t.mesocycleId.equals(mesoId) & t.weekIdx.equals(weekIdx),
          ))
          .go();

      // 2. Shift subsequent weeks down
      await _shiftWeeksDown(weekTargets, mesoId, weekIdx);
      await _shiftWeeksDown(dayOverrides, mesoId, weekIdx);

      // Shifting session logs requires care due to unique index on (mesocycle_id, week_idx, day_idx).
      // We update them in ascending order to free each lower index first.
      final logsToShift =
          await (select(sessionLogs)
                ..where(
                  (t) =>
                      t.mesocycleId.equals(mesoId) &
                      t.weekIdx.isBiggerThanValue(weekIdx),
                )
                ..orderBy([
                  (t) => OrderingTerm(
                    expression: t.weekIdx,
                    mode: OrderingMode.asc,
                  ),
                ]))
              .get();

      for (final log in logsToShift) {
        await (update(sessionLogs)..where((t) => t.id.equals(log.id))).write(
          SessionLogsCompanion(weekIdx: Value(log.weekIdx - 1)),
        );
      }

      for (var day = 0; day < 7; day++) {
        final groups = await _workoutSupersets(mesoId, day);
        for (final week in groups.keys.where((week) => week >= weekIdx)) {
          await _storeSetting(
            workoutSupersetsKey(mesoId, week, day),
            groups[week + 1],
          );
          if (week > weekIdx) {
            await _storeSetting(
              workoutSupersetsKey(mesoId, week - 1, day),
              groups[week],
            );
          }
        }
      }

      await _shiftWeekSettings('weekly-effort:$mesoId:', weekIdx);
      await _shiftWeekSettings('weekly-review:$mesoId:', weekIdx);
      await _shiftDeloadRecords(mesoId, weekIdx);
      final deletedWeeks = await getSetting(deletedWeeksKey(mesoId)) ?? '0';
      await setSetting(
        deletedWeeksKey(mesoId),
        '${int.parse(deletedWeeks) + 1}',
      );

      // 3. Update Mesocycle metadata
      await (update(mesocycles)..where((t) => t.id.equals(mesoId))).write(
        MesocyclesCompanion(
          numWeeks: Value(meso.numWeeks - 1),
          deloadWeeks: Value(_weeksWithout(meso.deloadWeeks, weekIdx)),
        ),
      );
    });
  }

  Future<void> _shiftWeeksDown(
    TableInfo table,
    String mesoId,
    int deletedWeekIdx,
  ) async {
    final rows = await customSelect(
      'SELECT DISTINCT week_idx FROM ${table.actualTableName} '
      'WHERE mesocycle_id = ? AND week_idx > ? '
      'ORDER BY week_idx ASC',
      variables: [Variable<String>(mesoId), Variable<int>(deletedWeekIdx)],
    ).get();
    for (final row in rows) {
      await customUpdate(
        'UPDATE ${table.actualTableName} SET week_idx = week_idx - 1 '
        'WHERE mesocycle_id = ? AND week_idx = ?',
        variables: [
          Variable<String>(mesoId),
          Variable<int>(row.read<int>('week_idx')),
        ],
        updates: {table},
      );
    }
  }

  String _weeksWithout(String csv, int deletedWeekIdx) => [
    for (final week in csv.split(',').map(int.tryParse).nonNulls)
      if (week != deletedWeekIdx) week > deletedWeekIdx ? week - 1 : week,
  ].join(',');

  Future<void> _shiftDeloadRecords(String mesoId, int deletedWeekIdx) async {
    final prefix = 'deload-guidance:$mesoId:';
    await _shiftWeekSettings(prefix, deletedWeekIdx);
    for (final row in await select(settings).get()) {
      if (!row.key.startsWith(prefix) || row.value.isEmpty) continue;
      final record = jsonDecode(row.value) as Map<String, dynamic>;
      record['deloadWeeks'] = _weeksWithout(
        record['deloadWeeks'] as String,
        deletedWeekIdx,
      );
      await setSetting(row.key, jsonEncode(record));
    }
  }

  Future<void> _shiftWeekSettings(String prefix, int deletedWeekIdx) async {
    final weekKey = RegExp('^${RegExp.escape(prefix)}(\\d+)(:.*)?\$');
    final later = <({int week, String suffix, String value})>[];
    for (final row in await select(settings).get()) {
      final match = weekKey.firstMatch(row.key);
      if (match == null) continue;
      final week = int.parse(match[1]!);
      if (week < deletedWeekIdx) continue;
      await _storeSetting(row.key, null);
      if (week > deletedWeekIdx) {
        later.add((week: week, suffix: match[2] ?? '', value: row.value));
      }
    }
    for (final (:week, :suffix, :value) in later) {
      await _storeSetting('$prefix${week - 1}$suffix', value);
    }
  }
}

// ── Import ────────────────────────────────────────────────────────────────────

extension MesoExportQueries on AppDatabase {
  Future<MesoImportData> exportMesoToImportData(String mesoId) async {
    final meso = await (select(
      mesocycles,
    )..where((t) => t.id.equals(mesoId))).getSingle();

    final pDays = await (select(
      programDays,
    )..where((t) => t.mesocycleId.equals(mesoId))).get();
    final overrides = await (select(
      dayOverrides,
    )..where((t) => t.mesocycleId.equals(mesoId))).get();
    final slots = await (select(
      exerciseSlots,
    )..where((t) => t.mesocycleId.equals(mesoId))).get();
    final targets = await (select(
      weekTargets,
    )..where((t) => t.mesocycleId.equals(mesoId))).get();

    final exIds = slots.map((s) => s.exerciseId).toList();
    final allExs = await (select(
      exercises,
    )..where((t) => t.id.isIn(exIds))).get();
    final exMap = {for (final e in allExs) e.id: e};
    final slotToExMap = {for (final s in slots) s.id: exMap[s.exerciseId]};

    final importDays = <ImportDay>[];
    for (var d = 0; d < 7; d++) {
      final pDay = pDays.where((p) => p.dayIdx == d).firstOrNull;
      // We only care about days that have overrides (exercises) scheduled in AT LEAST one week.
      final dayOverrides = overrides.where((o) => o.dayIdx == d);
      if (dayOverrides.isEmpty) continue;

      // Use week 0 (base) for the exercise list structure, or the first available week.
      final baseOverride =
          dayOverrides.where((o) => o.weekIdx == 0).firstOrNull ??
          dayOverrides.first;
      final slotIds = baseOverride.exerciseIdsCsv
          .split(',')
          .where((s) => s.isNotEmpty);

      final importExs = <ImportExercise>[];
      for (final sId in slotIds) {
        final ex = slotToExMap[sId];
        if (ex == null) continue;

        final exTargets = targets.where((t) => t.slotId == sId).toList();
        final importTargets = exTargets
            .map(
              (t) => ImportWeekTarget(
                weekIdx: t.weekIdx,
                reps: t.reps,
                rir: t.rir,
              ),
            )
            .toList();

        importExs.add(
          ImportExercise(
            name: ex.name,
            muscleGroup: ex.group,
            weekTargets: importTargets,
          ),
        );
      }

      importDays.add(
        ImportDay(dayIdx: d, label: pDay?.label ?? '', exercises: importExs),
      );
    }

    return MesoImportData(
      name: meso.name,
      numWeeks: meso.numWeeks,
      deloadWeeks: MesoImportData.weeksWithin(
        meso.deloadWeeks.split(',').map(int.tryParse),
        meso.numWeeks,
      ),
      days: importDays,
    );
  }
}

typedef SharedPlanExport = ({MesoImportData data, List<String> notes});

extension MesoSharingQueries on AppDatabase {
  Future<SharedPlanExport> exportMesoForSharing(String mesoId) async {
    final meso = await (select(
      mesocycles,
    )..where((t) => t.id.equals(mesoId))).getSingle();
    final labels = {
      for (final day in await (select(
        programDays,
      )..where((t) => t.mesocycleId.equals(mesoId))).get())
        day.dayIdx: day.label?.trim() ?? '',
    };
    final overrides = {
      for (final row in await (select(
        dayOverrides,
      )..where((t) => t.mesocycleId.equals(mesoId))).get())
        (row.weekIdx, row.dayIdx): row.exerciseIdsCsv,
    };
    final addedSchedules = <int, String>{};
    for (var day = 0; day < 7; day++) {
      final added = overrides[(-1, day)] ?? await _addedSchedule(meso, day);
      if (added == null) continue;
      if (added == overrides[(_sourceWeeks(meso).last, day)] &&
          !overrides.containsKey((-1, day))) {
        continue;
      }
      addedSchedules[day] = added;
    }
    final addedTargets = await _addedTargets(meso);
    await _addReplacedTargets(mesoId, [
      for (final schedule in addedSchedules.values) ...schedule.split(','),
    ], addedTargets);
    final targets = {
      for (final row in await (select(
        weekTargets,
      )..where((t) => t.mesocycleId.equals(mesoId))).get())
        (row.weekIdx, row.slotId): row,
    };
    final slots = await (select(
      exerciseSlots,
    )..where((t) => t.mesocycleId.equals(mesoId))).get();
    final library = {
      for (final e in await exercisesByIds(
        slots.map((s) => s.exerciseId).toList(),
      ))
        e.id: e,
    };
    final slotExercises = {
      for (final slot in slots)
        if (library[slot.exerciseId] case final exercise?) slot.id: exercise,
    };
    final originals = {
      for (final slotId in slotExercises.keys)
        slotId: ?await getSetting(swappedSlotKey(mesoId, slotId)),
    };

    final supersets = [
      for (var day = 0; day < 7; day++)
        await _supersets(supersetsKey(mesoId, day)),
    ];

    final slotsByName = <String, List<String>>{};
    final exerciseIdsByName = <String, Set<String>>{};
    final standIns = <(ImportExercise, String)>[];

    WeekTarget? target(int week, String slotId) =>
        week < 0 ? addedTargets[slotId] : targets[(week, slotId)];

    ImportExercise shared(String slotId, List<int> weeks) {
      final exercise = slotExercises[slotId]!;
      final sameName = slotsByName.putIfAbsent(exercise.name, () => []);
      if (!sameName.contains(slotId)) sameName.add(slotId);
      (exerciseIdsByName[exercise.name] ??= {}).add(exercise.id);
      final result = ImportExercise(
        name: exercise.name,
        muscleGroup: exercise.group,
        slot: sameName.indexOf(slotId),
        weekTargets: [
          for (final week in weeks)
            ImportWeekTarget(
              weekIdx: week,
              reps: target(week, slotId)?.reps ?? const [10, 10, 10],
              rir: target(week, slotId)?.rir ?? const [2, 2, 2],
            ),
        ],
      );
      if (originals[slotId] case final original?) {
        standIns.add((result, original));
      }
      return result;
    }

    List<String> scheduled(int week, int day) =>
        ((week < 0 ? addedSchedules[day] : overrides[(week, day)]) ??
                overrides[(-1, day)] ??
                '')
            .split(',')
            .where(slotExercises.containsKey)
            .toList();

    List<int> baseWeeks(List<int> changed) => [
      for (var w = 0; w < meso.numWeeks; w++)
        if (!changed.contains(w)) w,
    ];

    ImportSlot sharedSlot(String slotId) {
      final name = slotExercises[slotId]!.name;
      return (name: name, slot: slotsByName[name]!.indexOf(slotId));
    }

    ImportDay? sharedDay(int day) {
      final weeks = [for (var w = 0; w < meso.numWeeks; w++) scheduled(w, day)];
      final base = weeks.first.join(',');
      final changed = [
        if (addedSchedules.containsKey(day)) -1,
        for (var w = 1; w < meso.numWeeks; w++)
          if (weeks[w].join(',') != base) w,
      ];
      final label = labels[day] ?? '';
      final isUnused =
          label.isEmpty &&
          weeks.every((week) => week.isEmpty) &&
          scheduled(-1, day).isEmpty;
      if (isUnused) return null;
      final exercises = [
        for (final slot in weeks.first) shared(slot, baseWeeks(changed)),
      ];
      final changedWeeks = {
        for (final week in changed)
          week: [
            for (final slot in scheduled(week, day)) shared(slot, [week]),
          ],
      };
      final slotIds = {
        ...weeks.first,
        for (final week in changed) ...scheduled(week, day),
      };
      return ImportDay(
        dayIdx: day,
        label: label,
        exercises: exercises,
        changedWeeks: changedWeeks,
        supersets: [
          for (final group in supersetsAmong(slotIds, supersets[day]))
            group.map(sharedSlot).toList(),
        ],
      );
    }

    final data = MesoImportData(
      name: meso.name,
      numWeeks: meso.numWeeks,
      deloadWeeks: MesoImportData.weeksWithin(
        meso.deloadWeeks.split(',').map(int.tryParse),
        meso.numWeeks,
      ),
      days: [for (var day = 0; day < 7; day++) ?sharedDay(day)],
    );
    for (final (exercise, original) in standIns) {
      final name = slotExercises[original]?.name;
      if (slotsByName[name]?.contains(original) ?? false) {
        exercise.standsInFor = sharedSlot(original);
      }
    }
    return (
      data: data,
      notes: [
        for (final MapEntry(:key, :value) in exerciseIdsByName.entries)
          if (value.length > 1)
            'You have more than one exercise called "$key". '
                'They become one exercise in the copy.',
      ],
    );
  }
}

extension MesoImportQueries on AppDatabase {
  Future<Mesocycle> importMesoFromPlan(MesoImportData data) async {
    if (hasDispatcher)
      return dispatch<Mesocycle>('importMesoFromPlan', {
        'data': data.toJson(),
      }, (v) => Mesocycle.fromJson(Map<String, dynamic>.from(v as Map)));
    final mesoId = newId();

    await transaction(() async {
      await (update(mesocycles)..where((t) => t.isActive.equals(true))).write(
        const MesocyclesCompanion(isActive: Value(false)),
      );

      await into(mesocycles).insert(
        MesocyclesCompanion.insert(
          id: mesoId,
          name: data.name,
          startDate: DateTime.now(),
          isActive: const Value(true),
          numWeeks: Value(data.numWeeks),
          deloadWeeks: Value(
            (MesoImportData.weeksWithin(
              data.deloadWeeks,
              data.numWeeks,
            ).toList()..sort()).join(','),
          ),
        ),
      );

      // Resolve / create all exercises and slots up-front
      final exIdByName = <String, String>{};
      final slotIds = <(String, int), String>{};
      for (final day in data.days) {
        for (final ex in day.everyExercise) {
          final key = (ex.name, ex.slot);
          if (slotIds.containsKey(key)) continue;
          final exerciseId = exIdByName[ex.name] ??=
              (await findOrCreateExerciseByName(ex.name, ex.muscleGroup)).id;
          slotIds[key] = (await createExerciseSlot(mesoId, exerciseId)).id;
        }
      }

      for (final exercise in data.days.expand((day) => day.everyExercise)) {
        final original = exercise.standsInFor;
        final originalId = slotIds[(original?.name, original?.slot)];
        if (originalId == null) continue;
        await setSetting(
          swappedSlotKey(mesoId, slotIds[(exercise.name, exercise.slot)]!),
          originalId,
        );
      }

      // ProgramDays
      for (final day in data.days) {
        await into(programDays).insert(
          ProgramDaysCompanion.insert(
            mesocycleId: mesoId,
            dayIdx: day.dayIdx,
            label: Value(day.label.isEmpty ? null : day.label),
          ),
        );
      }

      for (final day in data.days) {
        await _storeSupersets(supersetsKey(mesoId, day.dayIdx), [
          for (final group in day.supersets)
            [for (final (:name, :slot) in group) ?slotIds[(name, slot)]],
        ]);
      }

      // DayOverrides + WeekTargets per week
      for (var w = -1; w < data.numWeeks; w++) {
        for (final day in data.days) {
          if (w < 0 && !day.changedWeeks.containsKey(w)) continue;
          final scheduled = day.exercisesForWeek(w);

          await into(dayOverrides).insertOnConflictUpdate(
            DayOverridesCompanion.insert(
              mesocycleId: mesoId,
              weekIdx: w,
              dayIdx: day.dayIdx,
              exerciseIdsCsv: scheduled
                  .map((e) => slotIds[(e.name, e.slot)]!)
                  .join(','),
            ),
          );

          for (final ex in scheduled) {
            final t = ex.targetForWeek(w);
            await into(weekTargets).insertOnConflictUpdate(
              WeekTargetsCompanion.insert(
                mesocycleId: mesoId,
                weekIdx: w,
                slotId: slotIds[(ex.name, ex.slot)]!,
                reps: t.reps,
                rir: t.rir,
              ),
            );
          }
        }
      }
    });

    return (select(mesocycles)..where((t) => t.id.equals(mesoId))).getSingle();
  }
}

/// Commands that would move or delete the dated sessions of a history block.
/// Every other command treats a history block like any other block.
const historyRefusedCommands = {
  'setMesoCurrentWeek',
  'setMesoNumWeeks',
  'deleteWeek',
  'swapDays',
  'clearDay',
  'duplicateDay',
};

void _requireAllowedOnHistory(String command, String mesoId) {
  if (historyRefusedCommands.contains(command) && isHistoryBlock(mesoId)) {
    throw const ProtocolException('history_block', historyDatesMessage);
  }
}

// ── History import ────────────────────────────────────────────────────────────

extension HistoryImportQueries on AppDatabase {
  /// Adds the sets that have not been imported before. Imported sets are never
  /// rewritten, deleted ones stay deleted for as long as their history block
  /// exists, and rows that may be changed versions of imported sets are only
  /// reported.
  Future<HistoryImportResult> importHistory(HistoryImportData data) async {
    data.validate();
    if (hasDispatcher)
      return dispatch<HistoryImportResult>(
        'importHistory',
        {'data': data.toJson()},
        (v) =>
            HistoryImportResult.fromJson(Map<String, dynamic>.from(v as Map)),
      );
    return transaction(() => _HistoryWriter(this, data).write());
  }
}

typedef _Values = ({
  double? source,
  double? kilograms,
  String? unit,
  int reps,
  double? rpe,
  bool warmup,
});

typedef _Remembered = ({_Values seen, _Values imported});

const _sameWeight = 0.05;

_Values _valuesOf(HistorySet set) => (
  source: set.sourceWeight,
  kilograms: set.weight,
  unit: set.unit,
  reps: set.reps,
  rpe: set.rpe,
  warmup: set.warmup,
);

bool _sameKilograms(_Values a, _Values b) {
  final left = a.kilograms, right = b.kilograms;
  if (a.reps != b.reps || a.rpe != b.rpe) return false;
  if (left == null || right == null) return left == right;
  return (left - right).abs() <= _sameWeight;
}

bool _sameAsExported(_Values a, _Values b) =>
    a.reps == b.reps &&
    a.rpe == b.rpe &&
    a.source == b.source &&
    (a.unit == null || b.unit == null || a.unit == b.unit);

/// Matches the sets of one exercise in one workout against those imported
/// before, and sorts the rest into new, changed and uncertain ones.
class _HistoryMatch {
  _HistoryMatch(this.known, List<HistorySet> incoming) {
    final unmatched = {for (var i = 0; i < known.length; i++) i};
    var rest = incoming;
    for (final imported in [false, true]) {
      for (final sameTag in [true, false]) {
        for (final same in [_sameKilograms, _sameAsExported]) {
          final left = <HistorySet>[];
          for (final set in rest) {
            final values = _valuesOf(set);
            final index = unmatched.where((i) {
              final earlier = imported ? known[i].imported : known[i].seen;
              return (!sameTag || earlier.warmup == set.warmup) &&
                  same(earlier, values);
            }).firstOrNull;
            if (index == null) {
              left.add(set);
              continue;
            }
            unmatched.remove(index);
            if (!set.writable && known[index].seen.warmup != set.warmup) {
              _borrowed.add((index, set));
            } else {
              _see(index, set);
            }
          }
          rest = left;
        }
      }
    }
    _unmatched = unmatched;
    _rest = rest;
  }

  final List<_Remembered> known;
  late final Set<int> _unmatched;
  late final List<HistorySet> _rest;
  final fresh = <HistorySet>[];
  final differing = <HistorySet>[];
  final held = <HistorySet>[];
  final _borrowed = <(int, HistorySet)>[];

  void _see(int index, HistorySet set) {
    final imported = known[index].imported;
    final values = _valuesOf(set);
    known[index] = (seen: values, imported: imported);
    if (!_sameKilograms(imported, values) &&
        !_sameAsExported(imported, values)) {
      differing.add(set);
    }
  }

  /// Pairs leftover sets as edits only when the warmups and the working sets
  /// each have as many changed rows as unmatched ones. Otherwise any of the
  /// changed rows could be new, so they are all held back. Warmups that are
  /// left out anyway do not count, but then the pairing is not remembered,
  /// because one of them could be the unmatched set. A left out warmup that
  /// matched a working set may only look like it, so new working values are
  /// held back then too.
  void resolve({required bool unsure}) {
    if (_borrowed.isNotEmpty && _rest.any((set) => set.writable)) {
      held.addAll(_rest);
      return;
    }
    for (final (index, set) in _borrowed) {
      _see(index, set);
    }
    if (_unmatched.isEmpty) {
      fresh.addAll(_rest);
      return;
    }
    Iterable<int> earlier(bool warmup) =>
        _unmatched.where((i) => known[i].seen.warmup == warmup);
    final changed = _rest
        .where((set) => set.writable || earlier(set.warmup).isNotEmpty)
        .toList();
    List<HistorySet> tagged(bool warmup) =>
        changed.where((set) => set.warmup == warmup).toList();
    if (unsure ||
        [true, false].any((w) => earlier(w).length != tagged(w).length)) {
      held.addAll(_rest);
      return;
    }
    final certain = changed.length == _rest.length;
    for (final warmup in [true, false]) {
      final sets = tagged(warmup);
      for (final (position, index) in earlier(warmup).toList().indexed) {
        certain ? _see(index, sets[position]) : differing.add(sets[position]);
      }
    }
  }
}

class _HistoryWriter {
  _HistoryWriter(this.db, this.data)
    : mesoId = historyBlockId(data.source, data.year);

  final AppDatabase db;
  final HistoryImportData data;
  final String mesoId;
  final _slots = <int, ExerciseSlot>{};

  String get _memoryPrefix => 'history-import:$mesoId:';

  Future<HistoryImportResult> write() async {
    var block = await (db.select(
      db.mesocycles,
    )..where((t) => t.id.equals(mesoId))).getSingleOrNull();
    block ??= await _createBlock();
    var numWeeks = block.numWeeks;
    var result = const HistoryImportResult();
    for (final workout in data.workouts) {
      final written = await _writeWorkout(workout);
      result += written;
      final weeks = historyWeek(workout.start) + 1;
      if (written.added > 0 && weeks > numWeeks) numWeeks = weeks;
    }
    if (numWeeks != block.numWeeks) {
      await (db.update(db.mesocycles)..where((t) => t.id.equals(mesoId))).write(
        MesocyclesCompanion(numWeeks: Value(numWeeks)),
      );
    }
    return result;
  }

  Future<Mesocycle> _createBlock() async {
    await _removeLeftovers();
    await db
        .into(db.mesocycles)
        .insert(
          MesocyclesCompanion.insert(
            id: mesoId,
            name: '${data.source.label} history ${data.year}',
            startDate: data.startDate,
            isActive: const Value(false),
            numWeeks: const Value(1),
          ),
        );
    return (db.select(
      db.mesocycles,
    )..where((t) => t.id.equals(mesoId))).getSingle();
  }

  /// Databases without foreign keys keep a deleted block's rows.
  Future<void> _removeLeftovers() async {
    final sessions = db.selectOnly(db.sessionLogs)
      ..addColumns([db.sessionLogs.id])
      ..where(db.sessionLogs.mesocycleId.equals(mesoId));
    await (db.delete(
      db.setEntries,
    )..where((t) => t.sessionId.isInQuery(sessions))).go();
    await (db.delete(
      db.sessionLogs,
    )..where((t) => t.mesocycleId.equals(mesoId))).go();
    await (db.delete(
      db.exerciseSlots,
    )..where((t) => t.mesocycleId.equals(mesoId))).go();
    await (db.delete(
      db.settings,
    )..where((t) => t.key.like('$_memoryPrefix%'))).go();
  }

  Future<HistoryImportResult> _writeWorkout(HistoryWorkout workout) async {
    final key = '$_memoryPrefix${historyId([data.source.name, workout.start])}';
    final saved = await db.getSetting(key);
    final memory = _decodeMemory(saved);
    final incoming = <String, List<HistorySet>>{};
    for (final set in workout.sets) {
      (incoming[data.exercises[set.exercise].title] ??= []).add(set);
    }
    final unsure = {
      for (final index in workout.unsure) data.exercises[index].title,
    };
    var added = 0;
    final differing = <HistoryNote>[], held = <HistoryNote>[];
    SessionLog? session;
    for (final MapEntry(key: title, value: sets) in incoming.entries) {
      sets.sort((a, b) => a.ordinal.compareTo(b.ordinal));
      final known = memory[title] ?? [];
      final match = _HistoryMatch(known, sets)
        ..resolve(unsure: unsure.contains(title));
      HistoryNote note(HistorySet set) => HistoryNote(
        start: workout.start,
        title: title,
        reps: set.reps,
        weight: set.sourceWeight,
      );
      differing.addAll(match.differing.map(note));
      held.addAll(match.held.where((set) => set.writable).map(note));
      for (final set in match.fresh.where((set) => set.writable)) {
        final id = historyId([
          data.source.name,
          workout.start,
          title,
          known.length,
        ]);
        known.add((seen: _valuesOf(set), imported: _valuesOf(set)));
        final existing = await (db.select(
          db.setEntries,
        )..where((t) => t.id.equals(id))).getSingleOrNull();
        if (existing != null) continue;
        session ??= await _session(workout);
        final slot = _slots[set.exercise] ??= await _slot(
          data.exercises[set.exercise],
        );
        await db
            .into(db.setEntries)
            .insert(
              SetEntriesCompanion.insert(
                id: id,
                sessionId: session.id,
                exerciseId: slot.exerciseId,
                slotId: Value(slot.id),
                setIndex: await _nextSetIndex(session.id, slot),
                weight: Value(set.weight),
                reps: Value(set.reps),
                rir: Value(set.rir),
                done: const Value(true),
                loggedAt: Value(workout.at),
              ),
            );
        added++;
      }
      if (known.isNotEmpty) memory[title] = known;
    }
    final remembered = _encodeMemory(memory);
    if (memory.isNotEmpty && remembered != saved) {
      await db.setSetting(key, remembered);
    }
    return HistoryImportResult(added: added, differing: differing, held: held);
  }

  static List<Object?> _encodeValues(_Values values) => [
    values.source,
    values.kilograms,
    values.unit,
    values.reps,
    values.rpe,
    values.warmup,
  ];

  static _Values _decodeValues(List<dynamic> json) => (
    source: (json[0] as num?)?.toDouble(),
    kilograms: (json[1] as num?)?.toDouble(),
    unit: json[2] as String?,
    reps: json[3] as int,
    rpe: (json[4] as num?)?.toDouble(),
    warmup: json[5] as bool,
  );

  static Map<String, List<_Remembered>> _decodeMemory(String? saved) => {
    if (saved != null)
      for (final entry in (jsonDecode(saved) as Map<String, dynamic>).entries)
        entry.key: [
          for (final values in entry.value as List)
            (
              seen: _decodeValues(values[0] as List),
              imported: _decodeValues((values[1] ?? values[0]) as List),
            ),
        ],
  };

  static String _encodeMemory(Map<String, List<_Remembered>> memory) =>
      jsonEncode({
        for (final entry in memory.entries)
          entry.key: [
            for (final (:seen, :imported) in entry.value)
              [
                _encodeValues(seen),
                seen == imported ? null : _encodeValues(imported),
              ],
          ],
      });

  Future<SessionLog> _session(HistoryWorkout workout) async {
    final week = historyWeek(workout.start);
    final dayIdx = historyDate(workout.start).weekday - DateTime.monday;
    final existing = await db.getSessionLog(mesoId, week, dayIdx);
    if (existing != null) return existing;
    final id = historyId([
      'session',
      data.source.name,
      workout.start.substring(0, 10),
    ]);
    await db
        .into(db.sessionLogs)
        .insert(
          SessionLogsCompanion.insert(
            id: id,
            mesocycleId: mesoId,
            weekIdx: week,
            dayIdx: dayIdx,
            startedAt: Value(workout.at),
          ),
        );
    return (db.select(
      db.sessionLogs,
    )..where((t) => t.id.equals(id))).getSingle();
  }

  Future<ExerciseSlot> _slot(HistoryExercise choice) async {
    final exerciseId = await _exerciseId(choice);
    final query = db.select(db.exerciseSlots)
      ..where(
        (t) => t.mesocycleId.equals(mesoId) & t.exerciseId.equals(exerciseId),
      )
      ..limit(1);
    final existing = await query.getSingleOrNull();
    if (existing != null) return existing;
    await db
        .into(db.exerciseSlots)
        .insert(
          ExerciseSlotsCompanion.insert(
            id: historyId(['slot', mesoId, exerciseId]),
            mesocycleId: mesoId,
            exerciseId: exerciseId,
          ),
        );
    return query.getSingle();
  }

  Future<String> _exerciseId(HistoryExercise choice) async {
    final id = choice.id;
    final query = db.select(db.exercises)
      ..where((t) => id == null ? t.name.equals(choice.name) : t.id.equals(id))
      ..limit(1);
    final existing = await query.getSingleOrNull();
    if (existing != null) return existing.id;
    if (id != null) {
      throw FormatException('"${choice.name}" no longer exists.');
    }
    final created = newId();
    await db
        .into(db.exercises)
        .insert(
          ExercisesCompanion.insert(
            id: created,
            name: choice.name,
            group: choice.group,
          ),
        );
    return created;
  }

  Future<int> _nextSetIndex(String sessionId, ExerciseSlot slot) async {
    final highest = db.setEntries.setIndex.max();
    final row =
        await (db.selectOnly(db.setEntries)
              ..addColumns([highest])
              ..where(
                db.setEntries.sessionId.equals(sessionId) &
                    (db.setEntries.exerciseId.equals(slot.exerciseId) |
                        db.setEntries.slotId.equals(slot.id)),
              ))
            .getSingle();
    return (row.read(highest) ?? -1) + 1;
  }
}

// ── Wipe ──────────────────────────────────────────────────────────────────────

extension WipeQueries on AppDatabase {
  Future<void> wipeAllData() async {
    if (hasDispatcher) return dispatch<void>('wipeAllData', {});
    await transaction(() async {
      await delete(setEntries).go();
      await delete(sessionLogs).go();
      await delete(dayOverrides).go();
      await delete(weekTargets).go();
      await delete(mesocycles).go();
      await delete(exercises).go();
      for (final prefix in [
        'supersets:',
        'workout_supersets:',
        'swapped_slot:',
        'replaced_slot:',
        'deleted_weeks:',
        'history-import:',
        'weekly-review:',
        'weekly-effort:',
        'deload-guidance:',
      ]) {
        await _deleteSettings(prefix);
      }
      await _deleteSettings(exerciseNoteKey(''));
    });
  }
}

// ── Settings queries ──────────────────────────────────────────────────────────

extension SettingsQueries on AppDatabase {
  Future<String?> getSetting(String key) async {
    final row = await (select(
      settings,
    )..where((t) => t.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Future<void> setSetting(String key, String value) {
    if (hasDispatcher)
      return dispatch<void>('setSetting', {'key': key, 'value': value});
    return into(
      settings,
    ).insertOnConflictUpdate(SettingsCompanion.insert(key: key, value: value));
  }
}

// ── Day mutation queries ──────────────────────────────────────────────────────

extension DayMutationQueries on AppDatabase {
  Future<void> clearDay(String mesoId, int dayIdx) async {
    _requireAllowedOnHistory('clearDay', mesoId);
    if (hasDispatcher)
      return dispatch<void>('clearDay', {'mesoId': mesoId, 'dayIdx': dayIdx});
    await transaction(() async {
      await (update(programDays)..where(
            (t) => t.mesocycleId.equals(mesoId) & t.dayIdx.equals(dayIdx),
          ))
          .write(const ProgramDaysCompanion(label: Value(null)));
      await _clearSupersets(mesoId, dayIdx);
      await (delete(dayOverrides)..where(
            (t) => t.mesocycleId.equals(mesoId) & t.dayIdx.equals(dayIdx),
          ))
          .go();
    });
  }

  Future<void> duplicateDay(String mesoId, int fromIdx, int toIdx) async {
    _requireAllowedOnHistory('duplicateDay', mesoId);
    if (hasDispatcher)
      return dispatch<void>('duplicateDay', {
        'mesoId': mesoId,
        'fromIdx': fromIdx,
        'toIdx': toIdx,
      });
    await transaction(() async {
      await clearDay(mesoId, toIdx);

      final sourceP =
          await (select(programDays)..where(
                (t) => t.mesocycleId.equals(mesoId) & t.dayIdx.equals(fromIdx),
              ))
              .getSingleOrNull();
      if (sourceP != null) {
        await upsertProgramDay(mesoId, toIdx, sourceP.label);
      }

      final overrides =
          await (select(dayOverrides)..where(
                (t) => t.mesocycleId.equals(mesoId) & t.dayIdx.equals(fromIdx),
              ))
              .get();
      final swaps = await _copyOneWeekSwaps(mesoId, overrides);
      for (final ov in overrides) {
        await into(dayOverrides).insertOnConflictUpdate(
          DayOverridesCompanion.insert(
            mesocycleId: mesoId,
            weekIdx: ov.weekIdx,
            dayIdx: toIdx,
            exerciseIdsCsv: [
              for (final id in ov.exerciseIdsCsv.split(',')) swaps[id] ?? id,
            ].join(','),
          ),
        );
      }
      final groups = await _supersets(supersetsKey(mesoId, fromIdx));
      await _storeSetting(
        supersetsKey(mesoId, toIdx),
        groups.isEmpty
            ? null
            : jsonEncode([
                for (final group in groups)
                  [for (final id in group) swaps[id] ?? id],
              ]),
      );
    });
  }

  /// Gives a copied day its own slots for one-week swaps, so that a later
  /// replacement on one day leaves the other alone.
  Future<Map<String, String>> _copyOneWeekSwaps(
    String mesoId,
    List<DayOverride> schedules,
  ) async {
    final copies = <String, String>{};
    final slotIds = {
      for (final schedule in schedules) ...schedule.exerciseIdsCsv.split(','),
    };
    for (final slot in await getSlotsByIds(slotIds.toList())) {
      final standsInFor = await getSetting(swappedSlotKey(mesoId, slot.id));
      if (standsInFor == null) continue;
      final copy = await createExerciseSlot(mesoId, slot.exerciseId);
      await setSetting(swappedSlotKey(mesoId, copy.id), standsInFor);
      final targets = await (select(
        weekTargets,
      )..where((t) => t.slotId.equals(slot.id))).get();
      for (final target in targets) {
        await into(
          weekTargets,
        ).insertOnConflictUpdate(target.copyWith(slotId: copy.id));
      }
      copies[slot.id] = copy.id;
    }
    return copies;
  }

  Future<void> swapDays(String mesoId, int dayA, int dayB) async {
    _requireAllowedOnHistory('swapDays', mesoId);
    if (hasDispatcher)
      return dispatch<void>('swapDays', {
        'mesoId': mesoId,
        'dayA': dayA,
        'dayB': dayB,
      });
    if (dayA == dayB) return;
    await transaction(() async {
      // 1. Swap ProgramDays labels
      final pA =
          await (select(programDays)..where(
                (t) => t.mesocycleId.equals(mesoId) & t.dayIdx.equals(dayA),
              ))
              .getSingleOrNull();
      final pB =
          await (select(programDays)..where(
                (t) => t.mesocycleId.equals(mesoId) & t.dayIdx.equals(dayB),
              ))
              .getSingleOrNull();

      await upsertProgramDay(mesoId, dayA, pB?.label);
      await upsertProgramDay(mesoId, dayB, pA?.label);

      // 2. Swap DayOverrides (all weeks)
      await customUpdate(
        'UPDATE day_overrides SET day_idx = -1 WHERE mesocycle_id = ? AND day_idx = ?',
        variables: [Variable(mesoId), Variable(dayA)],
      );
      await customUpdate(
        'UPDATE day_overrides SET day_idx = ? WHERE mesocycle_id = ? AND day_idx = ?',
        variables: [Variable(dayA), Variable(mesoId), Variable(dayB)],
      );
      await customUpdate(
        'UPDATE day_overrides SET day_idx = ? WHERE mesocycle_id = ? AND day_idx = -1',
        variables: [Variable(dayB), Variable(mesoId)],
      );

      // 3. Swap SessionLogs (all weeks)
      await customUpdate(
        'UPDATE session_logs SET day_idx = -1 WHERE mesocycle_id = ? AND day_idx = ?',
        variables: [Variable(mesoId), Variable(dayA)],
      );
      await customUpdate(
        'UPDATE session_logs SET day_idx = ? WHERE mesocycle_id = ? AND day_idx = ?',
        variables: [Variable(dayA), Variable(mesoId), Variable(dayB)],
      );
      await customUpdate(
        'UPDATE session_logs SET day_idx = ? WHERE mesocycle_id = ? AND day_idx = -1',
        variables: [Variable(dayB), Variable(mesoId)],
      );

      await _swapSettings(
        supersetsKey(mesoId, dayA),
        supersetsKey(mesoId, dayB),
      );
      final weeks = {
        ...(await _workoutSupersets(mesoId, dayA)).keys,
        ...(await _workoutSupersets(mesoId, dayB)).keys,
      };
      for (final week in weeks) {
        await _swapSettings(
          workoutSupersetsKey(mesoId, week, dayA),
          workoutSupersetsKey(mesoId, week, dayB),
        );
      }
    });
  }

  Future<void> _swapSettings(String keyA, String keyB) async {
    final valueA = await getSetting(keyA);
    await _storeSetting(keyA, await getSetting(keyB));
    await _storeSetting(keyB, valueA);
  }
}

// ── Superset queries ──────────────────────────────────────────────────────────

extension SupersetQueries on AppDatabase {
  Future<void> setSupersets(
    String mesoId,
    int dayIdx,
    Supersets groups, {
    List<String>? newSchedule,
  }) async {
    if (hasDispatcher)
      return dispatch<void>('setSupersets', {
        'mesoId': mesoId,
        'dayIdx': dayIdx,
        'groups': groups,
        'newSchedule': newSchedule,
      });
    await transaction(() async {
      final key = supersetsKey(mesoId, dayIdx);
      final before = await _supersets(key);
      final workouts = await _workoutSupersets(mesoId, dayIdx);
      for (final week in workouts.keys) {
        await _rebaseWorkout(
          mesoId,
          week,
          dayIdx,
          before: before,
          after: groups,
          newSchedule: newSchedule,
        );
      }
      await _storeSupersets(key, groups);
      if (newSchedule == null) return;
      final meso = await (select(
        mesocycles,
      )..where((t) => t.id.equals(mesoId))).getSingle();
      for (var week = -1; week < meso.numWeeks; week++) {
        await setDayOverride(mesoId, week, dayIdx, newSchedule);
      }
      await _keepSwaps(mesoId, newSchedule);
    });
  }

  /// Groups one workout differently from the plan. Null follows the plan.
  Future<void> setWorkoutSupersets(
    String mesoId,
    int weekIdx,
    int dayIdx,
    Supersets? groups,
  ) {
    if (hasDispatcher)
      return dispatch<void>('setWorkoutSupersets', {
        'mesoId': mesoId,
        'weekIdx': weekIdx,
        'dayIdx': dayIdx,
        'groups': groups,
      });
    return _storeSetting(
      workoutSupersetsKey(mesoId, weekIdx, dayIdx),
      groups == null ? null : jsonEncode(groups),
    );
  }

  /// Keeps the old exercise in the group, because other weeks may still use it.
  Future<void> swapInSupersets(
    String mesoId,
    int dayIdx,
    String oldSlotId,
    String newSlotId,
  ) async {
    if (!await _isGrouped(mesoId, dayIdx, oldSlotId)) return;
    if (hasDispatcher)
      return dispatch<void>('swapInSupersets', {
        'mesoId': mesoId,
        'dayIdx': dayIdx,
        'oldSlotId': oldSlotId,
        'newSlotId': newSlotId,
      });
    await transaction(() async {
      final workouts = await _workoutSupersets(mesoId, dayIdx);
      final keys = [
        supersetsKey(mesoId, dayIdx),
        for (final week in workouts.keys)
          workoutSupersetsKey(mesoId, week, dayIdx),
      ];
      for (final key in keys) {
        final groups = await _supersets(key);
        if (groups.any((group) => group.contains(oldSlotId))) {
          await _storeSetting(
            key,
            jsonEncode(swapSupersetMember(groups, oldSlotId, newSlotId)),
          );
        }
      }
    });
  }

  Future<void> _rebaseWorkout(
    String mesoId,
    int weekIdx,
    int dayIdx, {
    required Supersets before,
    required Supersets after,
    List<String>? newSchedule,
  }) async {
    final key = workoutSupersetsKey(mesoId, weekIdx, dayIdx);
    final oldSchedule = await _scheduledSlots(mesoId, weekIdx, dayIdx);
    final schedule = newSchedule ?? oldSchedule;
    final rebased = rebaseSupersets(
      await _supersets(key),
      before: before,
      after: after,
      oldSchedule: oldSchedule,
      newSchedule: schedule,
    );
    final followsPlan = sameSupersets(rebased, supersetsAmong(schedule, after));
    await _storeSetting(key, followsPlan ? null : jsonEncode(rebased));
  }

  Future<List<String>> _scheduledSlots(
    String mesoId,
    int weekIdx,
    int dayIdx,
  ) async {
    final day =
        await getDayOverride(mesoId, weekIdx, dayIdx) ??
        await getDayOverride(mesoId, -1, dayIdx);
    return day?.exerciseIdsCsv.split(',') ?? const [];
  }

  Future<bool> _isGrouped(String mesoId, int dayIdx, String slotId) async {
    final stored = [
      await getSetting(supersetsKey(mesoId, dayIdx)),
      ...(await _workoutSupersets(mesoId, dayIdx)).values,
    ];
    return stored
        .expand(decodeSupersets)
        .any((group) => group.contains(slotId));
  }

  Future<Supersets> _supersets(String key) async =>
      decodeSupersets(await getSetting(key));

  Future<Map<int, String>> _workoutSupersets(String mesoId, int dayIdx) async {
    final prefix = 'workout_supersets:$mesoId:';
    final suffix = ':$dayIdx';
    final rows = await (select(
      settings,
    )..where((t) => t.key.like('$prefix%$suffix'))).get();
    return {
      for (final row in rows)
        if (int.tryParse(
              row.key.substring(prefix.length, row.key.length - suffix.length),
            )
            case final week?)
          week: row.value,
    };
  }

  Future<void> _clearSupersets(String mesoId, int dayIdx) async {
    await _storeSetting(supersetsKey(mesoId, dayIdx), null);
    for (final week in (await _workoutSupersets(mesoId, dayIdx)).keys) {
      await _storeSetting(workoutSupersetsKey(mesoId, week, dayIdx), null);
    }
  }

  Future<void> _storeSupersets(String key, Supersets groups) {
    final complete = groups.where((group) => group.length > 1).toList();
    return _storeSetting(key, complete.isEmpty ? null : jsonEncode(complete));
  }

  Future<void> _storeSetting(String key, String? value) => value == null
      ? (delete(settings)..where((t) => t.key.equals(key))).go()
      : setSetting(key, value);

  Future<void> _deleteSettings(String prefix) =>
      (delete(settings)..where((t) => t.key.like('$prefix%'))).go();
}

extension MesoMetadataQueries on AppDatabase {
  Future<void> setMesoNumWeeks(String id, int numWeeks) async {
    _requireAllowedOnHistory('setMesoNumWeeks', id);
    if (hasDispatcher)
      return dispatch<void>('setMesoNumWeeks', {
        'id': id,
        'numWeeks': numWeeks,
      });
    await transaction(() async {
      final meso = await (select(
        mesocycles,
      )..where((t) => t.id.equals(id))).getSingle();
      if (numWeeks > meso.numWeeks && meso.numWeeks > 0) {
        await _fillNewWeeks(meso, numWeeks);
      }
      await (update(mesocycles)..where((t) => t.id.equals(id))).write(
        MesocyclesCompanion(numWeeks: Value(numWeeks)),
      );
    });
  }

  Future<List<String>> _withoutOneWeekSwaps(DayOverride source) async {
    final scheduledElsewhere = {
      for (final other in await getOverridesForDay(
        source.mesocycleId,
        source.dayIdx,
      ))
        if (other.weekIdx != source.weekIdx) ...other.exerciseIdsCsv.split(','),
    };
    return [
      for (final id in source.exerciseIdsCsv.split(','))
        if (scheduledElsewhere.contains(id))
          id
        else
          await getSetting(swappedSlotKey(source.mesocycleId, id)) ?? id,
    ];
  }

  /// Replacements for the rest of the plan made in the weeks after [source], up
  /// to [lastWeek], as when they were made during a final deload.
  Future<Map<String, String>> _laterReplacements(
    DayOverride source,
    int lastWeek,
  ) async {
    final mesoId = source.mesocycleId;
    final sourceSlots = source.exerciseIdsCsv.split(',');
    final plannedSlots = await _withoutOneWeekSwaps(source);
    final replacements = <String, String>{};
    for (var week = source.weekIdx + 1; week <= lastWeek; week++) {
      final later = await getDayOverride(mesoId, week, source.dayIdx);
      if (later == null) continue;
      final laterSlots = await _withoutOneWeekSwaps(later);
      final missing = plannedSlots.where((id) => !laterSlots.contains(id));
      for (final slotId in laterSlots) {
        if (sourceSlots.contains(slotId)) continue;
        for (final replaced in [
          ...await _replacedSlots(mesoId, slotId),
          ...await _replacedAlongside(mesoId, slotId, missing),
        ]) {
          replacements[replaced] = slotId;
        }
      }
    }
    return replacements;
  }

  /// The slots among [candidates] that replaced the same slot as [slotId] in
  /// other weeks.
  Future<List<String>> _replacedAlongside(
    String mesoId,
    String slotId,
    Iterable<String> candidates,
  ) async {
    final replaced = await _replacedSlots(mesoId, slotId);
    return [
      for (final other in candidates)
        if ((await _replacedSlots(mesoId, other)).any(replaced.contains)) other,
    ];
  }

  /// Gives each of [slotIds] without a target that of the slot it replaced, or
  /// of another slot that replaced the same one.
  Future<void> _addReplacedTargets(
    String mesoId,
    List<String> slotIds,
    Map<String, WeekTarget> targets,
  ) async {
    for (final slotId in slotIds) {
      if (targets.containsKey(slotId)) continue;
      final target = [
        ...await _replacedSlots(mesoId, slotId),
        ...await _replacedAlongside(mesoId, slotId, targets.keys),
      ].map((replaced) => targets[replaced]).nonNulls.firstOrNull;
      if (target != null) targets[slotId] = target.copyWith(slotId: slotId);
    }
  }

  /// The targets of an added week, from the default or the last training week
  /// that has one.
  Future<Map<String, WeekTarget>> _addedTargets(Mesocycle meso) async => {
    for (final week in [..._sourceWeeks(meso), -1])
      ...await getWeekTargets(meso.id, week),
  };

  /// The weeks that added weeks take after: all but deloads, unless there are
  /// only deloads.
  List<int> _sourceWeeks(Mesocycle meso) {
    final deloads = meso.deloadWeeks.split(',').map(int.tryParse).toSet();
    final training = [
      for (var week = 0; week < meso.numWeeks; week++)
        if (!deloads.contains(week)) week,
    ];
    return training.isEmpty ? [meso.numWeeks - 1] : training;
  }

  /// The slots of an added week on a day without a default schedule.
  Future<String?> _addedSchedule(Mesocycle meso, int day) async {
    if (await getDayOverride(meso.id, -1, day) != null) return null;
    final source = await getDayOverride(meso.id, _sourceWeeks(meso).last, day);
    if (source == null) return null;
    final replacements = await _laterReplacements(source, meso.numWeeks - 1);
    return [
      for (final id in await _withoutOneWeekSwaps(source))
        replacements[id] ?? id,
    ].join(',');
  }

  Future<void> _fillNewWeeks(Mesocycle meso, int numWeeks) async {
    final targets = await _addedTargets(meso);
    for (var week = meso.numWeeks; week < numWeeks; week++) {
      for (var day = 0; day < 7; day++) {
        if (await getDayOverride(meso.id, week, day) != null) continue;
        final added = await _addedSchedule(meso, day);
        if (added == null) continue;
        await into(dayOverrides).insert(
          DayOverridesCompanion.insert(
            mesocycleId: meso.id,
            weekIdx: week,
            dayIdx: day,
            exerciseIdsCsv: added,
          ),
        );
      }
      await _addReplacedTargets(meso.id, [
        for (var day = 0; day < 7; day++)
          ...await _schedule(meso.id, week, day) ??
              await _schedule(meso.id, -1, day) ??
              const <String>[],
      ], targets);
      final existing = await getWeekTargets(meso.id, week);
      for (final MapEntry(key: slotId, value: target) in targets.entries) {
        if (existing.containsKey(slotId)) continue;
        await into(weekTargets).insert(target.copyWith(weekIdx: week));
      }
    }
  }
}
