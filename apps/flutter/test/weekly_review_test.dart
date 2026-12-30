import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/weekly_review_screen.dart';
import 'package:strength_guru/services/block_records.dart';
import 'package:strength_guru/services/fatigue_guidance.dart';
import 'package:strength_guru/services/weekly_review.dart';
import 'package:strength_guru/theme/groups.dart';
import 'package:strength_guru/theme/tokens.dart';
import 'package:strength_guru/widgets/weekly_volume_bars.dart';
import 'package:strength_guru_core/sync/deload.dart';
import 'package:strength_guru_core/sync/protocol.dart';

const current = WeekTarget(
  mesocycleId: 'meso',
  weekIdx: 2,
  slotId: 'slot',
  reps: [8, 8],
  rir: [2, 2],
);
const next = WeekTarget(
  mesocycleId: 'meso',
  weekIdx: 3,
  slotId: 'slot',
  reps: [9, 9],
  rir: [2, 2],
);

List<ReviewSet> exposure(
  int week,
  int reps,
  int? rir, {
  double weight = 100,
  int day = 0,
  List<int> indexes = const [0, 1],
}) => [
  for (final index in indexes)
    (week: week, day: day, weight: weight, reps: reps, rir: rir, index: index),
];

ReviewRecommendation? score(
  List<ReviewSet> sets, {
  Set<int> deloads = const {},
  WeekTarget? nextTarget = next,
  Set<int> scheduledDays = const {0},
  WeekTarget currentTarget = current,
}) => reviewExercise(
  slotId: 'slot',
  name: 'Bench press',
  group: MuscleGroup.chest,
  week: 2,
  scheduledDays: scheduledDays,
  sets: sets,
  deloads: deloads,
  current: currentTarget,
  next: nextTarget,
);

