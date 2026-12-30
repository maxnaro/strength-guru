import 'dart:convert';

import 'package:drift/drift.dart';

import '../db/database.dart';
import '../db/queries.dart';
import 'protocol.dart';

typedef DeloadChange = ({
  String slotId,
  List<int> expectedReps,
  List<int> expectedRir,
  List<int> reps,
  List<int> rir,
});

String deletedWeeksKey(String mesoId) => 'deleted_weeks:$mesoId';

String weekEffortKey(String mesoId, int week) => 'weekly-effort:$mesoId:$week';

String deloadRecordKey(String mesoId, int week) =>
    'deload-guidance:$mesoId:$week';

Map<String, dynamic> deloadPayload(
  String mesoId,
  int week,
  List<DeloadChange> changes,
) => {
  'mesoId': mesoId,
  'weekIdx': week,
  'changes': [
    for (final change in changes)
      {
        'slotId': change.slotId,
        'expectedReps': change.expectedReps,
        'expectedRir': change.expectedRir,
        'reps': change.reps,
        'rir': change.rir,
      },
  ],
};

List<DeloadChange> deloadChanges(List<dynamic> json) {
  List<int> ints(dynamic value) => (value as List).cast<int>();
  return [
    for (final change in json)
      (
        slotId: change['slotId'] as String,
        expectedReps: ints(change['expectedReps']),
        expectedRir: ints(change['expectedRir']),
        reps: ints(change['reps']),
        rir: ints(change['rir']),
      ),
  ];
}

Set<String> _weeks(String csv) =>
    csv.split(',').where((week) => week.isNotEmpty).toSet();

bool _same(List<int> a, List<int> b) => a.join(',') == b.join(',');

Future<Mesocycle?> _meso(AppDatabase db, String id) => (db.select(
  db.mesocycles,
)..where((table) => table.id.equals(id))).getSingleOrNull();

Future<List<String>> _schedule(AppDatabase db, String mesoId, int week) async {
  return [
    for (var day = 0; day < 7; day++)
      (await db.getDayOverride(mesoId, week, day) ??
                  await db.getDayOverride(mesoId, -1, day))
              ?.exerciseIdsCsv ??
          '',
  ];
}

Future<bool> _started(AppDatabase db, String mesoId, int week) async {
  final rows =
      await (db.select(db.setEntries).join([
            innerJoin(
              db.sessionLogs,
              db.sessionLogs.id.equalsExp(db.setEntries.sessionId),
            ),
          ])..where(
            db.sessionLogs.mesocycleId.equals(mesoId) &
                db.sessionLogs.weekIdx.equals(week) &
                db.setEntries.done.equals(true),
          ))
          .get();
  return rows.isNotEmpty;
}

Future<void> _write(
  AppDatabase db,
  String mesoId,
  int week,
  String slotId,
  List<int> reps,
  List<int> rir,
) => db.upsertWeekTarget(
  mesoId: mesoId,
  weekIdx: week,
  slotId: slotId,
  reps: reps,
  rir: rir,
);

Future<void> acceptDeload(AppDatabase db, Map<String, dynamic> payload) =>
    db.transaction(() async {
      final mesoId = payload['mesoId'] as String;
      final week = (payload['weekIdx'] as num).toInt();
      final changes = deloadChanges(payload['changes'] as List);
      final stale = ProtocolException(
        'stale_review',
        'Week ${week + 1} has changed. Reopen the review.',
        409,
      );
      final meso = await _meso(db, mesoId);
      if (meso == null ||
          week < 0 ||
          week >= meso.numWeeks ||
          _weeks(meso.deloadWeeks).contains('$week') ||
          await _started(db, mesoId, week)) {
        throw stale;
      }
      final schedule = await _schedule(db, mesoId, week);
      final targets = await db.getWeekTargets(mesoId, week);
      final scheduled = {
        for (final day in schedule)
          for (final slotId in day.split(','))
            if (targets[slotId]?.reps.isNotEmpty ?? false) slotId,
      };
      if (changes.isEmpty ||
          changes.length != scheduled.length ||
          changes.any(
            (change) =>
                !scheduled.remove(change.slotId) ||
                !_same(targets[change.slotId]!.reps, change.expectedReps) ||
                !_same(targets[change.slotId]!.rir, change.expectedRir),
          )) {
        throw stale;
      }
      if (changes.any(
        (change) =>
            change.reps.isEmpty ||
            change.reps.length > change.expectedReps.length ||
            change.reps.any((value) => value < 1) ||
            change.rir.any((value) => value < 0),
      )) {
        throw const ProtocolException(
          'invalid_review',
          'Enter positive reps and nonnegative RIR.',
        );
      }
      for (final change in changes) {
        await _write(db, mesoId, week, change.slotId, change.reps, change.rir);
      }
      await db.toggleDeloadWeek(mesoId, week);
      await db.setSetting(
        deloadRecordKey(mesoId, week),
        jsonEncode({
          'deloadWeeks': meso.deloadWeeks,
          'schedule': schedule,
          'changes': deloadPayload(mesoId, week, changes)['changes'],
        }),
      );
    });

Future<void> undoDeload(AppDatabase db, Map<String, dynamic> payload) =>
    db.transaction(() async {
      final mesoId = payload['mesoId'] as String;
      final week = (payload['weekIdx'] as num).toInt();
      final key = deloadRecordKey(mesoId, week);
      final saved = await db.getSetting(key);
      final meso = await _meso(db, mesoId);
      if (meso == null || saved == null || saved.isEmpty) {
        throw const ProtocolException(
          'stale_deload',
          'There is no deload to undo.',
          409,
        );
      }
      if (await _started(db, mesoId, week)) {
        throw ProtocolException(
          'stale_deload',
          'Week ${week + 1} has already started, so the deload stays.',
          409,
        );
      }
      final record = jsonDecode(saved) as Map<String, dynamic>;
      final changes = deloadChanges(record['changes'] as List);
      final before = record['deloadWeeks'] as String;
      final expected = {..._weeks(before), '$week'};
      final current = _weeks(meso.deloadWeeks);
      final targets = await db.getWeekTargets(mesoId, week);
      if (week >= meso.numWeeks ||
          current.length != expected.length ||
          !current.containsAll(expected) ||
          (await _schedule(db, mesoId, week)).join(';') !=
              (record['schedule'] as List).join(';') ||
          changes.any((change) {
            final target = targets[change.slotId];
            return target == null ||
                !_same(target.reps, change.reps) ||
                !_same(target.rir, change.rir);
          })) {
        throw ProtocolException(
          'stale_deload',
          'Week ${week + 1} has changed since you accepted. '
              'Edit it in the plan instead.',
          409,
        );
      }
      for (final change in changes) {
        await _write(
          db,
          mesoId,
          week,
          change.slotId,
          change.expectedReps,
          change.expectedRir,
        );
      }
      await (db.update(db.mesocycles)..where((t) => t.id.equals(mesoId))).write(
        MesocyclesCompanion(deloadWeeks: Value(before)),
      );
      await db.setSetting(key, '');
    });
