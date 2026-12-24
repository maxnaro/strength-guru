import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/models/meso_import_data.dart';
import 'package:strength_guru/models/workout_route.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/log_screen.dart';
import 'package:strength_guru/services/guidance_dismissal.dart';
import 'package:strength_guru/theme/app_shell.dart';
import 'package:strength_guru/theme/sg_celebration.dart';
import 'package:strength_guru/theme/sg_motion.dart';
import 'package:strength_guru/widgets/brand_mark.dart';
import 'package:strength_guru/widgets/set_row_done.dart';

Future<DayKey> seedWorkout(AppDatabase db) async {
  final plan = await db.importMesoFromPlan(
    MesoImportData(
      name: 'Training',
      numWeeks: 2,
      days: [
        ImportDay(
          dayIdx: 0,
          label: 'Upper body',
          exercises: [
            for (final name in ['DB press', 'DB row'])
              ImportExercise(
                name: name,
                muscleGroup: name == 'DB press' ? 'chest' : 'back',
                weekTargets: [
                  for (var week = 0; week < 2; week++)
                    ImportWeekTarget(
                      weekIdx: week,
                      reps: const [11, 10],
                      rir: const [2, 2],
                    ),
                ],
              ),
          ],
        ),
      ],
    ),
  );
  final previous = await db.getOrCreateSessionLog(plan.id, 0, 0);
  final day = await db.getDayOverride(plan.id, 0, 0);
  final press = (await db.getSlotsByIds([
    day!.exerciseIdsCsv.split(',').first,
  ])).single;
  await db.upsertSetEntry(
    sessionId: previous.id,
    exerciseId: press.exerciseId,
    slotId: press.id,
    setIndex: 0,
    weight: 32,
    reps: 10,
    rir: 3,
    done: true,
  );
  return DayKey(plan.id, 1, 0);
}