void main() {
  test('fatigue combines declining performance with hard missed targets', () {
    final sets = [...exposure(1, 8, 2), ...exposure(2, 6, 1)];
    expect(score(sets)?.signal, ReviewSignal.fatigue);
    expect(score(sets)?.rir, [3, 3]);
    expect(score([...exposure(1, 8, 2), ...exposure(2, 6, null)]), isNull);
  });

  test('plateau needs three consecutive comparable training weeks', () {
    final sets = [
      ...exposure(0, 8, 2),
      ...exposure(1, 8, 2),
      ...exposure(2, 8, 2),
    ];
    expect(score(sets)?.signal, ReviewSignal.plateau);
    expect(score(sets)?.reps, [8, 8]);
    expect(score(sets, deloads: {1}), isNull);
    expect(score(sets, deloads: {3})?.target, isNull);
  });

  test('falling RIR at the same load and reps counts as a decline', () {
    final sets = [
      ...exposure(0, 8, 3),
      ...exposure(1, 8, 2),
      ...exposure(2, 8, 1),
    ];
    expect(declinedTwice(sets, 2, {}), isTrue);
    expect(score(sets), isNull);
  });

  test('a compared set without RIR falls back to reps alone', () {
    final sets = [
      ...exposure(0, 8, 3),
      ...exposure(1, 8, 2),
      exposure(2, 8, 1).first,
      exposure(2, 8, null).last,
    ];
    expect(declinedTwice(sets, 2, {}), isFalse);
    expect(score(sets)?.signal, ReviewSignal.plateau);
  });

  test('missing RIR outside the compared weeks is irrelevant', () {
    final sets = [
      ...exposure(0, 8, null),
      ...exposure(1, 7, 5),
      ...exposure(2, 7, 0),
    ];
    expect(score(sets)?.signal, ReviewSignal.fatigue);
  });

  test('surplus RIR at target reps progresses the following week', () {
    expect(score(exposure(2, 8, 3))?.signal, ReviewSignal.progression);
    expect(score(exposure(2, 8, 3))?.reps, [10, 10]);
    expect(score(exposure(2, 8, 2)), isNull);
  });

  test('only recommendations with paired set targets can be edited', () {
    final sets = exposure(2, 8, 3);
    expect(score(sets)?.canEdit, isTrue);
    expect(score(sets, nextTarget: null)?.canEdit, isFalse);

    final legacy = score(sets, nextTarget: next.copyWith(rir: [2]));
    expect(legacy?.target, isNotNull);
    expect(legacy?.reps, [10, 10]);
    expect(legacy?.rir, [2]);
    expect(legacy?.canEdit, isFalse);
  });

  test('extra sets are neither missed targets nor a bar to progression', () {
    final extra = exposure(2, 5, 0, indexes: [2, 3]);
    expect(
      score([...exposure(1, 12, 2), ...exposure(2, 8, 3), ...extra])?.signal,
      ReviewSignal.progression,
    );
    expect(
      score([...exposure(1, 12, 2), ...exposure(2, 8, 2), ...extra]),
      isNull,
    );
  });

  test('progression waits for every scheduled day', () {
    final monday = exposure(2, 8, 3);
    expect(score(monday, scheduledDays: {0, 3}), isNull);
    expect(
      score(
        [...monday, ...exposure(2, 8, 3, day: 3)],
        scheduledDays: {0, 3},
      )?.signal,
      ReviewSignal.progression,
    );
  });

  test('a fall of exactly 3% is not fatigue', () {
    ReviewSignal? fall(int reps, double before, double after) => score([
      ...exposure(1, reps, 0, weight: before),
      ...exposure(2, reps, 0, weight: after),
    ], currentTarget: current.copyWith(reps: [13, 13]))?.signal;
    for (var reps = 1; reps <= 12; reps++) {
      expect(fall(reps, 100, 97), isNull);
      expect(fall(reps, 50, 48.5), isNull);
    }
    expect(fall(8, 100, 96.5), ReviewSignal.fatigue);
  });

  test('progression never lowers a rep target', () {
    final target = next.copyWith(reps: [100, 99, 9], rir: [2, 2, 2]);
    expect(score(exposure(2, 8, 3), nextTarget: target)?.reps, [100, 99, 10]);
  });

  Future<AppDatabase> reportDatabase() async {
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
    await db
        .into(db.exercises)
        .insert(
          ExercisesCompanion.insert(
            id: 'exercise',
            name: 'Bench press',
            group: 'chest',
          ),
        );
    await db
        .into(db.exerciseSlots)
        .insert(
          ExerciseSlotsCompanion.insert(
            id: 'slot',
            mesocycleId: 'meso',
            exerciseId: 'exercise',
          ),
        );
    for (final day in [0, 1]) {
      await db
          .into(db.dayOverrides)
          .insert(
            DayOverridesCompanion.insert(
              mesocycleId: 'meso',
              weekIdx: -1,
              dayIdx: day,
              exerciseIdsCsv: 'slot',
            ),
          );
    }
    await db.upsertWeekTarget(
      mesoId: 'meso',
      weekIdx: 2,
      slotId: 'slot',
      reps: [8, 6],
      rir: [2, 1],
    );
    await db.customStatement(
      "INSERT INTO session_logs (id, mesocycle_id, week_idx, day_idx) VALUES ('session', 'meso', 2, 0), ('extra','meso',2,3)",
    );
    await db.customStatement(
      'INSERT INTO set_entries (id, session_id, exercise_id, set_index, reps, weight, done) '
      "VALUES ('first', 'session', 'exercise', 0, 6, 75, 1), ('second','session','exercise',1,10,50,1), ('draft','session','exercise',2,10,90,0), ('rest','extra','exercise',0,12,NULL,1)",
    );

    return db;
  }

  test(
    'block records keep tied bests and exclude drafts and missing loads',
    () async {
      final db = await reportDatabase();
      await db
          .into(db.mesocycles)
          .insert(
            MesocyclesCompanion.insert(
              id: 'older',
              name: 'Training',
              startDate: DateTime(2024),
            ),
          );
      await db.customStatement(
        "INSERT INTO session_logs (id, mesocycle_id, week_idx, day_idx) VALUES ('prior', 'older', 0, 0)",
      );
      await db.customStatement(
        "INSERT INTO set_entries (id, session_id, exercise_id, set_index, reps, weight, done) VALUES ('old', 'prior', 'exercise', 0, 15, 60, 1)",
      );
      final records = await blockRecords(db, 'exercise', TrendMetric.estimate);
      expect(records.map((r) => r.block.id), ['meso', 'older']);
      expect(records.map((r) => r.score), [90, 90]);
      expect(
        (await blockRecords(
          db,
          'exercise',
          TrendMetric.reps,
        )).map((r) => r.score),
        [12, 15],
      );
      expect(await blockRecords(db, 'other', TrendMetric.load), isEmpty);
    },
  );

  testWidgets('weekly volume opens completed and planned source sets', (
    tester,
  ) async {
    final db = await reportDatabase();
    final meso = await db.select(db.mesocycles).getSingle();
    final review = await loadWeeklyReview(db, meso, 2);
    expect(review.weekState, isNull);
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: WeeklyVolumeBars(review: review)),
      ),
    );
    await tester.tap(find.text('3 / 4'));
    await tester.pumpAndSettle();
    expect(find.text('Chest sets'), findsOneWidget);
    expect(find.text('Completed (3)'), findsOneWidget);
    expect(find.text('Planned (4)'), findsOneWidget);
    expect(find.text('Bench press'), findsNWidgets(2));
    expect(find.text('Day 4'), findsOneWidget);
    expect(find.bySemanticsLabel('Set 1, 75 kg, 6 reps'), findsOneWidget);
    expect(find.bySemanticsLabel('Set 1, 12 reps'), findsOneWidget);
    expect(find.text('90'), findsNothing);
    await tester.tap(find.text('Planned (4)'));
    await tester.pumpAndSettle();
    expect(find.text('Day 4'), findsNothing);
    expect(find.text('Day 2'), findsOneWidget);
    expect(find.bySemanticsLabel('Set 2, 6 reps, 1 RIR'), findsNWidgets(2));
    expect(find.text('kg'), findsNothing);
    expect(find.textContaining('90 kg'), findsNothing);
  });

  test(
    'deload overrides and edits keep source lists and totals in sync',
    () async {
      final db = await reportDatabase();
      await db.customStatement("UPDATE mesocycles SET deload_weeks = '2'");
      final meso = await db.select(db.mesocycles).getSingle();
      await db.customStatement(
        "INSERT INTO day_overrides (mesocycle_id, week_idx, day_idx, exercise_ids_csv) VALUES ('meso', 2, 1, '')",
      );
      await db.customStatement(
        "UPDATE set_entries SET done = 0 WHERE id = 'first'",
      );
      await db.customStatement(
        "UPDATE set_entries SET reps = 11 WHERE id = 'second'",
      );
      final review = await loadWeeklyReview(db, meso, 2);
      expect(review.byGroup[MuscleGroup.chest], (planned: 2, completed: 2));
      expect(review.plannedByGroup[MuscleGroup.chest]!.map((s) => s.day), [
        0,
        0,
      ]);
      expect(
        review.completedByGroup[MuscleGroup.chest]!.map((s) => s.reps),
        unorderedEquals([11, 12]),
      );
      expect(review.recommendations, isEmpty);
    },
  );

  test('a rating from another device refreshes the open review', () async {
    final db = await reportDatabase();
    final container = ProviderContainer(
      overrides: [dbProvider.overrideWithValue(db)],
    );
    addTearDown(db.close);
    addTearDown(container.dispose);
    final meso = await db.select(db.mesocycles).getSingle();
    final shown = weeklyReviewProvider((meso, 2));
    final open = container.listen(shown, (_, _) {});
    final before = await container.read(shown.future);
    await pumpEventQueue();

    await db.setSetting(weekEffortKey(meso.id, 2), 'harder');
    await pumpEventQueue();
    await container.read(shown.future);
    final after = open.read().requireValue;
    expect(after.guidance.effort, WeekEffort.harder);
    expect(after.weekState, isNot(before.weekState));
  });

  testWidgets('a refused rating is reported after leaving the review', (
    tester,
  ) async {
    final db = await reportDatabase();
    final meso = await db.select(db.mesocycles).getSingle();
    final reply = Completer<void>();
    db.mutationDispatcher = (type, payload) => reply.future;
    final open = ValueNotifier(true);
    addTearDown(open.dispose);
    await tester.binding.setSurfaceSize(const Size(400, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: open,
              builder: (_, isOpen, _) => isOpen
                  ? WeeklyReviewScreen(meso: meso, initialWeek: 2)
                  : const SizedBox(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Harder'));
    await tester.pump();
    open.value = false;
    await tester.pump();
    reply.completeError(
      const ProtocolException('refused', 'This week has changed.', 409),
    );
    await tester.pump(const Duration(seconds: 1));
    final reports = find.text('This week has changed.').evaluate().length;
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    expect(reports, 1);
  });

  testWidgets(
    'report pairs the exercise list on desktop and opens it on mobile',
    (tester) async {
      final db = await reportDatabase();
      final meso = await db.select(db.mesocycles).getSingle();
      await tester.binding.setSurfaceSize(const Size(875, 852));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [dbProvider.overrideWithValue(db)],
          child: MaterialApp(home: BlockReportScreen(meso: meso)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('8.0 / 7.0'), findsOneWidget);
      expect(find.text('— / —'), findsOneWidget);
      await tester.tap(find.text('Bench press'));
      await tester.pumpAndSettle();
      expect(find.text('90 kg'), findsOneWidget);
      await tester.tap(find.text('Reps'));
      await tester.pumpAndSettle();
      expect(find.text('Most reps'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.binding.setSurfaceSize(const Size(393, 852));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Exercise trends'),
        200,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 5,
      );
      await tester.tap(find.text('Exercise trends'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bench press'));
      await tester.pumpAndSettle();
      expect(find.text('90 kg'), findsOneWidget);
    },
  );

  test(
    'report counts unique scheduled days and matches targets to completed sets',
    () async {
      final db = await reportDatabase();
      final meso = await db.select(db.mesocycles).getSingle();
      final summary = await loadWeeklyReview(db, meso, 2);
      expect(summary.scheduledDays, 2);
      expect(summary.completedDays, 1);
      expect(summary.loggedSets, hasLength(3));
      final second = summary.loggedSets.firstWhere(
        (s) => s.entry.id == 'second',
      );
      expect(second.targetReps, 6);
      expect(second.targetRir, 1);
      expect(second.entry.rir, isNull);
      final best = TrendMetric.estimate.best(summary, 'exercise')!;
      expect(TrendMetric.estimate.value(best), 90);
      expect(TrendMetric.reps.best(summary, 'exercise')!.reps, 12);
      expect(TrendMetric.load.best(summary, 'exercise')!.weight, 75);
    },
  );

  test(
    'accept applies next-week targets and persists a decision atomically',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db
          .into(db.mesocycles)
          .insert(
            MesocyclesCompanion.insert(
              id: 'meso',
              name: 'Training',
              startDate: DateTime(2025, 1, 1),
            ),
          );
      await db
          .into(db.exercises)
          .insert(
            ExercisesCompanion.insert(
              id: 'exercise',
              name: 'Bench press',
              group: 'chest',
            ),
          );
      await db
          .into(db.exerciseSlots)
          .insert(
            ExerciseSlotsCompanion.insert(
              id: 'slot',
              mesocycleId: 'meso',
              exerciseId: 'exercise',
            ),
          );
      await db
          .into(db.dayOverrides)
          .insert(
            DayOverridesCompanion.insert(
              mesocycleId: 'meso',
              weekIdx: 3,
              dayIdx: 0,
              exerciseIdsCsv: 'slot',
            ),
          );
      await db.upsertWeekTarget(
        mesoId: 'meso',
        weekIdx: 3,
        slotId: 'slot',
        reps: next.reps,
        rir: next.rir,
      );
      await db
          .into(db.dayOverrides)
          .insert(
            DayOverridesCompanion.insert(
              mesocycleId: 'meso',
              weekIdx: -1,
              dayIdx: 0,
              exerciseIdsCsv: 'slot',
            ),
          );
      await db.customStatement(
        "INSERT INTO session_logs (id, mesocycle_id, week_idx, day_idx) VALUES ('session', 'meso', 2, 0)",
      );
      await db.customStatement(
        'INSERT INTO set_entries (id, session_id, exercise_id, set_index, reps, done) '
        "VALUES ('set', 'session', 'exercise', 0, 8, 1), ('draft', 'session', 'exercise', 1, 8, 0)",
      );
      final meso = await db.select(db.mesocycles).getSingle();
      final summary = await loadWeeklyReview(db, meso, 2);
      expect(summary.sets, 1);
      expect(summary.plannedSets, 3);
      expect(summary.sessions, 1);
      expect(summary.byGroup, {MuscleGroup.chest: (planned: 3, completed: 1)});
      final payload = <String, dynamic>{
        'mesoId': 'meso',
        'weekIdx': 2,
        'slotId': 'slot',
        'decision': 'Accepted',
        'expectedReps': '9,9',
        'expectedRir': '2,2',
        'reps': [8, 8],
        'rir': [2, 2],
      };
      await expectLater(
        executeCommand(db, 'saveWeeklyReview', {
          ...payload,
          'expectedReps': '10,10',
        }),
        throwsA(isA<ProtocolException>()),
      );
      final key = reviewFeedbackKey('meso', 2, 'slot');
      expect(await db.getSetting(key), isNull);
      expect((await db.getWeekTarget('meso', 3, 'slot'))?.reps, [9, 9]);
      await executeCommand(db, 'saveWeeklyReview', payload);
      await executeCommand(db, 'saveWeeklyReview', payload);
      expect(await db.getSetting(key), 'Accepted');
      expect((await db.getWeekTarget('meso', 3, 'slot'))?.reps, [8, 8]);
    },
  );

  group('week selection', () {
    const midFade = Duration(milliseconds: 60);

    Finder cell(int week) => find.byWidgetPredicate(
      (widget) =>
          widget is Semantics && widget.properties.label == 'Week $week',
    );

    T inCell<T extends Widget>(WidgetTester tester, int week) => tester
        .widget<T>(find.descendant(of: cell(week), matching: find.byType(T)));

    SGPalette palette(WidgetTester tester) => pal(tester.element(cell(1)));

    ({Color? fill, Color? label}) colors(WidgetTester tester, int week) => (
      fill: inCell<Material>(tester, week).color,
      label: inCell<Text>(tester, week).style?.color,
    );

    ({Color? fill, Color? label}) faded(SGPalette p, double selection) => (
      fill: Color.lerp(p.text.withValues(alpha: 0), p.text, selection),
      label: Color.lerp(p.textDim, p.bg, selection),
    );

    Future<void> load(WidgetTester tester) async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(Duration.zero);
      }
      expect(find.byType(LinearProgressIndicator), findsNothing);
    }

    void choose(WidgetTester tester, int week) =>
        inCell<InkWell>(tester, week).onTap!();

    Future<void> show(
      WidgetTester tester,
      AppDatabase db,
      Mesocycle meso, {
      Brightness brightness = Brightness.dark,
      bool reduced = false,
    }) => tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: buildTheme(brightness),
          themeAnimationDuration: Duration.zero,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
            child: child!,
          ),
          home: WeeklyReviewScreen(meso: meso, initialWeek: 2),
        ),
      ),
    );

    Future<void> onScreen(
      WidgetTester tester,
      Future<void> Function(AppDatabase db, Mesocycle meso) body, {
      bool reduced = false,
    }) async {
      final db = await reportDatabase();
      final meso = await db.select(db.mesocycles).getSingle();
      await tester.binding.setSurfaceSize(const Size(393, 852));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await show(tester, db, meso, reduced: reduced);
      try {
        await body(db, meso);
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.pump(Duration.zero);
      }
    }

    void expectResting(WidgetTester tester, {required int selected}) {
      final p = palette(tester);
      for (final week in [1, 2, 3]) {
        expect(colors(tester, week), faded(p, week == selected ? 1 : 0));
      }
    }

    testWidgets(
      'rests without fading on first build and theme change',
      (tester) => onScreen(tester, (db, meso) async {
        expectResting(tester, selected: 3);
        await load(tester);
        await tester.pump(midFade);
        expectResting(tester, selected: 3);
        await tester.pumpAndSettle();
        final dark = palette(tester);
        await show(tester, db, meso, brightness: Brightness.light);
        expect(palette(tester).text, isNot(dark.text));
        expectResting(tester, selected: 3);
        await tester.pump(midFade);
        expectResting(tester, selected: 3);
      }),
    );

    testWidgets(
      'fades only the old and new cells',
      (tester) => onScreen(tester, (db, meso) async {
        await load(tester);
        await tester.pumpAndSettle();
        final p = palette(tester);
        choose(tester, 2);
        await load(tester);
        expect(colors(tester, 3), faded(p, 1));
        expect(colors(tester, 2), faded(p, 0));
        final title = tester.widget(find.text('Weekly volume'));
        await tester.pump(midFade);
        final progress = Curves.easeOutCubic.transform(.4);
        expect(colors(tester, 3), faded(p, 1 - progress));
        expect(colors(tester, 2), faded(p, progress));
        expect(colors(tester, 1), faded(p, 0));
        expect(tester.widget(find.text('Weekly volume')), same(title));
        await tester.pumpAndSettle();
        expectResting(tester, selected: 2);
        expect(tester.binding.hasScheduledFrame, isFalse);
      }),
    );

    testWidgets(
      'reduced motion changes at once',
      (tester) => onScreen(tester, reduced: true, (db, meso) async {
        await load(tester);
        choose(tester, 2);
        await tester.pump();
        expectResting(tester, selected: 2);
        await load(tester);
        expect(tester.binding.hasScheduledFrame, isFalse);
      }),
    );

    testWidgets(
      'turning on reduced motion finishes a fade',
      (tester) => onScreen(tester, (db, meso) async {
        await load(tester);
        choose(tester, 2);
        await load(tester);
        await tester.pump(midFade);
        await show(tester, db, meso, reduced: true);
        expectResting(tester, selected: 2);
        await tester.pump();
        expect(tester.binding.hasScheduledFrame, isFalse);
      }),
    );
  });
}
