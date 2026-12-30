import 'package:drift/drift.dart';

import '../db/database.dart';
import '../db/queries.dart';
import '../models/history_import_data.dart';
import '../models/meso_import_data.dart';
import '../seed/seeder.dart';
import '../services/supersets.dart';
import 'deload.dart';

const loggingCommands = {
  'getOrCreateSessionLog',
  'upsertSetEntry',
  'deleteSetEntry',
  'setWorkoutSupersets',
};

const refusableCommands = {
  'acceptDeload',
  'undoDeload',
  'deleteWeek',
  'rateWeek',
  'saveWeeklyReview',
};

class ProtocolException implements Exception {
  final String code;
  final String message;
  final int status;
  const ProtocolException(this.code, this.message, [this.status = 400]);
  @override
  String toString() => message;
}

const weekChanged = ProtocolException(
  'plan_changed',
  'This week has changed. Check it and try again.',
  409,
);

const weekNeedsUpdate = ProtocolException(
  'upgrade_required',
  'Update your app to rate or delete weeks. '
      'Choose "Use server version" to remove this change.',
);

bool isPlanIndependentSetting(String key) =>
    key.startsWith('rest_') ||
    key == 'target_guidance' ||
    key.startsWith('exercise_kind:') ||
    isExerciseNoteKey(key);

Future<String> commandResource(
  AppDatabase db,
  String type,
  Map<String, dynamic> p,
) async {
  if (type == 'getOrCreateSessionLog')
    return 'session:${p['mesoId']}:${p['weekIdx']}:${p['dayIdx']}';
  if (type == 'upsertSetEntry')
    return 'set:${p['sessionId']}:${p['slotId']}:${p['setIndex']}';
  if (type == 'deleteSetEntry') {
    final row = await (db.select(
      db.setEntries,
    )..where((t) => t.id.equals(p['id'] as String))).getSingleOrNull();
    if (row == null) return p['resource'] as String? ?? 'deleted:${p['id']}';
    return 'set:${row.sessionId}:${row.slotId}:${row.setIndex}';
  }
  if (type == 'setWorkoutSupersets')
    return workoutSupersetsKey(
      p['mesoId'] as String,
      p['weekIdx'] as int,
      p['dayIdx'] as int,
    );
  if (type == 'rateWeek')
    return 'setting:${weekEffortKey(p['mesoId'] as String, p['weekIdx'] as int)}';
  if (type == 'setSetting' && isPlanIndependentSetting(p['key'] as String))
    return 'setting:${p['key']}';
  return 'program';
}

const _reviewCommands = {'saveWeeklyReview', 'acceptDeload', 'undoDeload'};

/// Refuses a review decision made before a week was deleted, as another week
/// may have taken the place of the one shown. Older apps do not say what they
/// showed.
Future<void> _requireSameWeeks(AppDatabase db, Map<String, dynamic> p) async {
  final shown = p['deletedWeeks'];
  final key = deletedWeeksKey(p['mesoId'] as String);
  final deleted = await db.getSetting(key) ?? '0';
  if (deleted == (shown ?? '0')) return;
  if (shown != null) throw weekChanged;
  throw const ProtocolException(
    'upgrade_required',
    'Update your app to review this block. '
        'Choose "Use server version" to remove this change.',
  );
}

