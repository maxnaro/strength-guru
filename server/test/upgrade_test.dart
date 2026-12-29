import 'dart:convert';
import 'dart:io';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:strength_guru_core/data/starter_plans.dart';
import 'package:strength_guru_core/db/database.dart';
import 'package:strength_guru_core/db/queries.dart';
import 'package:strength_guru_core/models/history_import_data.dart';
import 'package:strength_guru_core/services/supersets.dart';
import 'package:strength_guru_core/sync/deload.dart';
import 'package:strength_guru_core/sync/storage.dart';
import 'package:strength_guru_server/backups.dart';
import 'package:strength_guru_server/store.dart';
import 'package:test/test.dart';

const _fixture = 'test/fixtures/server_55c6d00.sqlite.gz';
const _serverTables = [
  'sg_meta',
  'sg_revisions',
  'sg_changes',
  'sg_operations',
  'sg_jobs',
];

Map<String, List<String>> _rows(String path, Iterable<String> tables) {
  final database = sqlite3.open(path, mode: OpenMode.readOnly);
  try {
    expect(database.select('PRAGMA user_version').single.values.single, 8);
    return {
      for (final table in tables)
        table: [
          for (final row in database.select('SELECT * FROM "$table"'))
            jsonEncode(row),
        ]..sort(),
    };
  } finally {
    database.close();
  }
}

void main() {
  late Directory directory;
  late String path;
  final opened = <AppDatabase>[];

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    directory = await Directory.systemTemp.createTemp('sg-upgrade-test-');
    path = '${directory.path}/strength_guru.sqlite';
    await File(
      path,
    ).writeAsBytes(gzip.decode(await File(_fixture).readAsBytes()));
  });
  tearDown(() async {
    for (final database in opened) {
      await database.close();
    }
    opened.clear();
    await directory.delete(recursive: true);
  });

  Future<Store> open(String file) async {
    final database = AppDatabase(NativeDatabase(File(file)));
    opened.add(database);
    final store = Store(database);
    await store.initialize();
    return store;
  }

  Future<Store> restoreIntoNewServer(List<int> backup) async {
    final store = await open('${directory.path}/restored.sqlite');
    final backups = Backups(store, Directory('${directory.path}/staged'));
    final preview = await backups.inspect(backup);
    await backups.restore(preview['token'] as String);
    return store;
  }

  Future<void> send(Store store, String type, Map<String, dynamic> payload) =>
      store.db.transaction(() async {
        await store.command({
          'operationId': '$type-${await store.cursor}',
          'epoch': await readMeta(store.db, 'epoch'),
          'type': type,
          'payload': payload,
          'expectedRevision': await revisionFor(store.db, 'program'),
        });
      });

  Future<Map<String, dynamic>> deloadOfWeek(Store store, int week) async {
    final meso = (await store.db.getActiveMesocycle())!;
    final targets = await store.db.getWeekTargets(meso.id, week);
    final scheduled = {
      for (var day = 0; day < 7; day++)
        ...?(await store.db.getDayOverride(meso.id, week, day) ??
                await store.db.getDayOverride(meso.id, -1, day))
            ?.exerciseIdsCsv
            .split(','),
    };
    return deloadPayload(meso.id, week, [
      for (final slot in scheduled)
        (
          slotId: slot,
          expectedReps: targets[slot]!.reps,
          expectedRir: targets[slot]!.rir,
          reps: targets[slot]!.reps.take(2).toList(),
          rir: [4, 4],
        ),
    ]);
  }

  test('upgrading in place keeps every table and the schema version', () async {
    final tables = [...trainingKeys.keys, ..._serverTables];
    final before = _rows(path, tables);
    expect(before['set_entries'], hasLength(34));
    expect(before['day_overrides'], hasLength(10));
    expect(before['settings'], hasLength(3));

    await open(path);

    expect(_rows(path, tables), before);
  });

  test('a command resent after the upgrade is not applied twice', () async {
    final store = await open(path);
    final sent = await store.db
        .customSelect(
          'SELECT body, result FROM sg_operations '
          "WHERE body LIKE '%upsertSetEntry%' ORDER BY rowid DESC LIMIT 1",
        )
        .getSingle();
    final before = await trainingSnapshot(store.db);

    final result = await store.command(
      jsonDecode(sent.read<String>('body')) as Map<String, dynamic>,
    );

    expect(result, jsonDecode(sent.read<String>('result')));
    expect(await trainingSnapshot(store.db), before);
  });

  test('a backup from the old server restores on the new server', () async {
    final expected = _rows(path, trainingKeys.keys);

    await restoreIntoNewServer(await File(path).readAsBytes());

    expect(
      _rows('${directory.path}/restored.sqlite', trainingKeys.keys),
      expected,
    );
  });

  test(
    'new features on an upgraded account survive backup and restore',
    () async {
      final store = await open(path);
      final original = _rows(path, [
        'exercise_slots',
        'session_logs',
        'set_entries',
      ]);
      final active = (await store.db.getActiveMesocycle())!;

      await send(store, 'importHistory', {
        'data': HistoryImportData(
          source: HistorySource.hevy,
          year: 2025,
          startDate: DateTime.utc(2024, 12, 30, 12),
          exercises: const [HistoryExercise(title: 'Zercher', name: 'Zercher')],
          workouts: [
            HistoryWorkout(
              start: '2025-03-28T17:29:00',
              at: DateTime.utc(2025, 3, 28, 17, 29),
              sets: const [
                HistorySet(
                  exercise: 0,
                  ordinal: 0,
                  weight: 60,
                  reps: 5,
                  sourceWeight: 60,
                ),
              ],
            ),
          ],
        ).toJson(),
      });
      final planned = _rows(path, ['week_targets']);
      await send(store, 'acceptDeload', await deloadOfWeek(store, 4));
      await send(store, 'undoDeload', {'mesoId': active.id, 'weekIdx': 4});
      expect(_rows(path, ['week_targets']), planned);
      await send(store, 'acceptDeload', await deloadOfWeek(store, 4));
      await send(store, 'importMesoFromPlan', {
        'data': starterPlans.first.build().toJson(),
      });
      final monday =
          await store.db.getDayOverride(active.id, 0, 0) ??
          await store.db.getDayOverride(active.id, -1, 0);
      final slots = monday!.exerciseIdsCsv.split(',');
      final groups = [slots.take(2).toList()];
      await send(store, 'setSupersets', {
        'mesoId': active.id,
        'dayIdx': 0,
        'groups': groups,
      });
      await store.db.setWorkoutSupersets(active.id, 1, 0, const []);
      await store.db.setSetting(exerciseNoteKey('dips'), 'Seat 4');

      for (final MapEntry(key: table, value: rows) in original.entries) {
        expect(_rows(path, [table])[table], containsAll(rows), reason: table);
      }
      final upgraded = await trainingSnapshot(store.db);
      final backup = await Backups(
        store,
        Directory('${directory.path}/backups'),
      ).snapshot();
      final restored = await restoreIntoNewServer(await backup.readAsBytes());
      expect(await trainingSnapshot(restored.db), upgraded);
      expect(
        decodeSupersets(
          await restored.db.getSetting(supersetsKey(active.id, 0)),
        ),
        groups,
      );
      expect(
        await restored.db.getSetting(workoutSupersetsKey(active.id, 1, 0)),
        '[]',
      );
      expect(await restored.db.getSetting(exerciseNoteKey('dips')), 'Seat 4');
    },
  );
}
