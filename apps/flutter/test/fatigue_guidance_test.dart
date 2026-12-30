import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/weekly_review_screen.dart';
import 'package:strength_guru/services/fatigue_guidance.dart';
import 'package:strength_guru/services/weekly_review.dart';
import 'package:strength_guru_core/sync/deload.dart';
import 'package:strength_guru_core/sync/protocol.dart';

const declining = [10, 9, 8];

Future<AppDatabase> block({
  List<int>? bench = declining,
  List<int>? squat = declining,
  String deloads = '',
  int numWeeks = 6,
}) async {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await db
      .into(db.mesocycles)
      .insert(
        MesocyclesCompanion.insert(
          id: 'meso',
          name: 'Training',
          startDate: DateTime(2025),
        ),
      );
  await db.customStatement(
    "UPDATE mesocycles SET deload_weeks = '$deloads', num_weeks = $numWeeks",
  );
  for (final (slot, name) in [('bench', 'Bench press'), ('squat', 'Squat')]) {
    await db
        .into(db.exercises)
        .insert(
          ExercisesCompanion.insert(id: slot, name: name, group: 'chest'),
        );
    await db
        .into(db.exerciseSlots)
        .insert(
          ExerciseSlotsCompanion.insert(
            id: slot,
            mesocycleId: 'meso',
            exerciseId: slot,
          ),
        );
    for (var week = 0; week < numWeeks; week++) {
      await db.upsertWeekTarget(
        mesoId: 'meso',
        weekIdx: week,
        slotId: slot,
        reps: [8, 8, 8, 8],
        rir: [1, 2, 3, 5],
      );
    }
  }
  await db.setDayOverride('meso', -1, 0, ['bench', 'squat']);
  for (var week = 0; week < 3; week++) {
    await db.customStatement(
      "INSERT INTO session_logs (id, mesocycle_id, week_idx, day_idx) VALUES ('s$week', 'meso', $week, 0)",
    );
    for (final (slot, reps) in [('bench', bench), ('squat', squat)]) {
      if (reps == null || reps[week] == 0) continue;
      for (final index in [0, 1]) {
        await logSet(db, week, slot, index, reps[week]);
      }
    }
  }
  return db;
}

Future<void> logSet(
  AppDatabase db,
  int week,
  String slot,
  int index,
  int reps,
) => db.upsertSetEntry(
  sessionId: 's$week',
  exerciseId: slot,
  slotId: slot,
  setIndex: index,
  weight: 100,
  reps: reps,
  rir: 2,
  done: true,
);

Future<Mesocycle> mesoOf(AppDatabase db) =>
    db.select(db.mesocycles).getSingle();

Future<FatigueGuidance> guidance(AppDatabase db, [int week = 2]) async =>
    (await loadWeeklyReview(db, await mesoOf(db), week)).guidance;

Future<void> accept(AppDatabase db) async => executeCommand(
  db,
  'acceptDeload',
  deloadPayload('meso', 3, (await guidance(db)).changes),
);

Future<void> undo(AppDatabase db, {String? deletedWeeks}) => executeCommand(
  db,
  'undoDeload',
  {'mesoId': 'meso', 'weekIdx': 3, 'deletedWeeks': ?deletedWeeks},
);

Future<List<List<List<int>>>> targets(AppDatabase db, int week) async => [
  for (final slot in ['bench', 'squat'])
    if (await db.getWeekTarget('meso', week, slot) case final target?)
      [target.reps, target.rir],
];

