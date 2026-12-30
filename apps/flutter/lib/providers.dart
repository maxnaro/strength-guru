import 'package:flutter/material.dart';
import 'package:drift/drift.dart' show BooleanExpressionOperators, innerJoin;
import 'package:flutter/foundation.dart';

import 'db/browser_projection_native.dart'
    if (dart.library.js_interop) 'db/browser_projection.dart';
import 'db/open.dart';
import 'services/api.dart';
import 'services/weekly_review.dart';
import 'services/browser_sync.dart';
import 'services/llm_service.dart';
import 'platform/lifecycle.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:strength_guru_core/sync/deload.dart'
    show deletedWeeksKey, weekEffortKey;

import 'db/database.dart';
import 'db/queries.dart';
import 'theme/groups.dart';

// ── Models ────────────────────────────────────────────────────────────────────

class ExerciseSlotWithExercise {
  final ExerciseSlot slot;
  final Exercise exercise;
  ExerciseSlotWithExercise(this.slot, this.exercise);

  String get id => slot.id;
  String get exerciseId => exercise.id;
  String get name => exercise.name;
  String get group => exercise.group;
}

// ── Provider keys ─────────────────────────────────────────────────────────────

@immutable
class DayKey {
  final String mesoId;
  final int weekIdx;
  final int dayIdx;
  const DayKey(this.mesoId, this.weekIdx, this.dayIdx);

  @override
  bool operator ==(Object other) =>
      other is DayKey &&
      mesoId == other.mesoId &&
      weekIdx == other.weekIdx &&
      dayIdx == other.dayIdx;

  @override
  int get hashCode => Object.hash(mesoId, weekIdx, dayIdx);
}

@immutable
class WeekKey {
  final String mesoId;
  final int weekIdx;
  const WeekKey(this.mesoId, this.weekIdx);

  @override
  bool operator ==(Object other) =>
      other is WeekKey && mesoId == other.mesoId && weekIdx == other.weekIdx;

  @override
  int get hashCode => Object.hash(mesoId, weekIdx);
}

@immutable
class PrevSetKey {
  final String exerciseId;
  final int setIndex;
  final String? excludingSessionId;
  const PrevSetKey(this.exerciseId, this.setIndex, [this.excludingSessionId]);

  @override
  bool operator ==(Object other) =>
      other is PrevSetKey &&
      exerciseId == other.exerciseId &&
      setIndex == other.setIndex &&
      excludingSessionId == other.excludingSessionId;

  @override
  int get hashCode => Object.hash(exerciseId, setIndex, excludingSessionId);
}

@immutable
class ProgramDayKey {
  final String mesoId;
  final int dayIdx;
  const ProgramDayKey(this.mesoId, this.dayIdx);

  @override
  bool operator ==(Object other) =>
      other is ProgramDayKey &&
      mesoId == other.mesoId &&
      dayIdx == other.dayIdx;

  @override
  int get hashCode => Object.hash(mesoId, dayIdx);
}

// ── Core providers ────────────────────────────────────────────────────────────

final dbProvider = Provider<AppDatabase>((ref) {
  final accountId = ref.watch(accountIdProvider);
  if (kIsWeb && accountId == null) {
    throw StateError('Sign in before opening training data.');
  }
  final db = kIsWeb
      ? openBrowserProjection()
      : openDatabase(accountId: accountId);
  ref.onDispose(db.close);
  return db;
});

final llmServiceProvider = Provider<LlmService>((ref) {
  return LlmService(ref.watch(apiProvider), ref.watch(syncClientProvider));
});

final tabIndexProvider = StateProvider<int>((ref) => 0);

final workoutRequestProvider = StateProvider<Uri?>((ref) => null);

// ── Meso providers ────────────────────────────────────────────────────────────

final activeMesoProvider = StreamProvider<Mesocycle?>((ref) {
  return ref.watch(dbProvider).watchActiveMesocycle();
});

final allMesosProvider = StreamProvider<List<Mesocycle>>((ref) {
  return ref.watch(dbProvider).watchAllMesocycles();
});

final allExercisesProvider = FutureProvider<List<Exercise>>((ref) {
  return ref.watch(dbProvider).allExercises();
});