Future<WorkoutRoute Function()> pumpLogger(
  WidgetTester tester,
  AppDatabase db,
  DayKey day,
) async {
  var route = WorkoutRoute(WorkoutRoute.session(day));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [dbProvider.overrideWithValue(db)],
      child: AppShell(
        home: StatefulBuilder(
          builder: (context, setState) => LogScreen(
            route: route,
            onNavigate: (uri, {replace = false}) {
              setState(() => route = WorkoutRoute(uri));
            },
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return () => route;
}

Future<void> logSets(
  AppDatabase db,
  DayKey day,
  int count, {
  bool fromLast = false,
}) async {
  final session = await db.getOrCreateSessionLog(
    day.mesoId,
    day.weekIdx,
    day.dayIdx,
  );
  final plan = await db.getDayOverride(day.mesoId, day.weekIdx, day.dayIdx);
  final ids = plan!.exerciseIdsCsv.split(',');
  final slots = {for (final slot in await db.getSlotsByIds(ids)) slot.id: slot};
  final sets = [
    for (final id in ids)
      for (var set = 0; set < 2; set++) (slots[id]!, set),
  ];
  for (final (slot, set) in (fromLast ? sets.reversed : sets).take(count)) {
    await db.upsertSetEntry(
      sessionId: session.id,
      exerciseId: slot.exerciseId,
      slotId: slot.id,
      setIndex: set,
      weight: 30,
      reps: 10,
      rir: 2,
      done: true,
    );
  }
}

Finder field(String label) => find.byKey(ValueKey(label));

String value(WidgetTester tester, String label) =>
    tester.widget<TextField>(field(label)).controller!.text;

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> disposeLogger(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('dismissing guidance and logging leave the week target alone', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(393, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final day = await seedWorkout(db);
    Future<String> targets() async =>
        '${await db.getWeekTargets(day.mesoId, day.weekIdx)}';
    final planned = await targets();
    var dismissed = <String>[];
    var route = WorkoutRoute(WorkoutRoute.session(day));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(db),
          guidanceDismissalStoreProvider.overrideWithValue(
            GuidanceDismissalStore(
              readValue: () async => dismissed,
              writeValue: (value) async => dismissed = value,
            ),
          ),
        ],
        child: AppShell(
          home: StatefulBuilder(
            builder: (context, setState) => LogScreen(
              route: route,
              onNavigate: (uri, {replace = false}) {
                setState(() => route = WorkoutRoute(uri));
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String text) async {
      await tester.ensureVisible(find.text(text));
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    await tap('Dismiss');
    expect(dismissed.single, startsWith('${day.mesoId}:1:0:'));
    expect(await targets(), planned);
    await tap('DB row');
    await tap('DB press');
    expect(find.text('Show suggestion'), findsOneWidget);
    await tap('Log set 1');
    expect(await targets(), planned);
    await tap('Skip');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('the first set of a workout keeps the workout on screen', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(393, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final day = await seedWorkout(db);
    await pumpLogger(tester, db, day);

    await tester.enterText(field('kg per hand'), '30');
    await tester.tap(find.bySemanticsLabel('Log set 1'));
    var loadingFrames = 0;
    for (var frame = 0; frame < 60; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      loadingFrames += find.byType(LoadingMark).evaluate().length;
    }
    final savedRows = find.byType(SetRowDone).evaluate().length;
    await disposeLogger(tester);
    expect(savedRows, 1);
    expect(loadingFrames, 0);
  });

  testWidgets('switching exercises restores the draft and cancelling an edit '
      'preserves the logged set and target', (tester) async {
    await tester.binding.setSurfaceSize(const Size(393, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final day = await seedWorkout(db);
    await pumpLogger(tester, db, day);
    Future<void> tap(Finder finder) => tapVisible(tester, finder);

    final target = find.text('32 kg per hand × 11 · 2 RIR');
    expect(target, findsOneWidget);
    await tester.enterText(field('kg per hand'), '27.5');
    await tester.enterText(field('Reps'), '9');
    await tester.enterText(field('RIR'), '1');
    await tester.pumpAndSettle();
    await tap(find.text('DB row'));
    expect(value(tester, 'kg per hand'), isEmpty);
    expect(find.text('Draft · 27.5 kg/hand · 9 reps · 1 RIR'), findsOneWidget);
    await tap(find.text('DB press'));
    expect(find.text('DRAFT RESTORED'), findsOneWidget);
    expect(value(tester, 'kg per hand'), '27.5');
    expect(value(tester, 'Reps'), '9');
    expect(value(tester, 'RIR'), '1');
    expect(target, findsOneWidget);

    await tap(find.text('Log set 1'));
    expect(find.text('REST TIMER'), findsOneWidget);
    final completed = find.byType(SetRowDone);
    final saved = tester.widget<SetRowDone>(completed).entry;
    expect((saved.weight, saved.reps, saved.rir), (27.5, 9, 1));
    expect(saved.done, isTrue);
    await tap(completed);
    expect(target, findsOneWidget);
    await tester.enterText(field('Reps'), '7');
    await tester.pumpAndSettle();
    await tap(find.text('DB row'));
    expect(find.text('Unsaved edit · 27.5 kg/hand · 7 reps · 1 RIR'), findsOne);
    await tap(find.text('DB press'));
    expect(find.text('Edit set 1'), findsOneWidget);
    expect(find.text('DRAFT RESTORED'), findsOneWidget);
    expect(value(tester, 'Reps'), '7');
    expect(find.text('SAVED'), findsOneWidget);
    expect(find.text('27.5 kg per hand × 9 · 1 RIR'), findsOneWidget);
    expect(target, findsOneWidget);
    await tap(find.text('Cancel'));
    expect(tester.widget<SetRowDone>(completed).entry, saved);
    await tap(find.text('DB row'));
    expect(find.textContaining('Unsaved edit'), findsNothing);
    await tap(find.text('DB press'));
    expect(find.text('Log set 2'), findsOneWidget);
    await tap(completed);
    expect(find.text('DRAFT RESTORED'), findsNothing);
    expect(value(tester, 'Reps'), '9');
    await tap(find.text('Cancel'));
    final session = await db.getSessionLog(day.mesoId, day.weekIdx, day.dayIdx);
    expect(await db.getSetsForSession(session!.id), [saved]);
    await tap(find.text('Skip'));
    expect(find.text('REST TIMER'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('saving or deleting a set discards its unfinished edit', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(393, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final day = await seedWorkout(db);
    await pumpLogger(tester, db, day);
    Future<void> tap(Finder finder) => tapVisible(tester, finder);

    await tester.enterText(field('kg per hand'), '30');
    await tester.pumpAndSettle();
    await tap(find.text('Log set 1'));
    await tap(find.byType(SetRowDone));
    await tester.enterText(field('Reps'), '7');
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 450)),
    );
    await tap(find.text('Save changes'));
    await tap(find.byType(SetRowDone));
    expect(find.text('DRAFT RESTORED'), findsNothing);
    expect(value(tester, 'Reps'), '7');

    await tester.enterText(field('Reps'), '5');
    await tester.pumpAndSettle();
    await tap(find.text('DB row'));
    await tap(find.text('DB press'));
    await tap(find.text('Cancel'));
    await tap(find.byType(SetRowDone));
    await tester.enterText(field('Reps'), '4');
    await tester.pumpAndSettle();
    await tap(find.text('DB row'));
    await tap(find.text('DB press'));
    await tap(find.text('DB row'));
    expect(find.textContaining('Unsaved edit'), findsOneWidget);
    await tap(find.text('DB press'));
    expect(value(tester, 'Reps'), '4');
    await disposeLogger(tester);
  });

  testWidgets('deleting an edited set discards its draft', (tester) async {
    await tester.binding.setSurfaceSize(const Size(393, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final day = await seedWorkout(db);
    await pumpLogger(tester, db, day);
    Future<void> tap(Finder finder) => tapVisible(tester, finder);
    Future<void> openSet(int index) async {
      await tap(find.byTooltip('Exercise actions for DB press'));
      await tap(find.textContaining('Go to set ${index + 1} ·'));
    }

    await tester.enterText(field('kg per hand'), '30');
    await tester.pumpAndSettle();
    await tap(find.text('Log set 1'));
    await tap(find.byType(SetRowDone));
    await tester.enterText(field('Reps'), '7');
    await tester.pumpAndSettle();
    await openSet(1);
    await tap(find.byTooltip('Delete saved set 1'));
    await tap(find.text('Delete set'));
    await openSet(0);
    expect(value(tester, 'Reps'), '11');
    expect(find.text('DRAFT RESTORED'), findsNothing);
    await disposeLogger(tester);
  });

  testWidgets('deload weeks are named in the header and week picker', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(393, 852));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final day = await seedWorkout(db);
    await db.toggleDeloadWeek(day.mesoId, day.weekIdx);
    await pumpLogger(tester, db, day);

    final header = find.text('WEEK 2 · Monday · Deload');
    expect(header, findsOneWidget);
    await tapVisible(tester, header);
    expect(find.text('WEEK 2 D'), findsOneWidget);
    expect(find.text('WEEK 1'), findsOneWidget);
    expect(find.bySemanticsLabel('WEEK 2, Deload'), findsOneWidget);
    await disposeLogger(tester);
  });

  testWidgets('day chips are at least 44 px at a 320 px viewport', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final day = await seedWorkout(db);
    final route = await pumpLogger(tester, db, day);

    await tapVisible(tester, find.textContaining('WEEK 2 · Monday'));
    for (final name in ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']) {
      final size = tester.getSize(find.bySemanticsLabel(RegExp('^$name, ')));
      expect(size.width, greaterThanOrEqualTo(44), reason: name);
      expect(size.height, greaterThanOrEqualTo(44), reason: name);
    }
    expect(tester.takeException(), isNull);
    await tester.tapAt(
      tester.getRect(find.bySemanticsLabel(RegExp('^Tue, '))).topLeft +
          const Offset(1, 1),
    );
    await tester.pumpAndSettle();
    expect(route().day(day.mesoId, 2, null)?.dayIdx, 1);
    await disposeLogger(tester);
  });

  testWidgets('stacked set fields do not paint over their borders', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final day = await seedWorkout(db);
    await pumpLogger(tester, db, day);

    for (final label in ['kg per hand', 'Reps', 'RIR']) {
      final input = tester.widget<TextField>(field(label));
      expect(input.textAlign, TextAlign.end, reason: label);
      expect(input.decoration!.filled, isFalse, reason: label);
    }
    expect(tester.takeException(), isNull);
    await disposeLogger(tester);
  });

  for (final size in const [Size(393, 852), Size(1280, 800)]) {
    testWidgets('the workout screen has no theme toggle at $size', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final day = await seedWorkout(db);
      await pumpLogger(tester, db, day);

      expect(find.byType(ThemePicker), findsNothing);
      expect(find.byTooltip('Switch to light theme'), findsNothing);
      expect(find.byTooltip('Switch to dark theme'), findsNothing);
      await disposeLogger(tester);
    });
  }

  for (final reduced in [false, true]) {
    testWidgets('the next set logs while the last one settles ($reduced)', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(393, 1100));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: reduced);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final day = await seedWorkout(db);
      await pumpLogger(tester, db, day);
      Future<int> saved() async => (await db.select(db.setEntries).get())
          .where((set) => set.done && set.sessionId.isNotEmpty)
          .length;
      final before = await saved();
      final settling = find.ancestor(
        of: find.byType(SetRowDone),
        matching: find.byType(SGCueMotion),
      );
      double offset() => tester
          .widget<Transform>(
            find
                .descendant(of: settling, matching: find.byType(Transform))
                .first,
          )
          .transform
          .getTranslation()
          .y;

      await tester.tap(find.bySemanticsLabel('Log set 1'));
      for (var i = 0; i < 20 && settling.evaluate().isEmpty; i++) {
        await tester.pump();
      }
      await tester.pump();
      expect(offset(), reduced ? 0 : lessThan(0));

      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 420)),
      );
      await tester.enterText(field('Reps'), '9');
      await tester.pump(const Duration(milliseconds: 16));
      if (!reduced) expect(tester.hasRunningAnimations, isTrue);
      await tester.tap(find.bySemanticsLabel('Log set 2'));
      await tester.pumpAndSettle();
      expect(await saved(), before + 2);
      expect(
        (await db.select(db.setEntries).get()).where((set) => set.reps == 9),
        hasLength(1),
      );
      expect(tester.binding.hasScheduledFrame, isFalse);
      await disposeLogger(tester);
    });
  }

  testWidgets('saving a set draws the check on that row only', (tester) async {
    await tester.binding.setSurfaceSize(const Size(393, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final day = await seedWorkout(db);
    await pumpLogger(tester, db, day);
    double drawn(int set) {
      final row = find.byWidgetPredicate(
        (widget) => widget is SetRowDone && widget.setIndex == set - 1,
      );
      return tester
          .widget<ClipRect>(
            find.descendant(of: row, matching: find.byType(ClipRect)),
          )
          .clipper!
          .getClip(const Size.square(14))
          .width;
    }

    Future<void> logAndCatchDrawing(int set) async {
      await tester.tap(find.bySemanticsLabel('Log set $set'));
      for (
        var i = 0;
        i < 20 && find.byType(SetRowDone).evaluate().length < set;
        i++
      ) {
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 100));
    }

    await tapVisible(tester, find.byTooltip('Exercise actions for DB press'));
    await tapVisible(tester, find.text('Add set'));
    await logAndCatchDrawing(1);
    expect(drawn(1), inExclusiveRange(0, 14));
    await tester.pumpAndSettle();
    expect(drawn(1), 14);

    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 420)),
    );
    await logAndCatchDrawing(2);
    expect(drawn(2), inExclusiveRange(0, 14));
    expect(drawn(1), 14);
    await tester.pumpAndSettle();
    expect(drawn(2), 14);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await disposeLogger(tester);
  });

  List<double> rippleScales(WidgetTester tester) => [
    for (final ripple in find.byType(SGRipple).evaluate())
      tester
          .widget<Transform>(
            find.descendant(
              of: find.byWidget(ripple.widget),
              matching: find.byType(Transform),
            ),
          )
          .transform
          .entry(1, 1),
  ];

  double titleOpacity(WidgetTester tester) => tester
      .widget<FadeTransition>(
        find.descendant(
          of: find.byType(SGSettle),
          matching: find.byType(FadeTransition),
        ),
      )
      .opacity
      .value;

  for (final size in const [Size(393, 1100), Size(1280, 800)]) {
    testWidgets('saving the last set marks the workout once at $size', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(size);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final day = await seedWorkout(db);
      await logSets(db, day, 3);
      await pumpLogger(tester, db, day);

      expect(find.byType(SGSettle), findsNothing);
      expect(rippleScales(tester), [1, 1, 1, 1]);
      await tester.enterText(field('kg per hand'), '30');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.bySemanticsLabel('Log set 2'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Log set 2'));
      for (var i = 0; i < 20 && find.byType(SGSettle).evaluate().isEmpty; i++) {
        await tester.pump();
      }
      expect(titleOpacity(tester), 0);
      await tester.pump(const Duration(milliseconds: 100));
      expect(titleOpacity(tester), inExclusiveRange(0, 1));
      expect(rippleScales(tester).first, greaterThan(1));
      await tester.pumpAndSettle();
      expect(find.text('Workout complete'), findsOneWidget);
      expect(titleOpacity(tester), 1);
      expect(rippleScales(tester), [1, 1, 1, 1]);
      await disposeLogger(tester);
    });
  }

  testWidgets('the set that finishes a workout in view draws its check once', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(393, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final day = await seedWorkout(db);
    await logSets(db, day, 3, fromLast: true);
    await pumpLogger(tester, db, day);
    final row = find.byWidgetPredicate(
      (widget) => widget is SetRowDone && widget.setIndex == 0,
    );
    double drawn() => tester
        .widget<ClipRect>(
          find.descendant(of: row, matching: find.byType(ClipRect)),
        )
        .clipper!
        .getClip(const Size.square(14))
        .width;

    await tester.enterText(field('kg per hand'), '30');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.bySemanticsLabel('Log set 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Log set 1'));
    for (var i = 0; i < 20 && row.evaluate().isEmpty; i++) {
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 100));
    expect(drawn(), inExclusiveRange(0, 14));
    await tester.pumpAndSettle();
    expect(find.text('Workout complete'), findsOneWidget);
    expect(drawn(), 14);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await disposeLogger(tester);
  });

  Future<void> expectRowAtRest(WidgetTester tester, int setIndex) async {
    final row = find.byWidgetPredicate(
      (widget) => widget is SetRowDone && widget.setIndex == setIndex,
    );
    for (var i = 0; i < 40 && row.evaluate().isEmpty; i++) {
      await tester.pump();
    }
    final check = tester.widget<ClipRect>(
      find.descendant(of: row, matching: find.byType(ClipRect)),
    );
    expect(check.clipper!.getClip(const Size.square(14)).width, 14);
    final settled = find.ancestor(of: row, matching: find.byType(SGCueMotion));
    final drop = tester.widget<Transform>(
      find.descendant(of: settled, matching: find.byType(Transform)).first,
    );
    expect(drop.transform.getTranslation().y, 0);
    await tester.pump();
    await tester.pump(SGMotion.highlightHold);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
  }

  Future<(AppDatabase, DayKey, String)> seedPress(
    WidgetTester tester,
    int logged,
  ) async {
    await tester.binding.setSurfaceSize(const Size(393, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final day = await seedWorkout(db);
    await logSets(db, day, logged);
    final plan = await db.getDayOverride(day.mesoId, day.weekIdx, day.dayIdx);
    return (db, day, plan!.exerciseIdsCsv.split(',').first);
  }

  Future<ValueNotifier<({Uri uri, bool visible})>> pumpSwitchable(
    WidgetTester tester,
    AppDatabase db,
    Uri start, {
    void Function(ValueNotifier<({Uri uri, bool visible})>)? onSaved,
    Future<void> Function()? delivery,
  }) async {
    final view = ValueNotifier((uri: start, visible: true));
    addTearDown(view.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(db),
          if (delivery != null)
            setsForLogProvider.overrideWith(
              (ref, id) => db.watchSetsForSession(id).asyncMap((sets) async {
                await delivery();
                return sets;
              }),
            ),
        ],
        child: AppShell(
          home: ValueListenableBuilder(
            valueListenable: view,
            builder: (context, shown, _) => TickerMode(
              enabled: shown.visible,
              child: LogScreen(
                route: WorkoutRoute(shown.uri),
                onNavigate: (uri, {replace = false}) {
                  view.value = (uri: uri, visible: true);
                  if (replace) onSaved?.call(view);
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return view;
  }

  for (final detour in [false, true]) {
    testWidgets('a finished exercise opens at rest (day detour: $detour)', (
      tester,
    ) async {
      final (db, day, press) = await seedPress(tester, 1);
      final view = await pumpSwitchable(tester, db, WorkoutRoute.session(day));
      await tester.tap(find.bySemanticsLabel('Log set 2'));
      await tester.pumpAndSettle();
      expect(find.byType(SetRowDone), findsNothing);
      await tapVisible(tester, find.text('Skip'));
      if (detour) {
        for (final other in [DayKey(day.mesoId, 1, 1), day]) {
          view.value = (uri: WorkoutRoute.session(other), visible: true);
          await tester.pumpAndSettle();
        }
      }
      view.value = (
        uri: WorkoutRoute.session(day, slot: press, set: 0),
        visible: true,
      );
      await expectRowAtRest(tester, 1);
      await disposeLogger(tester);
    });
  }

  testWidgets('a set delivered after its day was left never animates', (
    tester,
  ) async {
    final (db, day, press) = await seedPress(tester, 0);
    var delivered = Completer<void>()..complete();
    final view = await pumpSwitchable(
      tester,
      db,
      WorkoutRoute.session(day, slot: press, set: 0),
      delivery: () => delivered.future,
    );
    delivered = Completer<void>();
    await tester.tap(find.bySemanticsLabel('Log set 1'));
    await tester.pumpAndSettle();
    expect(find.byType(SetRowDone), findsNothing);
    view.value = (
      uri: WorkoutRoute.session(DayKey(day.mesoId, 1, 1)),
      visible: true,
    );
    await tester.pumpAndSettle();
    view.value = (
      uri: WorkoutRoute.session(day, slot: press, set: 1),
      visible: true,
    );
    await tester.pump();
    delivered.complete();
    await expectRowAtRest(tester, 0);
    await disposeLogger(tester);
  });

  testWidgets('a set saved as the tab is hidden never animates', (
    tester,
  ) async {
    final (db, day, press) = await seedPress(tester, 0);
    final view = await pumpSwitchable(
      tester,
      db,
      WorkoutRoute.session(day, slot: press, set: 0),
      onSaved: (view) {
        expect(find.byType(SetRowDone), findsNothing);
        view.value = (uri: view.value.uri, visible: false);
      },
    );
    await tester.tap(find.bySemanticsLabel('Log set 1'));
    await tester.pumpAndSettle();
    view.value = (uri: view.value.uri, visible: true);
    await expectRowAtRest(tester, 0);
    await disposeLogger(tester);
  });

  testWidgets('opening a completed workout plays nothing', (tester) async {
    await tester.binding.setSurfaceSize(const Size(393, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final day = await seedWorkout(db);
    await logSets(db, day, 4);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: AppShell(
          home: LogScreen(
            route: WorkoutRoute(WorkoutRoute.session(day)),
            onNavigate: (_, {replace = false}) {},
          ),
        ),
      ),
    );
    for (var i = 0; i < 40 && find.byType(SGSettle).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.text('Workout complete'), findsOneWidget);
    expect(titleOpacity(tester), 1);
    expect(rippleScales(tester), [1, 1, 1, 1]);
    await disposeLogger(tester);
  });
}
