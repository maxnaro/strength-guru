import 'dart:io';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:strength_guru_core/db/database.dart';
import 'package:strength_guru_core/db/queries.dart';
import 'package:strength_guru_core/seed/seeder.dart';
import 'package:strength_guru_core/sync/protocol.dart';
import 'package:strength_guru_core/sync/storage.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;
import 'package:strength_guru_server/store.dart';
import 'package:strength_guru_server/backups.dart';
import 'package:test/test.dart';

Matcher refused(String code) =>
    throwsA(isA<ProtocolException>().having((e) => e.code, 'code', code));

class _BusyBackups extends Backups {
  _BusyBackups(super.store, super.directory, {super.now, super.onRestored});
  List<Future<void> Function()> beforeReplacing = [];

  @override
  Future<File> snapshot() async {
    final file = await super.snapshot();
    if (beforeReplacing.isNotEmpty) await beforeReplacing.removeAt(0)();
    return file;
  }
}

void main() {
  late Directory dir;
  late AppDatabase db;
  late Backups backups;
  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    dir = await Directory.systemTemp.createTemp('sg-backup-test-');
    db = AppDatabase(NativeDatabase(File('${dir.path}/live.sqlite')));
    final store = Store(db);
    await store.initialize();
    await Seeder.seedIfEmpty(db);
    backups = Backups(store, Directory('${dir.path}/backups'));
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  test('restore rejects a stale expected dataset epoch', () async {
    final before = await trainingSnapshot(db);
    final snapshot = await backups.snapshot();
    final preview = await backups.inspect(await snapshot.readAsBytes());
    await expectLater(
      backups.restore(preview['token'] as String, expectedEpoch: 'stale'),
      throwsA(isA<Exception>()),
    );
    expect(await trainingSnapshot(db), before);
  });

  test(
    'backup preview and restore preserve slots, arrays and logged history',
    () async {
      final meso = (await db.getActiveMesocycle())!;
      final slot = (await db.select(db.exerciseSlots).get()).first;
      final session = await db.getOrCreateSessionLog(meso.id, 0, 0);
      await db.upsertSetEntry(
        sessionId: session.id,
        exerciseId: slot.exerciseId,
        slotId: slot.id,
        setIndex: 0,
        weight: 87.5,
        reps: 7,
        rir: 1,
        done: true,
      );
      final before = await trainingSnapshot(db);
      final epoch = await readMeta(db, 'epoch');
      final snapshot = await backups.snapshot();
      final preview = await backups.inspect(await snapshot.readAsBytes());
      expect((preview['counts'] as Map)['set_entries'], 1);
      await db.renameMeso(meso.id, 'Changed');
      await backups.restore(preview['token'] as String);
      expect(await trainingSnapshot(db), before);
      expect(await readMeta(db, 'epoch'), isNot(epoch));
      expect((await db.getSetsForSession(session.id)).single.weight, 87.5);
    },
  );

  test('invalid backup leaves the live database intact', () async {
    final before = await trainingSnapshot(db);
    await expectLater(
      backups.inspect(List.filled(4096, 65)),
      refused('invalid_backup'),
    );
    expect(Directory('${dir.path}/backups').listSync(), isEmpty);
    expect(await trainingSnapshot(db), before);
  });

  test('foreign keys reject orphan set changes', () async {
    await expectLater(
      db.customStatement(
        "INSERT INTO session_logs (id, mesocycle_id, week_idx, day_idx) VALUES ('orphan', 'missing', 0, 0)",
      ),
      throwsA(anything),
    );
  });

  Future<List<int>> altered(String sql) async {
    final file = await backups.snapshot();
    final copy = sqlite3.open(file.path);
    copy.execute(sql);
    copy.close();
    return file.readAsBytes();
  }

  test('a change made during a restore is in its recovery snapshot', () async {
    final busy = _BusyBackups(Store(db), Directory('${dir.path}/busy'));
    final preview = await busy.inspect(await backups.export());
    busy.beforeReplacing = [() => db.setSetting('marker', 'late'), () async {}];
    await busy.restore(preview['token'] as String);
    expect(await db.getSetting('marker'), isNull);
    final recovery = sqlite3.open(busy.directory.listSync().single.path);
    expect(
      recovery.select("SELECT value FROM settings WHERE key = 'marker'"),
      hasLength(1),
    );
    recovery.close();
  });

  test('a restore refused while data keeps changing can be repeated', () async {
    final busy = _BusyBackups(Store(db), Directory('${dir.path}/busy'));
    final token =
        (await busy.inspect(await backups.export()))['token'] as String;
    busy.beforeReplacing = [
      for (var change = 0; change < 5; change++)
        () => db.setSetting('marker', '$change'),
    ];
    await expectLater(busy.restore(token), refused('restore_busy'));
    expect(await db.getSetting('marker'), '4');
    await busy.restore(token);
    expect(await db.getSetting('marker'), isNull);
    expect(busy.directory.listSync(), hasLength(1));
  });

  test('a running restore keeps its file when others are cleaned up', () async {
    var now = DateTime.now();
    var restored = false;
    final busy = _BusyBackups(
      Store(db),
      Directory('${dir.path}/busy'),
      now: () => now,
      onRestored: () async => restored = true,
    );
    final token =
        (await busy.inspect(await backups.export()))['token'] as String;
    busy.beforeReplacing = [
      () async {
        now = now.add(const Duration(hours: 2));
        await busy.removeAbandonedPreviews();
      },
    ];
    await busy.restore(token);
    expect(restored, isTrue);
  });

  test('a restore completes when its file cannot be removed', () async {
    var restored = false;
    final folder = Directory('${dir.path}/kept');
    final busy = _BusyBackups(
      Store(db),
      folder,
      onRestored: () async => restored = true,
    );
    final token =
        (await busy.inspect(await backups.export()))['token'] as String;
    addTearDown(() => Process.run('chmod', ['700', folder.path]));
    busy.beforeReplacing = [
      () async {
        await Process.run('chmod', ['500', folder.path]);
      },
    ];
    await busy.restore(token);
    expect(restored, isTrue);
  });

  test('a preview cannot replace a backup restored after it', () async {
    final backup = await backups.export();
    final first = await backups.inspect(backup);
    final second = await backups.inspect(backup);
    await backups.restore(second['token'] as String);
    final restored = await trainingSnapshot(db);
    await expectLater(
      backups.restore(
        first['token'] as String,
        expectedEpoch: await readMeta(db, 'epoch'),
      ),
      refused('expired_import'),
    );
    expect(await trainingSnapshot(db), restored);
  });

  test('a backup with other columns or invalid rows is refused', () async {
    final before = await trainingSnapshot(db);
    await expectLater(
      backups.inspect(await altered('ALTER TABLE exercises ADD COLUMN extra')),
      refused('invalid_backup'),
    );
    final preview = await backups.inspect(
      await altered('''
        DROP TABLE settings;
        CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT);
        INSERT INTO settings VALUES ('empty', NULL);
      '''),
    );
    await expectLater(
      backups.restore(preview['token'] as String),
      refused('invalid_backup'),
    );
    expect(await trainingSnapshot(db), before);
  });

  test('an export holds only training data and can be restored', () async {
    for (var i = 0; i < 20; i++) {
      await db.setSetting('large', '$i' * 100000);
    }
    final before = await trainingSnapshot(db);
    final snapshot = await backups.snapshot();
    final export = await backups.export();
    expect(export.length, lessThan(await snapshot.length() ~/ 3));
    final file = File('${dir.path}/export.sqlite')..writeAsBytesSync(export);
    final copy = sqlite3.open(file.path);
    expect(
      copy
          .select('SELECT name FROM sqlite_master')
          .where((row) => (row['name'] as String).startsWith('sg_')),
      isEmpty,
    );
    copy.close();
    final preview = await backups.inspect(export);
    await backups.restore(preview['token'] as String);
    expect(await trainingSnapshot(db), before);
  });

  test('abandoned previews are removed after an hour', () async {
    var now = DateTime.now();
    final timed = Backups(
      Store(db),
      Directory('${dir.path}/timed'),
      now: () => now,
    );
    Iterable<String> previews() => timed.directory
        .listSync()
        .map((file) => file.uri.pathSegments.last)
        .where((name) => name.startsWith('import-'));
    final backup = await timed.export();
    final abandoned = await timed.inspect(backup);
    final recovery = await timed.snapshot();
    now = now.add(const Duration(hours: 2));
    await expectLater(
      timed.restore(abandoned['token'] as String),
      refused('expired_import'),
    );
    expect(previews(), isEmpty);
    File('${timed.directory.path}/import-orphan.sqlite').writeAsStringSync('');
    await timed.inspect(backup);
    expect(previews(), hasLength(1));
    expect(previews(), isNot(contains('import-orphan.sqlite')));
    expect(recovery.existsSync(), isTrue);
  });

  test('previews that cannot be removed are left alone', () async {
    final folder = Directory('${dir.path}/locked')..createSync();
    File('${folder.path}/import-old.sqlite').writeAsStringSync('');
    final timed = Backups(
      Store(db),
      folder,
      now: () => DateTime.now().add(const Duration(hours: 2)),
    );
    addTearDown(() => Process.run('chmod', ['700', folder.path]));
    for (final mode in ['500', '000']) {
      await Process.run('chmod', [mode, folder.path]);
      await timed.removeAbandonedPreviews();
    }
  });

  test('simultaneous inspections can remove the same old previews', () async {
    final timed = Backups(
      Store(db),
      Directory('${dir.path}/shared'),
      now: () => DateTime.now().add(const Duration(hours: 2)),
    );
    final backup = await timed.export();
    for (var i = 0; i < 20; i++) {
      File('${timed.directory.path}/import-$i.sqlite').writeAsStringSync('');
    }
    await Future.wait([
      for (var i = 0; i < 4; i++) timed.removeAbandonedPreviews(),
    ]);
    expect((await timed.inspect(backup))['token'], isNotNull);
  });

  test('a repeated restore request joins the one already running', () async {
    final epoch = await readMeta(db, 'epoch');
    final token =
        (await backups.inspect(await backups.export()))['token'] as String;
    final first = backups.restore(token);
    final repeated = backups.restore(token).catchError((_) {});
    await Future<void>.delayed(Duration.zero);
    await backups.cancelRestore(token);
    expect(await readMeta(db, 'epoch'), isNot(epoch));
    await [first, repeated].wait;
  });

  test('a cancelled restore can no longer happen', () async {
    final epoch = await readMeta(db, 'epoch');
    final backup = await backups.export();
    final unused = (await backups.inspect(backup))['token'] as String;
    await backups.cancelRestore(unused);
    await expectLater(backups.restore(unused), refused('expired_import'));
    expect(await readMeta(db, 'epoch'), epoch);

    final raced = (await backups.inspect(backup))['token'] as String;
    final cancelling = backups.cancelRestore(raced);
    await expectLater(backups.restore(raced), refused('expired_import'));
    await cancelling;
    expect(await readMeta(db, 'epoch'), epoch);

    final running = (await backups.inspect(backup))['token'] as String;
    final restoring = backups.restore(running);
    await backups.cancelRestore(running);
    expect(await readMeta(db, 'epoch'), isNot(epoch));
    await restoring;
  });
}