void refreshSchedule(ProviderContainer container) => container
  ..invalidate(dayPlanProvider)
  ..invalidate(programDayExercisesProvider)
  ..invalidate(dayGroupProvider)
  ..invalidate(programDayProvider)
  ..invalidate(weekTargetsProvider)
  ..invalidate(sessionLogProvider)
  ..invalidate(mesoSessionLogsProvider);

final programDayProvider = StreamProvider.family<ProgramDay?, ProgramDayKey>((
  ref,
  k,
) {
  return ref.watch(dbProvider).watchProgramDay(k.mesoId, k.dayIdx);
});

final isDeloadWeekProvider = Provider.family<bool, WeekKey>((ref, k) {
  final mesoAsync = ref.watch(activeMesoProvider);
  final meso = mesoAsync.value;
  if (meso == null) return false;
  final deloads = meso.deloadWeeks
      .split(',')
      .where((s) => s.isNotEmpty)
      .toSet();
  return deloads.contains(k.weekIdx.toString());
});

// ── Today key (derived from active meso + DateTime.now) ───────────────────────

final todayKeyProvider = Provider<DayKey?>((ref) {
  final mesoAsync = ref.watch(activeMesoProvider);
  return mesoAsync.whenOrNull(
    data: (meso) => meso == null ? null : todayKeyFor(meso),
  );
});

final clockProvider = Provider<DateTime Function()>((_) => DateTime.now);

DayKey? todayKeyFor(Mesocycle meso, {DateTime? at}) {
  final now = at ?? DateTime.now();
  final start = meso.startDate;
  // Normalize to date-only (no time component) for day difference calc.
  final startDay = DateTime.utc(start.year, start.month, start.day);
  final today = DateTime.utc(now.year, now.month, now.day);
  final daysSince = today.difference(startDay).inDays;
  if (daysSince < 0) return null; // meso hasn't started yet
  final weekIdx = daysSince ~/ 7;
  if (weekIdx >= meso.numWeeks) return null; // meso finished
  final dayIdx = (now.weekday - 1) % 7; // 0=Mon, 6=Sun
  return DayKey(meso.id, weekIdx, dayIdx);
}

int daysIntoBlock(Mesocycle meso, DayKey day) =>
    day.weekIdx * 7 + (day.dayIdx - (meso.startDate.weekday - 1)) % 7;

DayKey dayAt(Mesocycle meso, int elapsed) =>
    DayKey(meso.id, elapsed ~/ 7, (meso.startDate.weekday - 1 + elapsed) % 7);

// ── Day plan provider ─────────────────────────────────────────────────────────

final dayPlanProvider =
    FutureProvider.family<List<ExerciseSlotWithExercise>, DayKey>((
      ref,
      key,
    ) async {
      final db = ref.watch(dbProvider);
      var override = await db.getDayOverride(
        key.mesoId,
        key.weekIdx,
        key.dayIdx,
      );
      override ??= await db.getDayOverride(key.mesoId, -1, key.dayIdx);
      if (override != null) {
        final slotIds = override.exerciseIdsCsv
            .split(',')
            .where((s) => s.isNotEmpty)
            .toList();
        final slots = await db.getSlotsByIds(slotIds);
        final exIds = slots.map((s) => s.exerciseId).toList();
        final exs = await db.exercisesByIds(exIds);

        final slotMap = {for (final s in slots) s.id: s};
        final exMap = {for (final e in exs) e.id: e};

        return [
          for (final sId in slotIds)
            if (slotMap[sId] != null && exMap[slotMap[sId]!.exerciseId] != null)
              ExerciseSlotWithExercise(
                slotMap[sId]!,
                exMap[slotMap[sId]!.exerciseId]!,
              ),
        ];
      }
      return [];
    });

typedef TimelineExercise = ({ExerciseSlotWithExercise item, Set<int> weeks});

/// Every exercise that a day of the active block has in any week, with the weeks that schedule it.
final timelineDayProvider =
    FutureProvider.family<List<TimelineExercise>, ProgramDayKey>((
      ref,
      day,
    ) async {
      final numWeeks = await ref.watch(
        activeMesoProvider.selectAsync((meso) => meso?.numWeeks ?? 0),
      );
      final weeks = await Future.wait([
        for (var week = 0; week < numWeeks; week++)
          ref.watch(
            dayPlanProvider(DayKey(day.mesoId, week, day.dayIdx)).future,
          ),
      ]);
      final rows = <TimelineExercise>[];
      for (final (week, items) in weeks.indexed) {
        var next = 0;
        for (final item in items) {
          var index = rows.indexWhere(
            (row) => row.item.slot.id == item.slot.id,
          );
          if (index < 0) {
            index = next;
            rows.insert(index, (item: item, weeks: {}));
          }
          rows[index].weeks.add(week);
          next = index + 1;
        }
      }
      return rows;
    });