Matcher refused(String message) => throwsA(
  isA<ProtocolException>().having(
    (error) => error.message,
    'message',
    contains(message),
  ),
);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('two exercises declining twice propose a deload', () async {
    final result = await guidance(await block());
    expect(result.reason, contains('Bench press and Squat'));
    expect(result.changes, hasLength(2));
    expect(result.changes.first.reps, [8, 8]);
    expect(result.changes.first.rir, [3, 4]);
  });

  test('set reductions keep at least one set and never lower RIR', () {
    expect(
      [for (var sets = 1; sets <= 8; sets++) deloadSets(sets)],
      [1, 1, 2, 2, 3, 4, 4, 5],
    );
    expect([0, 3, 4, 5].map(deloadRir), [2, 4, 4, 5]);
  });

  test('an exercise swapped out of the week gives no signal', () async {
    final db = await block();
    final before = await loadWeeklyReview(db, await mesoOf(db), 2);
    await db.setDayOverride('meso', 2, 0, ['squat']);
    final after = await loadWeeklyReview(db, await mesoOf(db), 2);
    expect(before.guidance.reason, contains('Bench press'));
    expect(after.guidance.reason, isNull);
    expect(after.sets, before.sets);
  });

  test(
    'sets from a day the exercise was swapped out of give no signal',
    () async {
      final db = await block();
      await db.setDayOverride('meso', -1, 3, ['bench']);
      final before = await loadWeeklyReview(db, await mesoOf(db), 2);
      await db.setDayOverride('meso', 2, 0, ['squat']);
      final after = await loadWeeklyReview(db, await mesoOf(db), 2);
      expect(before.guidance.reason, contains('Bench press'));
      expect(after.guidance.reason, isNull);
      expect(after.sets, before.sets);
    },
  );

  test('noisy, missing and deload data do not trigger', () async {
    for (final db in [
      await block(squat: null),
      await block(squat: [8, 10, 8]),
      await block(squat: [10, 10, 8]),
      await block(bench: [30, 30, 30], squat: declining),
      await block(bench: [10, 0, 8], squat: [10, 0, 8]),
      await block(deloads: '2'),
      await block(deloads: '1'),
      await block(deloads: '0'),
    ]) {
      final result = await guidance(db);
      expect(result.reason, isNull);
      expect(result.changes, isEmpty);
    }
  });

  test('a single bad session does not trigger', () async {
    final db = await block(bench: [10, 10, 6], squat: [10, 10, 6]);
    await db.setSetting(weekEffortKey('meso', 2), WeekEffort.harder.stored);
    expect((await guidance(db)).reason, isNull);
  });

  test('effort feedback is optional, changeable and needs a decline', () async {
    final db = await block(squat: null);
    final key = weekEffortKey('meso', 2);
    expect((await guidance(db)).effort, isNull);
    await db.setSetting(key, WeekEffort.harder.stored);
    expect((await guidance(db)).reason, contains('harder than planned'));
    await db.setSetting(key, WeekEffort.asPlanned.stored);
    expect((await guidance(db)).reason, isNull);
    await db.setSetting(key, '');
    expect((await guidance(db)).effort, isNull);
  });

  test(
    'a planned next deload, a last week or a started week propose nothing',
    () async {
      final planned = await guidance(await block(deloads: '3'));
      expect(planned.note, 'Week 4 is already a planned deload.');
      expect(planned.changes, isEmpty);
      final last = await guidance(await block(numWeeks: 3));
      expect(last.changes, isEmpty);
      expect(last.note, isNotNull);
      final db = await block();
      await db.customStatement(
        "INSERT INTO session_logs (id, mesocycle_id, week_idx, day_idx) VALUES ('s3', 'meso', 3, 0)",
      );
      await logSet(db, 3, 'bench', 0, 8);
      expect((await guidance(db)).note, contains('already started'));
      expect((await guidance(db)).changes, isEmpty);
    },
  );

  test(
    'nothing changes until accepted, and undo restores it exactly',
    () async {
      final db = await block(deloads: '5');
      final before = await targets(db, 3);
      await guidance(db);
      expect(await targets(db, 3), before);
      await accept(db);
      expect((await mesoOf(db)).deloadWeeks.split(','), ['5', '3']);
      expect(await targets(db, 3), [
        [
          [8, 8],
          [3, 4],
        ],
        [
          [8, 8],
          [3, 4],
        ],
      ]);
      expect((await guidance(db)).accepted, isTrue);
      await undo(db);
      expect((await mesoOf(db)).deloadWeeks, '5');
      expect(await targets(db, 3), before);
      expect((await guidance(db)).accepted, isFalse);
      await expectLater(undo(db), refused('no deload to undo'));
    },
  );

  test('accept rejects a stale preview without writing', () async {
    final db = await block();
    final payload = deloadPayload('meso', 3, (await guidance(db)).changes);
    await db.upsertWeekTarget(
      mesoId: 'meso',
      weekIdx: 3,
      slotId: 'squat',
      reps: [6],
      rir: [2],
    );
    await expectLater(
      executeCommand(db, 'acceptDeload', payload),
      refused('has changed'),
    );
    expect((await mesoOf(db)).deloadWeeks, '');
    expect((await targets(db, 3)).first.first, [8, 8, 8, 8]);
  });

  test('undo refuses a started or edited week', () async {
    final started = await block();
    await accept(started);
    await started.customStatement(
      "INSERT INTO session_logs (id, mesocycle_id, week_idx, day_idx) VALUES ('s3', 'meso', 3, 0)",
    );
    await logSet(started, 3, 'bench', 0, 8);
    await expectLater(undo(started), refused('already started'));

    final edited = await block();
    await accept(edited);
    await edited.setDayOverride('meso', 3, 0, ['bench']);
    await expectLater(undo(edited), refused('has changed'));
  });

  test('undo follows the deload through week changes', () async {
    for (final (deleted, week) in [(0, 2), (5, 3)]) {
      final db = await block(deloads: '1,4');
      await db.toggleDeloadWeek('meso', 1);
      await accept(db);
      await db.deleteWeek('meso', deleted);
      await executeCommand(db, 'undoDeload', {
        'mesoId': 'meso',
        'weekIdx': week,
        'deletedWeeks': '1',
      });
      expect((await targets(db, week)).first.first, [8, 8, 8, 8]);
      expect((await mesoOf(db)).deloadWeeks, deleted == 0 ? '3' : '4');
    }
  });

  test('deleting an accepted deload week forgets it', () async {
    final db = await block();
    await accept(db);
    await db.deleteWeek('meso', 3);
    await db.setMesoNumWeeks('meso', 6);
    final shifted = await targets(db, 3);
    await expectLater(
      undo(db, deletedWeeks: '1'),
      refused('no deload to undo'),
    );
    expect(await targets(db, 3), shifted);
  });

  test(
    'decisions do not reach a week that took the place of another',
    () async {
      final db = await block();
      final payload = deloadPayload('meso', 3, (await guidance(db)).changes);
      await accept(db);
      await db.deleteWeek('meso', 0);
      await db.deleteWeek('meso', 1);
      await executeCommand(db, 'undoDeload', {
        'mesoId': 'meso',
        'weekIdx': 1,
        'deletedWeeks': '2',
      });
      for (final deletedWeeks in ['0', '1']) {
        for (final command in [
          'acceptDeload',
          'undoDeload',
          'saveWeeklyReview',
        ]) {
          await expectLater(
            executeCommand(db, command, {
              ...payload,
              'deletedWeeks': deletedWeeks,
            }),
            refused('This week has changed'),
            reason: command,
          );
        }
      }
      for (final command in [
        'acceptDeload',
        'undoDeload',
        'saveWeeklyReview',
      ]) {
        await expectLater(
          executeCommand(db, command, payload),
          refused('Update your app'),
          reason: command,
        );
      }
    },
  );

  testWidgets('review previews, accepts and undoes a deload', (tester) async {
    final db = await block();
    final meso = await mesoOf(db);
    await tester.binding.setSurfaceSize(const Size(393, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp(
          home: WeeklyReviewScreen(meso: meso, initialWeek: 2),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('4 → 2 sets · RIR 1/2/3/5 → 3/4'), findsNWidgets(2));
    await tester.tap(find.text('Harder'));
    await tester.pumpAndSettle();
    expect(await db.getSetting(weekEffortKey('meso', 2)), 'harder');
    await tester.tap(find.text('Harder'));
    await tester.pumpAndSettle();
    expect(await db.getSetting(weekEffortKey('meso', 2)), '');
    await tester.tap(find.text('Accept deload'));
    await tester.pumpAndSettle();
    expect((await mesoOf(db)).deloadWeeks, '3');
    await tester.tap(find.text('Undo deload'));
    await tester.pumpAndSettle();
    expect((await mesoOf(db)).deloadWeeks, '');
    expect(find.text('Accept deload'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