Future<dynamic> executeCommand(
  AppDatabase db,
  String type,
  Map<String, dynamic> p,
) => db.local(() async {
  if (_reviewCommands.contains(type)) await _requireSameWeeks(db, p);
  String s(String k) => p[k] as String;
  int n(String k) => (p[k] as num).toInt();
  List<int> ints(String k) =>
      (p[k] as List).map((v) => (v as num).toInt()).toList();
  List<String> strings(String k) => (p[k] as List).cast<String>();
  Supersets groups() {
    try {
      return readSupersets(p['groups']);
    } on FormatException catch (error) {
      throw ProtocolException('invalid_supersets', error.message);
    }
  }

  switch (type) {
    case 'findOrCreateExerciseByName':
      return (await db.findOrCreateExerciseByName(
        s('name'),
        s('group'),
      )).toJson();
    case 'findOrCreateExerciseSlot':
      return (await db.findOrCreateExerciseSlot(
        s('mesoId'),
        s('exerciseId'),
      )).toJson();
    case 'createExerciseSlot':
      return (await db.createExerciseSlot(
        s('mesoId'),
        s('exerciseId'),
      )).toJson();
    case 'activateMeso':
      await db.activateMeso(s('id'));
    case 'createMeso':
      return (await db.createMeso(s('name'))).toJson();
    case 'deleteMeso':
      await db.deleteMeso(s('id'));
    case 'renameMeso':
      await db.renameMeso(s('id'), s('name'));
    case 'duplicateMeso':
      await db.duplicateMeso(s('id'), s('newName'));
    case 'setMesoCurrentWeek':
      final sent = p['startDate'] as String?;
      final startDate = DateTime.tryParse(sent ?? '');
      if (startDate?.toIso8601String() != sent) {
        throw const ProtocolException('invalid_value', 'Invalid startDate.');
      }
      await db.setMesoCurrentWeek(
        s('id'),
        n('targetWeekIdx'),
        startDate: startDate,
      );
    case 'setMesoNumWeeks':
      await db.setMesoNumWeeks(s('id'), n('numWeeks'));
    case 'saveWeeklyReview':
      await db.transaction(() async {
        final mesoId = s('mesoId');
        final week = n('weekIdx');
        final slotId = s('slotId');
        final decision = s('decision');
        final meso = await (db.select(
          db.mesocycles,
        )..where((table) => table.id.equals(mesoId))).getSingleOrNull();
        final slots = await db.getSlotsByIds([slotId]);
        if (meso == null ||
            week < 0 ||
            week >= meso.numWeeks ||
            (slots.isEmpty || slots.single.mesocycleId != mesoId) ||
            !['Accepted', 'Edited', 'Dismissed'].contains(decision)) {
          throw const ProtocolException(
            'invalid_review',
            'This review is no longer available.',
          );
        }
        final key = 'weekly-review:$mesoId:$week:$slotId';
        if (await db.getSetting(key) != null) return;
        if (decision != 'Dismissed') {
          final target = await db.getWeekTarget(mesoId, week + 1, slotId);
          final reps = ints('reps');
          final rir = ints('rir');
          final sessions = db.select(db.sessionLogs)
            ..where(
              (table) =>
                  table.mesocycleId.equals(mesoId) &
                  table.weekIdx.equals(week + 1),
            );
          var scheduled = false;
          for (var day = 0; day < 7; day++) {
            final plan =
                await db.getDayOverride(mesoId, week + 1, day) ??
                await db.getDayOverride(mesoId, -1, day);
            scheduled =
                scheduled ||
                (plan?.exerciseIdsCsv.split(',').contains(slotId) ?? false);
          }
          var started = false;
          for (final session in await sessions.get()) {
            final sets =
                await (db.select(db.setEntries)..where(
                      (table) =>
                          table.sessionId.equals(session.id) &
                          table.done.equals(true) &
                          (table.slotId.equals(slotId) |
                              (table.slotId.isNull() &
                                  table.exerciseId.equals(
                                    slots.single.exerciseId,
                                  ))),
                    ))
                    .get();
            started = started || sets.isNotEmpty;
          }
          if (target == null ||
              week + 1 >= meso.numWeeks ||
              started ||
              !scheduled ||
              meso.deloadWeeks.split(',').contains('${week + 1}') ||
              target.reps.join(',') != s('expectedReps') ||
              target.rir.join(',') != s('expectedRir')) {
            throw const ProtocolException(
              'stale_review',
              'Next week has changed. Reopen the review.',
              409,
            );
          }
          if (reps.length != target.reps.length ||
              rir.length != target.rir.length ||
              reps.isEmpty ||
              rir.isEmpty ||
              reps.any((value) => value < 1) ||
              rir.any((value) => value < 0)) {
            throw const ProtocolException(
              'invalid_review',
              'Enter positive reps and nonnegative RIR.',
            );
          }
          await db.upsertWeekTarget(
            mesoId: mesoId,
            weekIdx: week + 1,
            slotId: slotId,
            reps: reps,
            rir: rir,
          );
        }
        await db.setSetting(key, decision);
      });
    case 'rateWeek':
      await db.rateWeek(
        s('mesoId'),
        n('weekIdx'),
        s('effort'),
        expectedState: s('expectedState'),
      );
    case 'acceptDeload':
      await acceptDeload(db, p);
    case 'undoDeload':
      await undoDeload(db, p);
    case 'upsertWeekTarget':
      await db.upsertWeekTarget(
        mesoId: s('mesoId'),
        weekIdx: n('weekIdx'),
        slotId: s('slotId'),
        reps: ints('reps'),
        rir: ints('rir'),
      );
    case 'applyWeekTargetForward':
      await db.applyWeekTargetForward(
        mesoId: s('mesoId'),
        fromWeekIdx: n('fromWeekIdx'),
        numWeeks: n('numWeeks'),
        slotId: s('slotId'),
        reps: ints('reps'),
        rir: ints('rir'),
      );
    case 'applyExerciseProgression':
      await db.applyExerciseProgression(
        mesoId: s('mesoId'),
        numWeeks: n('numWeeks'),
        slotId: s('slotId'),
        sets: (p['sets'] as List)
            .map(
              (v) => (
                startReps: v['startReps'] as int,
                endReps: v['endReps'] as int,
                startRir: v['startRir'] as int,
                endRir: v['endRir'] as int,
              ),
            )
            .toList(),
        deloadWeeks: ints('deloadWeeks').toSet(),
      );
    case 'setDayOverride':
      await db.setDayOverride(
        s('mesoId'),
        n('weekIdx'),
        n('dayIdx'),
        strings('slotIds'),
        swappedOut: p['swappedOut'] as String?,
        swappedIn: p['swappedIn'] as String?,
      );
    case 'setWeekForwardOverride':
      await db.setWeekForwardOverride(
        s('mesoId'),
        n('fromWeek'),
        n('numWeeks'),
        n('dayIdx'),
        strings('slotIds'),
      );
    case 'replaceSlotForward':
      await db.replaceSlotForward(
        mesoId: s('mesoId'),
        fromWeekIdx: n('fromWeekIdx'),
        numWeeks: n('numWeeks'),
        dayIdx: n('dayIdx'),
        oldSlotId: s('oldSlotId'),
        newSlotId: s('newSlotId'),
        promoteSwap: p['promoteSwap'] as bool? ?? true,
      );
    case 'clearProgramDay':
      await db.clearProgramDay(s('mesoId'), n('dayIdx'));
    case 'getOrCreateSessionLog':
      return (await db.getOrCreateSessionLog(
        s('mesoId'),
        n('weekIdx'),
        n('dayIdx'),
        startedAt: p['startedAt'] == null
            ? null
            : DateTime.parse(s('startedAt')),
      )).toJson();
    case 'upsertSetEntry':
      await db.upsertSetEntry(
        sessionId: s('sessionId'),
        exerciseId: s('exerciseId'),
        slotId: s('slotId'),
        setIndex: n('setIndex'),
        weight: (p['weight'] as num?)?.toDouble(),
        reps: p['reps'] as int?,
        rir: p['rir'] as int?,
        done: p['done'] as bool,
        loggedAt: p['loggedAt'] == null ? null : DateTime.parse(s('loggedAt')),
      );
    case 'deleteSetEntry':
      await db.deleteSetEntry(s('id'));
    case 'setSupersets':
      await db.setSupersets(
        s('mesoId'),
        n('dayIdx'),
        groups(),
        newSchedule: p['newSchedule'] == null ? null : strings('newSchedule'),
      );
    case 'swapInSupersets':
      await db.swapInSupersets(
        s('mesoId'),
        n('dayIdx'),
        s('oldSlotId'),
        s('newSlotId'),
      );
    case 'setWorkoutSupersets':
      await db.setWorkoutSupersets(
        s('mesoId'),
        n('weekIdx'),
        n('dayIdx'),
        p['groups'] == null ? null : groups(),
      );
    case 'upsertProgramDay':
      await db.upsertProgramDay(
        s('mesoId'),
        n('dayIdx'),
        p['label'] as String?,
      );
    case 'toggleDeloadWeek':
      await db.toggleDeloadWeek(s('mesoId'), n('weekIdx'));
    case 'deleteWeek':
      if (p['expectedState'] == null) throw weekNeedsUpdate;
      await db.deleteWeek(
        s('mesoId'),
        n('weekIdx'),
        expectedState: s('expectedState'),
      );
    case 'importMesoFromPlan':
      return (await db.importMesoFromPlan(
        MesoImportData.fromJson(Map<String, dynamic>.from(p['data'] as Map)),
      )).toJson();
    case 'importHistory':
      try {
        return (await db.importHistory(
          HistoryImportData.fromJson(
            Map<String, dynamic>.from(p['data'] as Map),
          ),
        )).toJson();
      } on FormatException catch (error) {
        throw ProtocolException('invalid_history', error.message);
      }
    case 'wipeAllData':
      await db.wipeAllData();
    case 'forceReseed':
      await Seeder.forceReseed(db);
    case 'setSetting':
      if (s('key').startsWith('llm_')) return null;
      if (s('key').startsWith('weekly-effort:')) throw weekNeedsUpdate;
      await db.setSetting(s('key'), s('value'));
    case 'clearDay':
      await db.clearDay(s('mesoId'), n('dayIdx'));
    case 'duplicateDay':
      await db.duplicateDay(s('mesoId'), n('fromIdx'), n('toIdx'));
    case 'swapDays':
      await db.swapDays(s('mesoId'), n('dayA'), n('dayB'));
    default:
      throw const ProtocolException(
        'unknown_command',
        'Unknown training command.',
      );
  }
  return null;
});