final dayGroupProvider = FutureProvider.family<MuscleGroup, DayKey>((
  ref,
  key,
) async {
  final items = await ref.watch(dayPlanProvider(key).future);
  return MuscleGroupX.primaryFromGroups(items.map((e) => e.group).toList());
});

final calendarDayGroupsProvider = StreamProvider.autoDispose
    .family<Map<(int, int), MuscleGroup>, (String, int)>((ref, key) {
      final (mesoId, numWeeks) = key;
      return ref
          .watch(dbProvider)
          .watchCalendarDayGroups(mesoId, numWeeks)
          .map(
            (groups) => {
              for (final entry in groups.entries)
                entry.key: MuscleGroupX.primaryFromGroups(entry.value),
            },
          );
    });

final programDayExercisesProvider =
    FutureProvider.family<List<ExerciseSlotWithExercise>, ProgramDayKey>((
      ref,
      k,
    ) async {
      final db = ref.watch(dbProvider);
      var ov = await db.getDayOverride(k.mesoId, -1, k.dayIdx);
      if (ov == null) {
        final allOvs = await db.getOverridesForDay(k.mesoId, k.dayIdx);
        if (allOvs.isEmpty) return [];
        final counts = <String, int>{};
        for (final o in allOvs) {
          if (o.weekIdx >= 0) {
            counts[o.exerciseIdsCsv] = (counts[o.exerciseIdsCsv] ?? 0) + 1;
          }
        }
        if (counts.isNotEmpty) {
          final bestCsv = counts.entries
              .reduce((a, b) => a.value >= b.value ? a : b)
              .key;
          ov = allOvs.firstWhere((o) => o.exerciseIdsCsv == bestCsv);
        }
      }
      if (ov != null) {
        final slotIds = ov.exerciseIdsCsv
            .split(',')
            .where((s) => s.isNotEmpty)
            .toList();
        final slots = await db.getSlotsByIds(slotIds);
        final exIds = slots.map((s) => s.exerciseId).toList();
        final exs = await db.exercisesByIds(exIds);

        final slotMap = {for (final s in slots) s.id: s};
        final exMap = {for (final e in exs) e.id: e};

        return [
          for (final sId in slotIds)
            if (slotMap[sId] != null && exMap[slotMap[sId]!.exerciseId] != null)
              ExerciseSlotWithExercise(
                slotMap[sId]!,
                exMap[slotMap[sId]!.exerciseId]!,
              ),
        ];
      }
      return [];
    });

// ── Session log provider ──────────────────────────────────────────────────────

final sessionLogProvider = FutureProvider.family<SessionLog?, DayKey>((
  ref,
  key,
) async {
  final db = ref.watch(dbProvider);
  return db.getSessionLog(key.mesoId, key.weekIdx, key.dayIdx);
});

// ── Set entries stream (keyed by session ID) ──────────────────────────────────

final setsForLogProvider = StreamProvider.family<List<SetEntry>, String>((
  ref,
  sessionId,
) {
  return ref.watch(dbProvider).watchSetsForSession(sessionId);
});

final setsForDayProvider = FutureProvider.family<List<SetEntry>, DayKey>((
  ref,
  key,
) async {
  final session = await ref.watch(sessionLogProvider(key).future);
  return session == null
      ? const []
      : ref.watch(setsForLogProvider(session.id).future);
});

// ── Week targets ──────────────────────────────────────────────────────────────

final weekTargetsProvider =
    FutureProvider.family<Map<String, WeekTarget>, WeekKey>((ref, key) async {
      final db = ref.watch(dbProvider);
      return db.getWeekTargets(key.mesoId, key.weekIdx);
    });

// ── Previous completion by exercise and set index ───────────────────────────

const targetGuidanceKey = 'target_guidance';

