import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/default_exercises.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/models/meso_import_data.dart';
import 'package:strength_guru/models/workout_route.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/log_screen.dart';
import 'package:strength_guru/services/guidance_dismissal.dart';
import 'package:strength_guru/services/rest_settings.dart';
import 'package:strength_guru/services/rest_timer.dart';
import 'package:strength_guru/theme/app_shell.dart';
import 'package:strength_guru/theme/sg_celebration.dart';
import 'package:strength_guru/theme/sg_motion.dart';
import 'package:strength_guru/widgets/brand_mark.dart';
import 'package:strength_guru/widgets/rest_row.dart';
import 'package:strength_guru/widgets/rest_settings_section.dart';
import 'package:strength_guru/widgets/saved_sets_row.dart';
import 'package:strength_guru/widgets/workout_action.dart';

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
  final press = (await db.getSlotsByIds([day!.exerciseIdsCsv.split(',').first]))
      .single;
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

RestTimerStore memoryRestStore() {
  Object? stored;
  return RestTimerStore(
    readValue: () async => stored,
    writeValue: (value) async => stored = value,
  );
}

Future<WorkoutRoute Function()> pumpLogger(
  WidgetTester tester,
  AppDatabase db,
  DayKey day,
) async {
  var route = WorkoutRoute(WorkoutRoute.session(day));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        dbProvider.overrideWithValue(db),
        restTimerStoreProvider.overrideWithValue(memoryRestStore()),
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

void useScreen(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Finder field(String label) => find.byKey(ValueKey(label));

Finder savedSets() => find.descendant(
  of: find.byType(SavedSetsRow),
  matching: find.byWidgetPredicate(
    (widget) => widget is WorkoutAction && widget.label.startsWith('Set '),
  ),
);

Finder savedSet(int number) => find.byWidgetPredicate(
  (widget) =>
      widget is WorkoutAction && widget.label.startsWith('Set $number, '),
);

double drawnCheck(WidgetTester tester, int number) => tester
    .widget<ClipRect>(
      find.descendant(of: savedSet(number), matching: find.byType(ClipRect)),
    )
    .clipper!
    .getClip(const Size.square(14))
    .width;

double settleOffset(WidgetTester tester, int number) => tester
    .widget<Transform>(
      find
          .descendant(
            of: find.ancestor(
              of: savedSet(number),
              matching: find.byType(SGCueMotion),
            ),
            matching: find.byType(Transform),
          )
          .first,
    )
    .transform
    .getTranslation()
    .y;

String value(WidgetTester tester, String label) =>
    tester.widget<TextField>(field(label)).controller!.text;

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  if (finder.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> disposeLogger(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    final manrope = FontLoader('Manrope')
      ..addFont(rootBundle.load('assets/fonts/Manrope.ttf'));
    await manrope.load();
  });

  testWidgets('dismissing guidance and logging leave the week target alone', (
    tester,
  ) async {
    useScreen(tester, const Size(393, 1100));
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
          restTimerStoreProvider.overrideWithValue(memoryRestStore()),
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

    await tap('TARGET');
    await tap('Dismiss');
    expect(dismissed.single, startsWith('${day.mesoId}:1:0:'));
    expect(await targets(), planned);
    await tap('DB row');
    await tap('DB press');
    await tap('TARGET');
    expect(find.text('Show suggestion'), findsOneWidget);
    Navigator.pop(tester.element(find.text('Show suggestion')));
    await tester.pumpAndSettle();
    await tap('Log set 1');
    expect(await targets(), planned);
    await tap('Skip');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('the first set of a workout keeps the workout on screen', (
    tester,
  ) async {
    useScreen(tester, const Size(393, 1100));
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
    final savedRows = savedSets().evaluate().length;
    await disposeLogger(tester);
    expect(savedRows, 1);
    expect(loadingFrames, 0);
  });

  testWidgets('switching exercises restores the draft and cancelling an edit '
      'preserves the logged set and target', (tester) async {
    useScreen(tester, const Size(393, 1100));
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
    expect(value(tester, 'kg per hand'), '27.5');
    expect(value(tester, 'Reps'), '9');
    expect(value(tester, 'RIR'), '1');
    expect(target, findsOneWidget);

    await tap(find.text('Log set 1'));
    expect(find.text('Skip'), findsOneWidget);
    final session = await db.getSessionLog(day.mesoId, day.weekIdx, day.dayIdx);
    Future<SetEntry> stored() async =>
        (await db.getSetsForSession(session!.id)).single;
    final completed = savedSet(1);
    final saved = await stored();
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
    expect(value(tester, 'Reps'), '7');
    expect(find.text('SAVED'), findsOneWidget);
    expect(find.text('27.5 kg per hand × 9 · 1 RIR'), findsOneWidget);
    expect(target, findsOneWidget);
    await tap(find.text('Cancel'));
    expect(find.text('27.5 kg/hand × 9 · 1 RIR'), findsOneWidget);
    expect(await stored(), saved);
    await tap(find.text('DB row'));
    expect(find.textContaining('Unsaved edit'), findsNothing);
    await tap(find.text('DB press'));
    expect(find.text('Log set 2'), findsOneWidget);
    await tap(completed);
    expect(value(tester, 'Reps'), '9');
    await tap(find.text('Cancel'));
    expect(await stored(), saved);
    await tap(find.text('Skip'));
    expect(find.text('Skip'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('saving or deleting a set discards its unfinished edit', (
    tester,
  ) async {
    useScreen(tester, const Size(393, 1100));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final day = await seedWorkout(db);
    await pumpLogger(tester, db, day);
    Future<void> tap(Finder finder) => tapVisible(tester, finder);

    await tester.enterText(field('kg per hand'), '30');
    await tester.pumpAndSettle();
    await tap(find.text('Log set 1'));
    await tap(savedSet(1));
    await tester.enterText(field('Reps'), '7');
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 450)),
    );
    await tap(find.text('Save set 1'));
    await tap(find.text('DB row'));
    expect(find.textContaining('Unsaved edit'), findsNothing);
    await tap(find.text('DB press'));
    await tap(savedSet(1));
    expect(value(tester, 'Reps'), '7');

    await tester.enterText(field('Reps'), '5');
    await tester.pumpAndSettle();
    await tap(find.text('DB row'));
    await tap(find.text('DB press'));
    await tap(find.text('Cancel'));
    await tap(savedSet(1));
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
    useScreen(tester, const Size(393, 1100));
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
    await tap(savedSet(1));
    await tester.enterText(field('Reps'), '7');
    await tester.pumpAndSettle();
    await openSet(1);
    await tap(savedSet(1));
    expect(value(tester, 'Reps'), '7');
    await tap(find.text('Delete'));
    await tap(find.text('Delete set'));
    expect(value(tester, 'Reps'), '11');
    await openSet(1);
    await openSet(0);
    expect(value(tester, 'Reps'), '11');
    await disposeLogger(tester);
  });

  testWidgets('deload weeks are named in the header and week picker', (
    tester,
  ) async {
    useScreen(tester, const Size(393, 852));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final day = await seedWorkout(db);
    await db.toggleDeloadWeek(day.mesoId, day.weekIdx);
    await pumpLogger(tester, db, day);

    final header = find.text('Mon · Week 2 · Deload');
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
    useScreen(tester, const Size(320, 568));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final day = await seedWorkout(db);
    final route = await pumpLogger(tester, db, day);

    await tapVisible(tester, find.text('Mon · Week 2'));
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
    useScreen(tester, const Size(320, 700));
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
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
      useScreen(tester, size);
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
      useScreen(tester, const Size(393, 1100));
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
      await tester.tap(find.bySemanticsLabel('Log set 1'));
      for (var i = 0; i < 20 && savedSet(1).evaluate().isEmpty; i++) {
        await tester.pump();
      }
      await tester.pump();
      expect(settleOffset(tester, 1), reduced ? 0 : lessThan(0));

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
    useScreen(tester, const Size(393, 1100));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final day = await seedWorkout(db);
    await pumpLogger(tester, db, day);
    Future<void> logAndCatchDrawing(int set) async {
      await tester.tap(find.bySemanticsLabel('Log set $set'));
      for (var i = 0; i < 20 && savedSets().evaluate().length < set; i++) {
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 100));
    }

    await tapVisible(tester, find.bySemanticsLabel('Add set'));
    await logAndCatchDrawing(1);
    expect(drawnCheck(tester, 1), inExclusiveRange(0, 14));
    await tester.pumpAndSettle();
    expect(drawnCheck(tester, 1), 14);

    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 420)),
    );
    await logAndCatchDrawing(2);
    expect(drawnCheck(tester, 2), inExclusiveRange(0, 14));
    expect(drawnCheck(tester, 1), 14);
    await tester.pumpAndSettle();
    expect(drawnCheck(tester, 2), 14);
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
      useScreen(tester, size);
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
    useScreen(tester, const Size(393, 1100));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final day = await seedWorkout(db);
    await logSets(db, day, 3, fromLast: true);
    await pumpLogger(tester, db, day);
    await tester.enterText(field('kg per hand'), '30');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.bySemanticsLabel('Log set 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Log set 1'));
    for (var i = 0; i < 20 && savedSet(1).evaluate().isEmpty; i++) {
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 100));
    expect(drawnCheck(tester, 1), inExclusiveRange(0, 14));
    await tester.pumpAndSettle();
    expect(find.text('Workout complete'), findsOneWidget);
    expect(drawnCheck(tester, 1), 14);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await disposeLogger(tester);
  });

  Future<void> expectRowAtRest(WidgetTester tester, int setIndex) async {
    final number = setIndex + 1;
    for (var i = 0; i < 40 && savedSet(number).evaluate().isEmpty; i++) {
      await tester.pump();
    }
    expect(drawnCheck(tester, number), 14);
    expect(settleOffset(tester, number), 0);
    await tester.pump();
    await tester.pump(SGMotion.highlightHold);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
  }

  Future<(AppDatabase, DayKey, String)> seedPress(
    WidgetTester tester,
    int logged,
  ) async {
    useScreen(tester, const Size(393, 1100));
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
    RestTimerStore? restStore,
  }) async {
    final view = ValueNotifier((uri: start, visible: true));
    addTearDown(view.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(db),
          restTimerStoreProvider.overrideWithValue(
            restStore ?? memoryRestStore(),
          ),
          restClockProvider.overrideWithValue(tester.binding.clock.now),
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
      expect(savedSets(), findsNothing);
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
    expect(savedSets(), findsNothing);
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
        expect(savedSets(), findsNothing);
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
    useScreen(tester, const Size(393, 1100));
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

  group('rest', () {
    late AppDatabase db;
    late DayKey day;
    late Exercise press;
    late Object? storedRest;
    late ValueNotifier<({Uri uri, bool visible})> view;

    Future<void> openWorkout(
      WidgetTester tester, {
      Size size = const Size(393, 1100),
      RestTimerStore? store,
    }) async {
      useScreen(tester, size);
      view = await pumpSwitchable(
        tester,
        db,
        WorkoutRoute.session(day),
        restStore:
            store ??
            RestTimerStore(
              readValue: () async => storedRest,
              writeValue: (value) async => storedRest = value,
            ),
      );
    }

    setUp(() async {
      storedRest = null;
      db = AppDatabase(NativeDatabase.memory());
      addTearDown(() => unawaited(db.close()));
      day = await seedWorkout(db);
      press = (await db.select(db.exercises).get()).firstWhere(
        (exercise) => exercise.name == 'DB press',
      );
      await setExerciseKind(db, press, ExerciseKind.compound);
    });

    Future<void> logSet(WidgetTester tester, int set) async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 420)),
      );
      final button = find.bySemanticsLabel('Log set $set');
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      for (var i = 0; i < 20; i++) {
        await tester.pump();
      }
    }

    Future<void> chooseKind(WidgetTester tester, String label) async {
      await tapVisible(tester, find.byTooltip('Exercise actions for DB press'));
      await tapVisible(tester, find.text(label));
    }

    const compoundIdle = 'Compound · 3:00 rest after this set';
    const accessoryIdle = 'Accessory · 1:30 rest after this set';

    for (final size in const [Size(393, 1100), Size(1280, 800)]) {
      testWidgets('each kind of set starts its own rest at $size', (
        tester,
      ) async {
        await openWorkout(tester, size: size);
        expect(find.text(compoundIdle), findsOneWidget);
        expect(tester.getSize(find.byType(RestRow)).height, 52);

        await logSet(tester, 1);
        for (final text in ['3:00', '−15', '+15', 'Skip']) {
          expect(find.text(text), findsOneWidget, reason: text);
        }
        expect(find.text(compoundIdle), findsNothing);
        expect(tester.getSize(find.byType(RestRow)).height, 52);

        await logSet(tester, 2);
        await logSet(tester, 1);
        expect(find.text('1:30'), findsOneWidget);
        await disposeLogger(tester);
      });
    }

    testWidgets('a running rest is adjusted, skipped and ends', (tester) async {
      final semantics = tester.ensureSemantics();
      await openWorkout(tester);
      await logSet(tester, 1);
      await tester.tap(find.bySemanticsLabel('Add 15 seconds of rest'));
      await tester.pump();
      expect(find.text('3:15'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('3:10'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Take 15 seconds off rest'));
      await tester.pump();
      expect(find.text('2:55'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Rest time left')),
        isSemantics(label: 'Rest time left', value: '2:55'),
      );

      expect(tester.takeAnnouncements(), isEmpty);
      await tester.pump(const Duration(seconds: 176));
      expect(find.text(compoundIdle), findsOneWidget);
      expect(tester.takeAnnouncements().map((said) => said.message), [
        'Rest over',
      ]);
      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeAnnouncements(), isEmpty);

      await logSet(tester, 2);
      await tester.tap(find.bySemanticsLabel('Skip rest'));
      await tester.pump();
      expect(find.text('Skip'), findsNothing);
      expect(storedRest, isNull);
      semantics.dispose();
      await disposeLogger(tester);
    });

    testWidgets('a reopened workout continues the rest', (tester) async {
      await openWorkout(tester);
      await logSet(tester, 1);
      await disposeLogger(tester);
      await tester.pump(const Duration(seconds: 60));
      await openWorkout(tester);
      expect(find.textContaining(RegExp(r'^1:5\d$|^2:00$')), findsOneWidget);
      await disposeLogger(tester);
    });

    testWidgets('editing a saved set leaves the rest alone', (tester) async {
      await openWorkout(tester);
      await logSet(tester, 1);
      final running = '$storedRest';
      await tapVisible(tester, savedSet(1));
      await tester.enterText(field('Reps'), '7');
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 420)),
      );
      await tapVisible(tester, find.text('Save set 1'));
      expect('$storedRest', running);
      expect(find.text('Skip'), findsOneWidget);
      await disposeLogger(tester);
    });

    testWidgets('the last set of the workout starts no rest', (tester) async {
      await logSets(db, day, 3);
      await openWorkout(tester);
      await logSet(tester, 2);
      await tester.pumpAndSettle();
      expect(find.text('Workout complete'), findsOneWidget);
      expect(find.text('Skip'), findsNothing);
      expect(find.textContaining('rest after this set'), findsNothing);
      expect(storedRest, isNull);
      await disposeLogger(tester);
    });

    testWidgets('the last planned set still rests when others are open', (
      tester,
    ) async {
      await logSets(db, day, 3, fromLast: true);
      await openWorkout(tester);
      await tapVisible(tester, find.bySemanticsLabel('Add set'));
      await logSet(tester, 1);
      expect(find.text('Skip'), findsOneWidget);
      await disposeLogger(tester);
    });

    testWidgets('with the timer off the row shows the target', (tester) async {
      await db.setSetting(restTimerKey, 'off');
      await openWorkout(tester);
      expect(find.text('Target · 11 reps at 2 RIR'), findsOneWidget);
      expect(tester.getSize(find.byType(RestRow)).height, 52);
      await logSet(tester, 1);
      expect(find.text('Skip'), findsNothing);
      expect(find.text('Target · 10 reps at 2 RIR'), findsOneWidget);
      expect(storedRest, isNull);
      await disposeLogger(tester);
    });

    testWidgets('changing a setting leaves the running rest alone', (
      tester,
    ) async {
      await openWorkout(tester);
      await logSet(tester, 1);
      await db.setSetting(restCompoundSecondsKey, '60');
      await db.setSetting(restTimerKey, 'off');
      await tester.pumpAndSettle();
      expect(find.text('Skip'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^2:5\d$|^3:00$')), findsOneWidget);
      await disposeLogger(tester);
    });

    testWidgets('another day hides the rest until the return', (tester) async {
      await openWorkout(tester);
      await logSet(tester, 1);
      view.value = (
        uri: WorkoutRoute.session(DayKey(day.mesoId, 0, 0)),
        visible: true,
      );
      await tester.pumpAndSettle();
      expect(find.text('Mon · Week 1'), findsOneWidget);
      expect(find.text('Skip'), findsNothing);
      expect(find.text(compoundIdle), findsOneWidget);
      view.value = (uri: WorkoutRoute.session(day), visible: true);
      await tester.pumpAndSettle();
      expect(find.text('Skip'), findsOneWidget);
      await disposeLogger(tester);
    });

    testWidgets('the exercise menu changes the kind', (tester) async {
      await openWorkout(tester);
      await chooseKind(tester, 'Rest as accessory');
      expect(find.text(accessoryIdle), findsOneWidget);
      expect(await db.getSetting(exerciseKindKey(press.id)), 'accessory');
      await chooseKind(tester, 'Rest as compound');
      expect(find.text(compoundIdle), findsOneWidget);
      await disposeLogger(tester);
    });

    testWidgets('the kind waits for another rest setting to save', (
      tester,
    ) async {
      await openWorkout(tester);
      final saving = Completer<void>();
      final saved = ProviderScope.containerOf(
        tester.element(find.byType(RestRow)),
      ).read(restSettingSavingProvider.notifier).save((_) => saving.future);
      await tapVisible(tester, find.byTooltip('Exercise actions for DB press'));
      final item = find.ancestor(
        of: find.text('Rest as accessory'),
        matching: find.byWidgetPredicate((widget) => widget is PopupMenuItem),
      );
      expect(tester.widget<PopupMenuItem>(item).enabled, isFalse);
      saving.complete();
      expect(await saved, isTrue);
      await disposeLogger(tester);
    });

    testWidgets('a kind that cannot be saved is reported', (tester) async {
      await db.customStatement(
        'CREATE TRIGGER refuse BEFORE UPDATE ON settings '
        "BEGIN SELECT RAISE(ABORT, 'offline'); END",
      );
      await openWorkout(tester);
      await chooseKind(tester, 'Rest as accessory');
      expect(
        find.text('Could not change the rest type. Check your connection.'),
        findsOneWidget,
      );
      expect(find.text(compoundIdle), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await disposeLogger(tester);
    });

    testWidgets('a set is saved while rest storage hangs or fails', (
      tester,
    ) async {
      await openWorkout(
        tester,
        store: RestTimerStore(
          readValue: () => Completer<Object?>().future,
          writeValue: (_) async => throw StateError('closed'),
        ),
      );
      await logSet(tester, 1);
      expect(savedSets(), findsOneWidget);
      expect(find.text('Skip'), findsOneWidget);
      await logSet(tester, 2);
      expect(find.bySemanticsLabel('Swap DB row'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await disposeLogger(tester);
    });

    testWidgets('the rest row fits a small phone at 200% text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await openWorkout(tester, size: const Size(320, 640));
      await tester.ensureVisible(find.byType(RestRow));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(RestRow)).height, 104);
      await logSet(tester, 1);
      await tester.ensureVisible(find.byType(RestRow));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(RestRow)).height, 104);
      for (final label in [
        'Take 15 seconds off rest',
        'Add 15 seconds of rest',
        'Skip rest',
      ]) {
        final size = tester.getSize(find.bySemanticsLabel(label));
        expect(size.shortestSide, greaterThanOrEqualTo(44), reason: label);
      }
      expect(tester.takeException(), isNull);
      await disposeLogger(tester);
    });
  });
}
