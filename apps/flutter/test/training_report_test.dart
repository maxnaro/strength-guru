import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/weekly_review_screen.dart';
import 'package:strength_guru/services/block_records.dart';
import 'package:strength_guru/services/weekly_review.dart';
import 'package:strength_guru/theme/groups.dart';
import 'package:strength_guru_core/sync/protocol.dart';

final today = DateTime.now();
final blockStart = DateTime(today.year, today.month, today.day - 21);

typedef Volume = ({int planned, int completed});

void main() {
  late AppDatabase db;

  Future<void> addBlock(String id, DateTime start) => db
      .into(db.mesocycles)
      .insert(
        MesocyclesCompanion.insert(
          id: id,
          name: id,
          startDate: start,
          numWeeks: const Value(5),
          deloadWeeks: const Value('2'),
        ),
      );

  Future<void> addExercise(String id, String name, String group) async {
    await db
        .into(db.exercises)
        .insert(ExercisesCompanion.insert(id: id, name: name, group: group));
    await db
        .into(db.exerciseSlots)
        .insert(
          ExerciseSlotsCompanion.insert(
            id: id,
            mesocycleId: 'Block',
            exerciseId: id,
          ),
        );
  }

  Future<void> target(int week, String slot, List<int> reps, List<int> rir) =>
      db.upsertWeekTarget(
        mesoId: 'Block',
        weekIdx: week,
        slotId: slot,
        reps: reps,
        rir: rir,
      );

  Future<void> log(
    int week,
    int day,
    String exercise,
    int index,
    double? weight,
    int? reps,
    int? rir, {
    bool done = true,
    String block = 'Block',
  }) async {
    final session = await db.getOrCreateSessionLog(block, week, day);
    await db.upsertSetEntry(
      sessionId: session.id,
      exerciseId: exercise,
      slotId: exercise,
      setIndex: index,
      weight: weight,
      reps: reps,
      rir: rir,
      done: done,
    );
  }

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await addBlock('Block', blockStart);
    await addExercise('bench', 'Bench press', 'chest');
    await addExercise('row', 'Cable row', 'back');
    await addExercise('neck', 'Neck curl', 'neck');
    await addExercise('push', 'Push-up', 'chest');
    await db.setDayOverride('Block', -1, 0, ['bench', 'row']);
    await db.setDayOverride('Block', -1, 3, ['neck', 'push']);
    for (final week in [0, 1]) {
      await target(week, 'bench', [8, 8, 8], [2, 2, 2]);
      await target(week, 'row', [10, 10], [2, 2]);
      await target(week, 'push', [12, 12], [1, 1]);
    }
    await target(2, 'bench', [8, 8], [4, 4]);
    await target(2, 'row', [10], [4]);
    await target(2, 'push', [8], [4]);

    await log(0, 0, 'bench', 0, 100, 8, 2);
    await log(0, 0, 'bench', 1, 100, 8, null);
    await log(0, 0, 'bench', 2, 100, null, 1);
    await log(0, 0, 'row', 0, 60, 10, 2);
    await log(0, 0, 'row', 1, 60, 9, 1);
    await log(0, 3, 'neck', 0, 10, 15, 3);
    await log(0, 3, 'push', 0, null, 12, 1);
    await log(0, 3, 'push', 1, null, 10, 0);

    await log(1, 0, 'bench', 0, 102.5, 8, 2);
    await log(1, 0, 'bench', 1, 102.5, 8, 2);
    await log(1, 0, 'bench', 2, 102.5, 6, 0);
    await log(1, 0, 'bench', 3, 80, 12, null);
    await log(1, 0, 'row', 0, 65, 10, 2);
    await log(1, 0, 'row', 1, 65, 10, 2);
    await log(1, 5, 'row', 5, 50, 12, 3);
    await log(1, 5, 'row', 6, 200, 20, 0, done: false);

    await log(2, 0, 'bench', 0, 80, 8, 4);
    await log(2, 0, 'bench', 1, 80, 8, 4);
    await log(2, 0, 'row', 0, 50, 10, 4);
    await log(2, 3, 'neck', 0, 10, 12, null);
    await log(2, 3, 'push', 0, null, 8, 4);
  });
  tearDown(() => db.close());

  Future<Mesocycle> block() => (db.select(
    db.mesocycles,
  )..where((t) => t.id.equals('Block'))).getSingle();

  Future<List<WeeklyReview>> weeks() async {
    final meso = await block();
    return [
      for (var week = 0; week < 5; week++)
        await loadWeeklyReview(db, meso, week),
    ];
  }

  Map<MuscleGroup, Volume> volume(
    int chest,
    int back,
    int other,
    List<int> done,
  ) => {
    MuscleGroup.chest: (planned: chest, completed: done[0]),
    MuscleGroup.back: (planned: back, completed: done[1]),
    MuscleGroup.other: (planned: other, completed: done[2]),
  };

  test('planned and completed sets per muscle match the hand count', () async {
    final report = await weeks();
    expect(report[0].byGroup, volume(5, 2, 3, [5, 2, 1]));
    expect(report[1].byGroup, volume(5, 2, 3, [4, 3, 0]));
    expect(report[2].byGroup, volume(3, 1, 3, [3, 1, 1]));
    expect(report[3].byGroup, volume(6, 3, 3, [0, 0, 0]));
    expect(report[4].byGroup, volume(6, 3, 3, [0, 0, 0]));
    expect(report.map((w) => w.plannedSets), [10, 10, 7, 12, 12]);
    expect(report.map((w) => w.sets), [8, 7, 5, 0, 0]);
    expect(report.map((w) => w.sessions), [2, 2, 2, 0, 0]);
    expect(report.map((w) => w.scheduledDays), [2, 2, 2, 2, 2]);
    expect(report.map((w) => w.completedDays), [2, 1, 2, 0, 0]);
  });

  test('adherence leaves out sessions that are not due yet', () async {
    final report = await weeks();
    final meso = await block();
    expect(blockAdherence(meso, report, today), (
      scheduled: 10,
      completed: 5,
      due: 6,
    ));
    expect(blockAdherence(meso, report, blockStart), (
      scheduled: 10,
      completed: 5,
      due: 5,
    ));
    expect(
      blockAdherence(meso, report, blockStart.add(const Duration(days: 60))),
      (scheduled: 10, completed: 5, due: 10),
    );
  });

  test('a session is due the day after its weekday in a midweek block', () {
    final wednesday = DateTime(2025, 1, 8);
    expect(scheduledDate(wednesday, 0, 2), wednesday);
    expect(scheduledDate(wednesday, 0, 0), DateTime(2025, 1, 13));
    expect(scheduledDate(wednesday, 1, 3), DateTime(2025, 1, 16));
  });

  test('estimates and records follow the documented rules', () async {
    final report = await weeks();
    List<String?> best(TrendMetric metric, String id) => [
      for (final week in report.take(3))
        switch (metric.best(week, id)) {
          final set? => metric.value(set)!.toStringAsFixed(1),
          null => null,
        },
    ];
    expect(best(TrendMetric.estimate, 'bench'), ['126.7', '129.8', '101.3']);
    expect(best(TrendMetric.load, 'bench'), ['100.0', '102.5', '80.0']);
    expect(best(TrendMetric.reps, 'bench'), ['8.0', '12.0', '8.0']);
    expect(best(TrendMetric.estimate, 'row'), ['80.0', '86.7', '66.7']);
    expect(best(TrendMetric.estimate, 'neck'), ['15.0', null, '14.0']);
    expect(best(TrendMetric.estimate, 'push'), [null, null, null]);
    expect(best(TrendMetric.reps, 'push'), ['12.0', null, '8.0']);

    await addBlock('Older', DateTime(2024));
    await log(0, 0, 'bench', 0, 97.5, 10, 0, block: 'Older');
    final records = await blockRecords(db, 'bench', TrendMetric.estimate);
    expect(records.map((r) => r.block.id), ['Block', 'Older']);
    expect(records.map((r) => r.score.toStringAsFixed(1)), ['129.8', '130.0']);
  });

  test('mathematically equal estimates share the record', () async {
    await addExercise('press', 'Press', 'shoulders');
    await addBlock('Older', DateTime(2024));
    await log(0, 0, 'press', 0, 100, 3, 0);
    await log(0, 0, 'press', 0, 82.5, 10, 0, block: 'Older');
    final records = await blockRecords(db, 'press', TrendMetric.estimate);
    expect(records.map((r) => r.score), [110, 110]);
  });

  test(
    'totals follow edits, cleared sets, replays and deload toggles',
    () async {
      Future<WeeklyReview> first() async =>
          loadWeeklyReview(db, await block(), 0);
      int chestReps(WeeklyReview week) => week
          .completedByGroup[MuscleGroup.chest]!
          .fold(0, (sum, set) => sum + (set.reps ?? 0));

      expect(chestReps(await first()), 38);
      await log(0, 0, 'bench', 0, 100, 11, 2);
      expect(chestReps(await first()), 41);
      expect((await first()).sets, 8);

      await log(0, 0, 'bench', 0, 100, 11, 2, done: false);
      expect((await first()).sets, 7);
      expect((await first()).byGroup[MuscleGroup.chest]!.completed, 4);

      final session = await db.getOrCreateSessionLog('Block', 0, 0);
      final offlineSet = <String, dynamic>{
        'sessionId': session.id,
        'exerciseId': 'bench',
        'slotId': 'bench',
        'setIndex': 0,
        'weight': 100,
        'reps': 8,
        'rir': 2,
        'done': true,
      };
      await executeCommand(db, 'upsertSetEntry', offlineSet);
      await executeCommand(db, 'upsertSetEntry', offlineSet);
      expect((await first()).sets, 8);
      expect(chestReps(await first()), 38);

      final before = (await weeks())
          .map((w) => (w.sets, w.plannedSets))
          .toList();
      await db.toggleDeloadWeek('Block', 2);
      expect((await block()).deloadWeeks, '');
      expect((await weeks()).map((w) => (w.sets, w.plannedSets)), before);
      await db.toggleDeloadWeek('Block', 2);
      expect((await weeks()).map((w) => (w.sets, w.plannedSets)), before);
    },
  );

  Future<void> show(WidgetTester tester, Widget screen) async {
    await tester.binding.setSurfaceSize(const Size(875, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp(home: screen),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }

  testWidgets('plan report shows the hand-computed figures', (tester) async {
    await show(tester, BlockReportScreen(meso: await block()));
    expect(find.text('5 of 10'), findsOneWidget);
    expect(find.text('83%'), findsOneWidget);
    expect(
      find.textContaining('5 completed of 6 sessions due so far'),
      findsOneWidget,
    );
    expect(find.text('Working sets · 20 total'), findsOneWidget);
    expect(find.text('8.9 / 9.2'), findsOneWidget);
    expect(find.text('2.1 / 2.4'), findsOneWidget);
    expect(
      find.textContaining(
        'Of 20 completed sets, 1 has no reps and 3 have no RIR.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Bench press'));
    await tester.pumpAndSettle();
    expect(find.text('126.7 kg'), findsOneWidget);
    expect(find.text('129.8 kg'), findsOneWidget);
    expect(find.text('101.3 kg'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Counting rules'));
    await tester.pumpAndSettle();
    for (final rule in [
      'Sessions',
      'Adherence',
      'Working sets',
      'Reps and RIR',
      'Estimated 1RM, load and reps',
      'Records across plans',
    ]) {
      expect(find.text(rule), findsWidgets);
    }
    await close(tester);
  });

  testWidgets('open plan report follows later set changes', (tester) async {
    await show(tester, BlockReportScreen(meso: await block()));
    await log(1, 3, 'push', 0, null, 9, 1);
    await tester.pumpAndSettle();
    expect(find.text('Working sets · 21 total'), findsOneWidget);
    expect(find.text('6 of 10'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
    await close(tester);
  });

  testWidgets('weekly review shows the week totals and their rules', (
    tester,
  ) async {
    await show(tester, WeeklyReviewScreen(meso: await block(), initialWeek: 1));
    expect(find.text('7 of 10'), findsOneWidget);
    expect(find.text('3'), findsWidgets);
    expect(find.text('4 / 5'), findsOneWidget);
    expect(find.text('3 / 2'), findsOneWidget);
    expect(find.text('0 / 3'), findsOneWidget);
    await tester.tap(find.text('Counting rules'));
    await tester.pumpAndSettle();
    for (final rule in ['Planned sets', 'Remaining', 'Training signals']) {
      expect(find.text(rule), findsWidgets);
    }
    await close(tester);
  });
}