final targetGuidanceProvider = StreamProvider<bool>((ref) {
  final db = ref.watch(dbProvider);
  return (db.select(db.settings)
        ..where((row) => row.key.equals(targetGuidanceKey)))
      .watchSingleOrNull()
      .map((row) => row?.value != 'off');
});

final suggestedSetProvider = StreamProvider.family<SetEntry?, PrevSetKey>((
  ref,
  key,
) {
  final db = ref.watch(dbProvider);
  return db.watchPreviousSetEntry(
    exerciseId: key.exerciseId,
    setIndex: key.setIndex,
    excludingSessionId: key.excludingSessionId,
  );
});

final exerciseHistoryProvider =
    StreamProvider.family<List<LoggedSet>, PrevSetKey>((ref, key) {
      return ref
          .read(dbProvider)
          .watchExerciseHistory(
            key.exerciseId,
            excludingSessionId: key.excludingSessionId,
          );
    });

final suggestedWeightProvider = StreamProvider.family<double?, String>((
  ref,
  exerciseId,
) {
  return ref
      .watch(dbProvider)
      .watchPreviousSetEntry(exerciseId: exerciseId, setIndex: 0)
      .map((entry) => entry?.weight);
});

// ── All session logs for a meso (powers calendar done-indicators) ─────────────

final mesoSessionLogsProvider = FutureProvider.family<List<SessionLog>, String>(
  (ref, mesoId) async {
    final db = ref.watch(dbProvider);
    return (db.select(
      db.sessionLogs,
    )..where((t) => t.mesocycleId.equals(mesoId))).get();
  },
);

final completedExercisesProvider = StreamProvider.autoDispose
    .family<Map<(int, int), Set<String>>, String>((ref, mesoId) {
      final db = ref.watch(dbProvider);
      final query =
          db.select(db.setEntries).join([
            innerJoin(
              db.sessionLogs,
              db.sessionLogs.id.equalsExp(db.setEntries.sessionId),
            ),
          ])..where(
            db.sessionLogs.mesocycleId.equals(mesoId) &
                db.setEntries.done.equals(true),
          );
      return query.watch().map((rows) {
        final days = <(int, int), Set<String>>{};
        for (final row in rows) {
          final session = row.readTable(db.sessionLogs);
          final set = row.readTable(db.setEntries);
          (days[(session.weekIdx, session.dayIdx)] ??= {}).add(
            set.slotId ?? set.exerciseId,
          );
        }
        return days;
      });
    });

final invalidateBrowserAccountProvider = Provider<void Function()>(
  (ref) => () {},
);

final syncClientProvider = Provider<BrowserSync?>((ref) {
  if (!kIsWeb) return null;
  final sync = BrowserSync.open(
    ref.watch(dbProvider),
    ref.watch(apiProvider),
    ref.watch(invalidateBrowserAccountProvider),
  );
  ref.onDispose(sync.close);
  return sync;
});
final activateUpdateProvider = Provider<void Function()>(
  (ref) => activateUpdate,
);

final _weekEffortProvider = StreamProvider.autoDispose.family<String?, WeekKey>(
  (ref, key) {
    final db = ref.watch(dbProvider);
    final effortKey = weekEffortKey(key.mesoId, key.weekIdx);
    return (db.select(db.settings)..where((row) => row.key.equals(effortKey)))
        .watchSingleOrNull()
        .map((row) => row?.value);
  },
);

final weeklyReviewProvider = FutureProvider.autoDispose
    .family<WeeklyReview, (Mesocycle, int)>((ref, key) async {
      final (meso, weekIdx) = key;
      final db = ref.watch(dbProvider);
      final logs = ref.watch(mesoSessionLogsProvider(meso.id)).value ?? [];
      for (final log in logs.where((log) => log.weekIdx == weekIdx)) {
        ref.watch(setsForLogProvider(log.id));
      }
      ref.watch(calendarDayGroupsProvider((meso.id, meso.numWeeks)));
      ref.watch(weekTargetsProvider(WeekKey(meso.id, weekIdx)));
      ref.watch(_weekEffortProvider(WeekKey(meso.id, weekIdx)));
      final deletedWeeks = await db.getSetting(deletedWeeksKey(meso.id));
      return loadWeeklyReview(
        db,
        meso,
        weekIdx,
        weekState: await db.weekState(meso.id, weekIdx),
        deletedWeeks: deletedWeeks ?? '0',
      );
    });
