import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart' show OrderingTerm;
import 'package:drift/native.dart';
import 'package:strength_guru_core/db/database.dart';
import 'package:strength_guru_core/db/queries.dart';
import 'package:strength_guru_core/models/history_import_data.dart';
import 'package:strength_guru_core/services/history_import.dart';
import 'package:strength_guru_core/sync/protocol.dart';
import 'package:test/test.dart';

import 'history_fixtures.dart';

HistoryPlan plan(
  String csv, {
  WeightUnit? unit,
  bool warmups = false,
  int maxBatchBytes = historyBatchBytes,
}) {
  final parsed = parseHistory(csv);
  return planHistory(
    parsed,
    unit: unit,
    includeWarmups: warmups,
    maxBatchBytes: maxBatchBytes,
    exercises: {
      for (final title in parsed.titles)
        title: HistoryExercise(title: title, name: title),
    },
  );
}

class _SourceSet {
  _SourceSet(this.id, this.reps, {this.warmup = false});

  final int id;
  int reps;
  bool warmup;
  double extra = 0;

  String row({required bool malformed}) =>
      '2025-04-01 10:00:00,Day,1m,Squat,${warmup ? 'W' : '1'},'
      '${id + extra},${malformed ? 'x' : reps},0,0,,,';
}

/// Every set keeps its own whole number of kilograms, which edits and
/// duplicates cannot change, so each database row can be traced to its set.
Future<void> _reimportRandomly(Random random, int run) async {
  final db = AppDatabase(NativeDatabase.memory());
  var nextId = 20;
  _SourceSet create() => _SourceSet(
    nextId++,
    1 + random.nextInt(12),
    warmup: random.nextInt(4) == 0,
  );
  final source = [for (var i = 0; i < 1 + random.nextInt(5); i++) create()];
  final imported = <int>{}, deletedInApp = <int>{};
  final changedInApp = <int>{};
  var everEditedOrDeleted = false, everRetagged = false;
  for (var round = 0; round < 6; round++) {
    final why = 'run $run round $round';
    for (var change = random.nextInt(3); round > 0 && change > 0; change--) {
      final at = random.nextInt(source.length);
      switch (random.nextInt(5)) {
        case 0:
          source[at].reps = 1 + random.nextInt(12);
          everEditedOrDeleted = true;
        case 1:
          source[at].extra = 0.25 * (1 + random.nextInt(3));
          everEditedOrDeleted = true;
        case 2:
          source.insert(random.nextInt(source.length + 1), create());
        case 3:
          if (source.length == 1) break;
          source.removeAt(at);
          everEditedOrDeleted = true;
        case 4:
          source[at].warmup = !source[at].warmup;
          everRetagged = true;
      }
    }
    final broken = random.nextInt(3) == 0
        ? source[random.nextInt(source.length)]
        : null;
    final warmups = random.nextBool();
    final parsed = parseHistory(
      [
        strongHeader,
        for (final set in source) set.row(malformed: set == broken),
      ].join('\n'),
    );
    final batches = planHistory(
      parsed,
      unit: WeightUnit.kg,
      includeWarmups: warmups,
      exercises: const {
        'Squat': HistoryExercise(title: 'Squat', name: 'Squat'),
      },
    ).batches;
    var result = const HistoryImportResult();
    for (final batch in batches) {
      result += await db.importHistory(batch);
    }
    final rows = await db.select(db.setEntries).get();
    final stored = [for (final row in rows) row.weight!.floor()];
    expect(stored.toSet(), hasLength(stored.length), reason: 'duplicate, $why');
    expect(
      stored.toSet().intersection(deletedInApp),
      isEmpty,
      reason: 'restored a deleted set, $why',
    );
    for (final row in rows) {
      if (changedInApp.contains(row.weight!.floor())) {
        expect(row.rir, 9, reason: 'rewrote a set changed in the app, $why');
      }
    }
    final reported = {
      for (final note in [...result.differing, ...result.held])
        note.weight!.floor(),
    };
    for (final set in source) {
      if (set == broken || (set.warmup && !warmups)) continue;
      if (stored.contains(set.id) || deletedInApp.contains(set.id)) continue;
      expect(reported, contains(set.id), reason: 'silently dropped, $why');
      expect(
        everEditedOrDeleted || broken != null || (everRetagged && !warmups),
        isTrue,
        reason: 'held a set that is unambiguously new, $why',
      );
    }
    imported.addAll(stored);
    if (rows.isNotEmpty && random.nextInt(3) == 0) {
      final row = rows[random.nextInt(rows.length)];
      final id = row.weight!.floor();
      if (random.nextBool()) {
        await db.deleteSetEntry(row.id);
        deletedInApp.add(id);
        changedInApp.remove(id);
      } else {
        await db.upsertSetEntry(
          sessionId: row.sessionId,
          exerciseId: row.exerciseId,
          slotId: row.slotId!,
          setIndex: row.setIndex,
          weight: row.weight,
          reps: row.reps,
          rir: 9,
          done: true,
        );
        changedInApp.add(id);
      }
    }
  }
  await db.close();
}

