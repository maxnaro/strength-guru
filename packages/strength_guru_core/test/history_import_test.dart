import 'dart:convert';

import 'package:drift/native.dart';
import 'package:strength_guru_core/db/database.dart';
import 'package:strength_guru_core/db/queries.dart';
import 'package:strength_guru_core/models/history_import_data.dart';
import 'package:strength_guru_core/services/history_import.dart';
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
    expect(parsed.errors.last.reason, 'A quoted field is never closed.');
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
      batches.expand((b) => b.workouts).expand((w) => w.sets),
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
        added += await db.importHistory(batch);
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
              [0, 0, 2001, 5, null],
            ],
          },
        ],
      });
      await expectLater(db.importHistory(bad), throwsFormatException);
      expect(await db.select(db.mesocycles).get(), isEmpty);
    });
  });
}