void main() {
  test('parses a Hevy export and totals it', () {
    final parsed = parseHistory(hevyExport);
    expect(parsed.source, HistorySource.hevy);
    expect(parsed.unit, WeightUnit.kg);
    expect(parsed.errors, isEmpty);
    expect(parsed.skipped, hasLength(1));
    expect(parsed.rows.where((row) => !row.warmup).map((row) => row.rir), [
      null,
      null,
      2,
      1,
      0,
      null,
    ]);

    final result = plan(hevyExport);
    expect(result.sets, 6);
    expect(result.reps, 47);
    expect(result.volume, 2247.5);
    expect(result.warmups, 1);
    expect(result.days, 2);
    expect(result.first, DateTime.utc(2025, 3, 28));
    expect(result.last, DateTime.utc(2026, 1, 2));
    expect(result.batches.map((batch) => batch.year), [2025, 2026]);
  });

  test('parses quoted Strong rows with a byte order mark and CRLF', () {
    final parsed = parseHistory(decodeHistoryFile(utf8.encode(strongExport)));
    expect(parsed.source, HistorySource.strong);
    expect(parsed.unit, isNull);
    expect(parsed.needsUnit, isTrue);
    expect(parsed.errors, isEmpty);
    expect(parsed.skipped, hasLength(1));
    expect(parsed.rows.map((row) => row.line), [2, 3, 7]);
    expect(() => plan(strongExport), throwsStateError);

    final pounds = plan(strongExport, unit: WeightUnit.lb);
    expect(pounds.sets, 2);
    expect(pounds.reps, 8);
    expect(pounds.volume, closeTo(612.35, 0.01));
    expect(pounds.warmups, 1);
    expect(plan(strongExport, unit: WeightUnit.kg).volume, 1350);
  });

  test('reads semicolons, comma decimals and a unit column', () {
    final parsed = parseHistory(strongSemicolonExport);
    expect(parsed.errors, isEmpty);
    expect(parsed.needsUnit, isFalse);
    expect(parsed.rows.first.weight, 102.5);
    expect(parsed.rows.first.rir, 2);
    expect(
      plan(strongSemicolonExport).volume,
      closeTo(102.5 * 5 + 220 * 0.45359237 * 4, 0.01),
    );
  });

  test('reports malformed rows with their line numbers', () {
    String row(String date, String order, String weight, String reps) =>
        '$date,Day,1m,Squat,$order,$weight,$reps,0,0,,,';
    final parsed = parseHistory(
      [
        strongHeader,
        row('02/04/2025', '1', '100', '5'),
        row('2025-02-31 10:00:00', '1', '100', '5'),
        row('2025-04-02 10:00:00', '1', '62,5', '5'),
        row('2025-04-02 10:00:00', '1', '"62,5"', '5'),
        row('2025-04-02 10:00:00', '1', '100', 'five'),
        row('2025-04-02 10:00:00', 'X', '100', '5'),
        row('2025-04-02 10:00:00', '1', '-20', '5'),
        row('2025-04-02 10:00:00', '1', '2500', '5'),
        '2025-04-02 10:00:00,"Day',
      ].join('\n'),
    );
    expect(parsed.errors.map((error) => error.line), [2, 3, 4, 5, 6, 7, 8, 10]);
    expect(parsed.errors[0].reason, 'Unrecognised date "02/04/2025".');
    expect(parsed.errors[2].reason, 'Expected 12 columns, found 13.');
    expect(parsed.errors[3].reason, 'Invalid weight "62,5".');
    expect(
      parsed.errors.last.reason,
      'A quoted field is never closed, so lines 10 to 10 were not read.',
    );
    final result = planHistory(
      parsed,
      unit: WeightUnit.kg,
      exercises: const {
        'Squat': HistoryExercise(title: 'Squat', name: 'Squat'),
      },
    );
    expect(result.sets, 0);
    expect(result.errors.map((error) => error.line), contains(9));
    expect(() => parseHistory('a,b\n1,2'), throwsFormatException);
  });

  test('matches exact names and names with the equipment moved', () {
    const library = <LibraryExercise>[
      (id: '1', name: 'Barbell Bench Press', group: 'chest'),
      (id: '2', name: 'Pull-ups', group: 'back'),
    ];
    expect(matchExercise('Bench Press (Barbell)', library)?.id, '1');
    expect(matchExercise('pull up', library)?.id, '2');
    expect(matchExercise('Bench Press', library), isNull);
  });

  test('splits a large year into batches that keep every set', () {
    final batches = plan(hevyExport, maxBatchBytes: 1).batches;
    expect(batches.map((batch) => batch.year), [2025, 2025, 2026]);
    expect(
      batches
          .expand((b) => b.workouts)
          .expand((w) => w.sets)
          .where((set) => set.writable),
      hasLength(6),
    );
    for (final batch in batches) {
      batch.validate();
    }
  });

  group('writing', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    Future<int> import(
      String csv, {
      bool warmups = false,
      int maxBatchBytes = historyBatchBytes,
    }) async {
      var added = 0;
      for (final batch in plan(
        csv,
        warmups: warmups,
        maxBatchBytes: maxBatchBytes,
      ).batches) {
        added += (await db.importHistory(batch)).added;
      }
      return added;
    }

    Future<List<SetEntry>> sets() => db.select(db.setEntries).get();

    Future<String> idOf(String name) async =>
        (await db.exercisesByNames([name])).single.id;

    test('creates inactive yearly blocks with merged days', () async {
      final active = await db.createMeso('Current');
      expect(await import(hevyExport), 6);

      final blocks = await db.select(db.mesocycles).get();
      expect((await db.getActiveMesocycle())!.id, active.id);
      final history = blocks.firstWhere((b) => b.name == 'Hevy history 2025');
      expect(history.isActive, isFalse);
      expect(history.startDate, DateTime(2024, 12, 30, 12));
      expect(history.numWeeks, 13);
      expect(
        blocks.firstWhere((b) => b.name == 'Hevy history 2026').startDate,
        DateTime(2025, 12, 29, 12),
      );
      final session = (await db.getSessionLog(history.id, 12, 4))!;
      final bench = await idOf('Bench Press (Barbell)');
      final benchSets = (await db.getSetsForSession(
        session.id,
      )).where((set) => set.exerciseId == bench).toList();
      expect(
        benchSets.map((set) => set.setIndex),
        unorderedEquals([0, 1, 2, 3]),
      );
      expect(
        benchSets.firstWhere((set) => set.setIndex == 3).loggedAt,
        DateTime(2025, 3, 28, 19),
      );
      expect(await db.select(db.weekTargets).get(), isEmpty);
      expect(await db.select(db.dayOverrides).get(), isEmpty);

      final previous = await db.previousSetEntry(
        exerciseId: bench,
        setIndex: 0,
      );
      expect((previous!.weight, previous.reps), (70.0, 5));
    });

    test('a repeat adds nothing and an extension only new sets', () async {
      expect(await import(hevyExport, maxBatchBytes: 1), 6);
      expect(await import(hevyExport), 0);
      final extended =
          '$hevyExport\n"Session","4 Apr 2025, 17:00","","",'
          '"Pull Up",,"",0,"normal",,11,,,';
      expect(await import(extended), 1);
      expect(await sets(), hasLength(7));
      expect(await db.select(db.mesocycles).get(), hasLength(2));
      expect(await db.select(db.exerciseSlots).get(), hasLength(3));
    });

    test('warmups can be added by a later import', () async {
      await import(hevyExport);
      expect(await import(hevyExport, warmups: true), 1);
    });

    test('keeps edited sets and does not restore deleted ones', () async {
      await import(hevyExport);
      final before = await sets();
      final edited = before.firstWhere((set) => set.reps == 9);
      final deleted = before.firstWhere((set) => set.reps == 7);
      await db.upsertSetEntry(
        sessionId: edited.sessionId,
        exerciseId: edited.exerciseId,
        slotId: edited.slotId!,
        setIndex: edited.setIndex,
        reps: 15,
        done: true,
      );
      await db.deleteSetEntry(deleted.id);

      expect(await import(hevyExport), 0);
      final after = await sets();
      expect(after, hasLength(5));
      expect(after.firstWhere((set) => set.id == edited.id).reps, 15);
    });

    test('deleting a history block lets it be imported again', () async {
      await import(hevyExport);
      final block = (await db.select(db.mesocycles).get()).firstWhere(
        (b) => b.name == 'Hevy history 2025',
      );
      await db.deleteMeso(block.id);
      expect(await import(hevyExport), 5);
      expect(await sets(), hasLength(6));
    });

    test('rejects invalid values without writing', () async {
      final batch = plan(hevyExport).batches.first;
      final bad = HistoryImportData.fromJson({
        ...batch.toJson(),
        'workouts': [
          {
            'start': '2025-03-28T10:00:00',
            'at': '2025-03-28T10:00:00Z',
            'sets': [
              [0, 0, 2001, 5, null, 2001, null, false, 'kg', true],
            ],
            'unsure': <int>[],
          },
        ],
      });
      await expectLater(db.importHistory(bad), throwsFormatException);
      expect(await db.select(db.mesocycles).get(), isEmpty);
    });

    String squat(
      String order,
      String weight,
      String reps, {
      String day = '01',
    }) => '2025-04-$day 10:00:00,Day,1m,Squat,$order,$weight,$reps,0,0,,,';
    String export(List<String> rows) => [strongHeader, ...rows].join('\n');
    Future<int> squats(String csv, {WeightUnit unit = WeightUnit.kg}) async {
      var added = 0;
      for (final batch in plan(csv, unit: unit, warmups: true).batches) {
        added += (await db.importHistory(batch)).added;
      }
      return added;
    }

    Future<List<(double?, int?)>> logged() async => [
      for (final set in await (db.select(
        db.setEntries,
      )..orderBy([(t) => OrderingTerm.asc(t.setIndex)])).get())
        (set.weight, set.reps),
    ];

    test('imports a corrected row that was rejected before', () async {
      await squats(
        export([
          squat('1', '60', '10'),
          squat('2', '70', 'eight'),
          squat('3', '80', '6'),
        ]),
      );
      expect(
        await squats(
          export([
            squat('1', '60', '10'),
            squat('2', '70', '8'),
            squat('3', '80', '6'),
          ]),
        ),
        1,
      );
      expect(await logged(), [(60.0, 10), (80.0, 6), (70.0, 8)]);
    });

    test('imports a set inserted in the middle of an exercise', () async {
      await squats(export([squat('1', '60', '10'), squat('2', '80', '6')]));
      expect(
        await squats(
          export([
            squat('1', '60', '10'),
            squat('2', '70', '8'),
            squat('3', '80', '6'),
          ]),
        ),
        1,
      );
      expect(await logged(), [(60.0, 10), (80.0, 6), (70.0, 8)]);
    });

    test('keeps the first version of a set edited in the source app', () async {
      await squats(export([squat('1', '60', '10'), squat('2', '80', '6')]));
      final edited = export([squat('1', '60', '10'), squat('2', '82.5', '6')]);
      expect(await squats(edited, unit: WeightUnit.lb), 0);
      final result = await db.importHistory(
        plan(edited, unit: WeightUnit.kg).batches.single,
      );
      expect((result.added, result.differing.single.weight), (0, 82.5));
      expect(await logged(), [(60.0, 10), (80.0, 6)]);
    });

    test('holds sets that may be edits or new ones', () async {
      await squats(export([squat('1', '60', '10'), squat('2', '80', '6')]));
      final result = await db.importHistory(
        plan(
          export([
            squat('1', '60', '10'),
            squat('2', '82.5', '6'),
            squat('3', '90', '3'),
          ]),
          unit: WeightUnit.kg,
        ).batches.single,
      );
      expect(result.held.map((note) => note.weight), [82.5, 90]);
      expect(await logged(), [(60.0, 10), (80.0, 6)]);
    });

    test('warmups left out later do not absorb new sets', () async {
      await squats(export([squat('W', '40', '10'), squat('1', '60', '10')]));
      final extended = export([
        squat('W', '40', '10'),
        squat('1', '60', '10'),
        squat('2', '80', '6'),
      ]);
      final batch = plan(extended, unit: WeightUnit.kg).batches.single;
      expect((await db.importHistory(batch)).added, 1);
      expect(await squats(extended), 0);
    });

    test('avoids the index of a set logged in the app', () async {
      await squats(export([squat('1', '60', '10')]));
      final first = (await sets()).single;
      await db.upsertSetEntry(
        sessionId: first.sessionId,
        exerciseId: first.exerciseId,
        slotId: first.slotId!,
        setIndex: 1,
        weight: 65,
        reps: 5,
        done: true,
      );
      await squats(export([squat('1', '60', '10'), squat('2', '80', '6')]));
      expect((await sets()).map((set) => set.setIndex), [0, 1, 2]);
    });

    test('writes one memory setting per workout', () async {
      await squats(
        export([
          squat('1', '60', '10'),
          squat('2', '80', '6'),
          '2025-04-01 10:00:00,Day,1m,Row,1,50,8,0,0,,,',
          squat('1', '60', '10', day: '02'),
        ]),
      );
      expect(await db.select(db.settings).get(), hasLength(2));
    });

    Future<void> send(String csv, {bool warmups = false}) async {
      final unit = parseHistory(csv).unit ?? WeightUnit.kg;
      for (final batch in plan(csv, unit: unit, warmups: warmups).batches) {
        await db.importHistory(batch);
      }
    }

    test('refuses to clear or duplicate a day of a history block', () async {
      await send(
        export([squat('1', '60', '10'), squat('1', '80', '5', day: '04')]),
      );
      final block = (await db.select(db.mesocycles).get()).single;
      for (final command in [
        ('clearDay', {'mesoId': block.id, 'dayIdx': 1}),
        ('duplicateDay', {'mesoId': block.id, 'fromIdx': 1, 'toIdx': 4}),
      ]) {
        await expectLater(
          executeCommand(db, command.$1, command.$2),
          throwsA(isA<ProtocolException>()),
        );
      }
      expect(await sets(), hasLength(2));
    });

    test('does not duplicate a warmup retagged as a working set', () async {
      await send(export([squat('W', '40', '10')]), warmups: true);
      await send(export([squat('1', '40', '10')]), warmups: true);
      expect(await logged(), [(40.0, 10)]);
    });

    test('holds a new set beside a left out warmup until it counts', () async {
      final retagged = export([squat('W', '60', '10'), squat('1', '80', '6')]);
      await send(export([squat('1', '60', '10')]));
      await send(retagged);
      expect(await logged(), [(60.0, 10)]);
      await send(retagged, warmups: true);
      expect(await logged(), [(60.0, 10), (80.0, 6)]);
    });

    test('a rejected row neither loses nor duplicates a set', () async {
      final full = [
        squat('1', '60', '10'),
        squat('2', '70', '8'),
        squat('3', '80', '6'),
      ];
      final added = squat('4', '90', '3');
      await send(export(full));
      await send(export([full[0], squat('2', '70', 'eight'), full[2], added]));
      await send(export([...full, added]));
      expect(await logged(), [(60.0, 10), (70.0, 8), (80.0, 6), (90.0, 3)]);
    });

    test('recognises sets when the source app switches to pounds', () async {
      String hevy(String unit, List<String> rows) => [
        hevyHeader.replaceFirst('weight_kg', 'weight_$unit'),
        for (final row in rows)
          '"S","2 Jan 2026, 08:00","","","Squat",,"",0,"normal",$row,,,',
      ].join('\n');
      await send(hevy('kg', ['100,5', '60,8']));
      await send(hevy('lbs', ['220.46,5', '100,5', '132.28,8']));
      expect(await logged(), [
        (100.0, 5),
        (60.0, 8),
        (100 * WeightUnit.lb.kilograms, 5),
      ]);
    });

    test('never promotes a history block', () async {
      await import(hevyExport);
      final plan = await db.createMeso('Current');
      await db.deleteMeso(plan.id);
      expect(await db.getActiveMesocycle(), isNull);
      final older = await db.createMeso('Older');
      final newer = await db.createMeso('Newer');
      await db.deleteMeso(newer.id);
      expect((await db.getActiveMesocycle())!.id, older.id);
    });

    test('refuses to move the dates of a history block', () async {
      await import(hevyExport);
      final block = (await db.select(db.mesocycles).get()).first;
      for (final change in [
        () => db.deleteWeek(block.id, 0),
        () => db.setMesoNumWeeks(block.id, 60),
        () => db.setMesoCurrentWeek(block.id, 0),
        () => db.swapDays(block.id, 0, 4),
      ]) {
        await expectLater(change(), throwsA(isA<ProtocolException>()));
      }
    });

    test(
      'does not duplicate an edited set next to a left out warmup',
      () async {
        await send(export([squat('W', '60', '10'), squat('1', '60', '10')]));
        await send(export([squat('W', '60', '10'), squat('1', '62.5', '10')]));
        expect(await logged(), [(60.0, 10)]);
      },
    );

    test('recognises a set that returns to its imported values', () async {
      await send(export([squat('1', '80', '6')]));
      await send(export([squat('1', '82.5', '6')]));
      await send(export([squat('1', '80', '6'), squat('2', '90', '3')]));
      expect(await logged(), [(80.0, 6), (90.0, 3)]);
    });

    test(
      'allows or refuses every program command on a history block',
      () async {
        await import(hevyExport);
        final block = (await db.select(db.mesocycles).get()).firstWhere(
          (b) => b.name == 'Hevy history 2025',
        );
        final id = block.id;
        final slot = (await db.select(db.exerciseSlots).get()).firstWhere(
          (s) => s.mesocycleId == id,
        );
        final session = (await db.getSessionLog(id, 12, 4))!;
        final before = await sets();
        final target = {
          'mesoId': id,
          'slotId': slot.id,
          'reps': [5],
          'rir': [2],
        };
        final refused = <String, Map<String, dynamic>>{
          'setMesoCurrentWeek': {'id': id, 'targetWeekIdx': 0},
          'setMesoNumWeeks': {'id': id, 'numWeeks': 60},
          'deleteWeek': {'mesoId': id, 'weekIdx': 0},
          'swapDays': {'mesoId': id, 'dayA': 0, 'dayB': 4},
          'clearDay': {'mesoId': id, 'dayIdx': 4},
          'duplicateDay': {'mesoId': id, 'fromIdx': 0, 'toIdx': 4},
        };
        expect(refused.keys.toSet(), historyRefusedCommands);
        for (final MapEntry(:key, :value) in refused.entries) {
          await expectLater(
            executeCommand(db, key, value),
            throwsA(isA<ProtocolException>()),
            reason: key,
          );
        }
        final allowed = <(String, Map<String, dynamic>)>[
          ('renameMeso', {'id': id, 'name': 'Old log'}),
          ('activateMeso', {'id': id}),
          ('duplicateMeso', {'id': id, 'newName': 'Copy'}),
          ('toggleDeloadWeek', {'mesoId': id, 'weekIdx': 0}),
          (
            'findOrCreateExerciseSlot',
            {'mesoId': id, 'exerciseId': slot.exerciseId},
          ),
          ('createExerciseSlot', {'mesoId': id, 'exerciseId': slot.exerciseId}),
          ('upsertWeekTarget', {...target, 'weekIdx': 0}),
          (
            'applyWeekTargetForward',
            {...target, 'fromWeekIdx': 0, 'numWeeks': 2},
          ),
          (
            'applyExerciseProgression',
            {
              'mesoId': id,
              'numWeeks': 2,
              'slotId': slot.id,
              'sets': [
                {'startReps': 8, 'endReps': 10, 'startRir': 3, 'endRir': 1},
              ],
              'deloadWeeks': <int>[],
            },
          ),
          (
            'setDayOverride',
            {
              'mesoId': id,
              'weekIdx': 0,
              'dayIdx': 0,
              'slotIds': [slot.id],
            },
          ),
          (
            'setWeekForwardOverride',
            {
              'mesoId': id,
              'fromWeek': 0,
              'numWeeks': 2,
              'dayIdx': 0,
              'slotIds': [slot.id],
            },
          ),
          ('clearProgramDay', {'mesoId': id, 'dayIdx': 0}),
          ('upsertProgramDay', {'mesoId': id, 'dayIdx': 0, 'label': 'Push'}),
          (
            'saveWeeklyReview',
            {
              'mesoId': id,
              'weekIdx': 12,
              'slotId': slot.id,
              'decision': 'Dismissed',
            },
          ),
          ('getOrCreateSessionLog', {'mesoId': id, 'weekIdx': 0, 'dayIdx': 0}),
          (
            'upsertSetEntry',
            {
              'sessionId': session.id,
              'exerciseId': slot.exerciseId,
              'slotId': slot.id,
              'setIndex': 20,
              'done': true,
            },
          ),
          (
            'setDayOverride',
            {
              'mesoId': id,
              'weekIdx': 1,
              'dayIdx': 0,
              'slotIds': [slot.id],
            },
          ),
          ('upsertWeekTarget', {...target, 'weekIdx': 1}),
          (
            'acceptDeload',
            {
              'mesoId': id,
              'weekIdx': 1,
              'changes': [
                {
                  'slotId': slot.id,
                  'expectedReps': [5],
                  'expectedRir': [2],
                  'reps': [5],
                  'rir': [3],
                },
              ],
            },
          ),
          ('undoDeload', {'mesoId': id, 'weekIdx': 1}),
        ];
        for (final (command, payload) in allowed) {
          await executeCommand(db, command, payload);
        }
        expect(await sets(), hasLength(before.length + 1));
        await executeCommand(db, 'deleteSetEntry', {'id': before.first.id});
        await executeCommand(db, 'deleteMeso', {'id': id});
      },
    );

    test('accepts an existing exercise from an old muscle group', () async {
      final legs = await db.findOrCreateExerciseByName('Old squat', 'Legs');
      final parsed = parseHistory(export([squat('1', '60', '10')]));
      final result = planHistory(
        parsed,
        unit: WeightUnit.kg,
        exercises: {
          'Squat': HistoryExercise(
            title: 'Squat',
            name: legs.name,
            id: legs.id,
            group: legs.group,
          ),
        },
      );
      expect((await db.importHistory(result.batches.single)).added, 1);
    });

    test('rejects impossible times and empty workouts', () async {
      final batch = plan(hevyExport).batches.first.toJson();
      const set = [0, 0, 50.0, 5, null, 50.0, null, false, 'kg', true];
      Map<String, Object> workout({
        String start = '2025-03-28T23:30:00',
        String at = '2025-03-28T23:30:00Z',
        List<Object?> sets = const [set],
      }) => {'start': start, 'at': at, 'sets': sets, 'unsure': <int>[]};
      Future<int> send(Map<String, Object> value) async {
        final data = HistoryImportData.fromJson({
          ...batch,
          'workouts': [value],
        });
        return (await db.importHistory(data)).added;
      }

      for (final invalid in [
        workout(start: '2025-03-28T25:00:00'),
        workout(at: '2025-03-30T01:00:00Z'),
        workout(at: '2025-03-27T09:00:00Z'),
        workout(sets: []),
        workout(
          sets: [
            [0, 0, 50.0, 0, null, 50.0, null, false, 'kg', true],
          ],
        ),
        workout(
          sets: [
            [0, 10001, 50.0, 5, null, 50.0, null, false, 'kg', true],
          ],
        ),
      ]) {
        await expectLater(send(invalid), throwsFormatException);
      }
      expect(await send(workout(at: '2025-03-29T12:00:00Z')), 1);
    });
  });

  test('never duplicates or silently drops across random re-imports', () async {
    final random = Random(7);
    for (var run = 0; run < 150; run++) {
      await _reimportRandomly(random, run);
    }
  });

  test('a unit is needed only for weighted rows that state none', () {
    final csv = [
      'Date,Exercise Name,Set Order,Weight,Weight Unit,Reps',
      '2025-04-01 10:00:00,Squat,1,100,kg,5',
      '2025-04-01 10:00:00,Squat,2,100,lbs,5',
      '2025-04-01 10:00:00,Pull Up,1,,,8',
    ].join('\n');
    expect(parseHistory(csv).needsUnit, isFalse);
    expect(plan(csv).volume, closeTo(726.8, 0.01));
    expect(plan(csv, unit: WeightUnit.lb).volume, closeTo(726.8, 0.01));
    final partial = '$csv\n2025-04-01 10:00:00,Squat,3,10,,1';
    expect(parseHistory(partial).needsUnit, isTrue);
    expect(plan(partial, unit: WeightUnit.kg).volume, closeTo(736.8, 0.01));
  });

  test('reports the lines lost to an unclosed quote', () {
    final parsed = parseHistory(
      '$strongHeader\n2025-04-01 10:00:00,"Day,1m\nsecond\nthird\n',
    );
    expect(
      parsed.errors.single.reason,
      'A quoted field is never closed, so lines 2 to 4 were not read.',
    );
  });

  test('counts a warmup without reps as skipped when included', () {
    final csv = '$strongHeader\n2025-04-01 10:00:00,Day,1m,Row,W,0,0,0,60,,,';
    expect((plan(csv).warmups, plan(csv).skipped), (1, 0));
    expect(plan(csv, warmups: true).skipped, 1);
  });

  test('reports decimal points in a file that uses decimal commas', () {
    final parsed = parseHistory(
      [
        'Date;Exercise Name;Set Order;Weight;Reps',
        '2025-04-01 10:00:00;Squat;1;1,234;5',
        '2025-04-01 10:00:00;Squat;2;1.234;5',
      ].join('\n'),
    );
    expect(parsed.rows.single.weight, 1.234);
    expect(parsed.errors.single.line, 3);
    expect(parsed.errors.single.reason, contains('decimal commas'));
  });
}
