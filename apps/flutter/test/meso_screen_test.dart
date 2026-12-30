import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/meso_screen.dart';
import 'package:strength_guru/theme/groups.dart';
import 'package:strength_guru/theme/sg_motion.dart';
import 'package:strength_guru/theme/tokens.dart';
import 'package:strength_guru/widgets/day_program_editor.dart';
import 'package:strength_guru/widgets/exercise_picker.dart';
import 'package:strength_guru/widgets/meso_edit_sheet.dart';
import 'package:strength_guru/widgets/progression_wizard_sheet.dart';
import 'package:strength_guru/widgets/timeline_cell.dart';

import 'workout_logger_test.dart' show seedWorkout;

void main() {
  final openedLogs = <DayKey?>[];

  Future<AppDatabase> showPlan(WidgetTester tester, double width) async {
    openedLogs.clear();
    await tester.binding.setSurfaceSize(Size(width, 650));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());

    final meso = Mesocycle(
      id: 'test',
      name: 'Example',
      startDate: DateTime(2025),
      isActive: true,
      numWeeks: 6,
      deloadWeeks: '[]',
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(db),
          activeMesoProvider.overrideWith((ref) => Stream.value(meso)),
          calendarDayGroupsProvider((
            'test',
            6,
          )).overrideWith((ref) => Stream.value({(1, 2): MuscleGroup.quads})),
        ],
        child: MaterialApp(home: MesoScreen(onOpenLog: openedLogs.add)),
      ),
    );
    await tester.pumpAndSettle();
    return db;
  }

  testWidgets('mobile plan includes later weeks and pins today\'s session', (
    tester,
  ) async {
    final db = await showPlan(tester, 393);
    expect(find.text('Quads'), findsOneWidget);
    expect(find.text('Weekly volume'), findsNothing);
    await tester.tap(find.text('Timeline'));
    await tester.pumpAndSettle();
    expect(find.text('Quads'), findsNothing);
    await tester.tap(find.text('Calendar'));
    await tester.pumpAndSettle();
    final session = find.text("Today's session");
    expect(session.hitTestable(), findsOneWidget);
    await tester.tap(session);
    expect(openedLogs, [null]);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await db.close();
  });

  testWidgets('wide plan scrolls the calendar independently of the timeline', (
    tester,
  ) async {
    final db = await showPlan(tester, 875);
    expect(find.byType(VerticalDivider), findsOneWidget);
    expect(find.text('Example'), findsOneWidget);
    expect(find.text("Today's session"), findsOneWidget);
    final timeline = find.text('Timeline');
    final before = tester.getCenter(timeline);
    final calendar = find.text('Calendar');
    final start = tester.getCenter(calendar);
    await tester.drag(calendar, const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(tester.getCenter(calendar).dy, lessThan(start.dy));
    expect(tester.getCenter(timeline), before);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await db.close();
  });

  Future<AppDatabase> showSeededPlan(WidgetTester tester, Size size) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await seedWorkout(db);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp(home: MesoScreen(onOpenLog: (_) {})),
      ),
    );
    await tester.pumpAndSettle();
    return db;
  }

  Future<void> disposePlan(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  testWidgets('calendar marks only days that still have a completed set', (
    tester,
  ) async {
    final db = await showSeededPlan(tester, const Size(393, 850));
    final logged = find.bySemanticsLabel('Week 1, Monday, sets logged');
    expect(logged, findsOneWidget);
    expect(find.byIcon(SGIcons.check), findsOneWidget);

    final set = await db.select(db.setEntries).getSingle();
    await db.deleteSetEntry(set.id);
    await tester.pumpAndSettle();
    expect(logged, findsNothing);
    expect(find.byIcon(SGIcons.check), findsNothing);

    await db.upsertSetEntry(
      sessionId: set.sessionId,
      exerciseId: set.exerciseId,
      slotId: set.slotId!,
      setIndex: 0,
      weight: 30,
      reps: 8,
      rir: 2,
      done: false,
    );
    await tester.pumpAndSettle();
    expect(logged, findsNothing);

    await db.upsertSetEntry(
      sessionId: set.sessionId,
      exerciseId: set.exerciseId,
      slotId: set.slotId!,
      setIndex: 0,
      weight: 30,
      reps: 8,
      rir: 2,
      done: true,
    );
    final scale = find.ancestor(
      of: find.byIcon(SGIcons.check),
      matching: find.byType(ScaleTransition),
    );
    for (var i = 0; i < 20 && scale.evaluate().isEmpty; i++) {
      await tester.pump();
    }
    expect(tester.widget<ScaleTransition>(scale).scale.value, lessThan(1));
    final dayFill = find.ancestor(
      of: find.byIcon(SGIcons.check),
      matching: find.byType(SGDoneFill),
    );
    final meso = await db.select(db.mesocycles).getSingle();
    expect(tester.widget(dayFill).key, ValueKey(meso.id));
    final surface = find
        .descendant(of: dayFill, matching: find.byType(CustomPaint))
        .first;
    expect(tester.renderObject(surface), paints..circle(radius: 0));
    final cellColors = tester.widget<SGDoneFill>(dayFill);
    final context = tester.element(find.byType(MesoScreen));
    final today = ProviderScope.containerOf(context).read(todayKeyProvider);
    final weekBackground = today?.weekIdx == 0
        ? Color.alphaBlend(
            pal(context).accent.withValues(alpha: 0.1),
            pal(context).bg,
          )
        : pal(context).bg;
    expect(cellColors.complete.a, 1);
    expect(
      cellColors.pending,
      Color.alphaBlend(
        cellColors.complete.withValues(alpha: 0.36),
        weekBackground,
      ),
    );
    final restDay = tester.widget<SGDoneFill>(
      find.descendant(
        of: find.bySemanticsLabel(RegExp('^Week 1, Tuesday')),
        matching: find.byType(SGDoneFill),
      ),
    );
    expect(restDay.pending, pal(context).surface);
    expect(restDay.complete, pal(context).surface);
    await tester.pumpAndSettle();
    expect(tester.widget<ScaleTransition>(scale).scale.value, 1);
    expect(logged, findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await disposePlan(tester);
  });

  Object? tickerOf(State state) => state
      .toDiagnosticsNode()
      .getProperties()
      .singleWhere((property) => property.name == 'ticker')
      .value;

  testWidgets('an idle calendar grid is one layer with no controllers', (
    tester,
  ) async {
    await showSeededPlan(tester, const Size(393, 850));
    final fills = find.byType(SGDoneFill);
    final marks = find.byType(SGDoneMark);
    expect(fills, findsNWidgets(14));
    for (final state in [
      ...tester.stateList(fills),
      ...tester.stateList(marks),
    ]) {
      expect(tickerOf(state), isNull);
    }

    RenderObject layerOf(Element element) {
      var node = element.renderObject!;
      while (!node.isRepaintBoundary) {
        node = node.parent!;
      }
      return node;
    }

    final layers = fills.evaluate().map(layerOf).toSet();
    expect(layers, hasLength(1));
    expect(
      layers.single,
      isNot(layerOf(tester.element(find.text('Calendar')))),
    );
    expect(
      layers.single,
      isNot(layerOf(tester.element(find.text('D  Deload')))),
    );
    await disposePlan(tester);
  });

  testWidgets('timeline marks logged exercises and names deload weeks', (
    tester,
  ) async {
    final db = await showSeededPlan(tester, const Size(393, 850));
    final meso = await db.select(db.mesocycles).getSingle();
    await db.toggleDeloadWeek(meso.id, 1);
    await tester.tap(find.text('Timeline'));
    await tester.pumpAndSettle();

    final logged = find.bySemanticsLabel(
      RegExp('^DB press, week 1, sets logged'),
    );
    expect(logged, findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(TimelineCell),
        matching: find.byIcon(SGIcons.check),
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp(r'^DB row, week 1\n')), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('^DB press, week 2, deload')),
      findsOneWidget,
    );
    expect(find.text('W2 D'), findsOneWidget);
    expect(find.bySemanticsLabel('Week 2 options, deload'), findsOneWidget);

    final set = await db.select(db.setEntries).getSingle();
    await db.deleteSetEntry(set.id);
    await tester.pumpAndSettle();
    expect(logged, findsNothing);
    await disposePlan(tester);
  });

  for (final width in [320.0, 340.0, 360.0, 393.0]) {
    testWidgets('calendar cells are at least 44 px at $width px', (
      tester,
    ) async {
      await showSeededPlan(tester, Size(width, 850));
      for (final name in [
        'Monday',
        'Tuesday',
        'Wednesday',
        'Thursday',
        'Friday',
        'Saturday',
        'Sunday',
      ]) {
        final rect = tester.getRect(
          find.bySemanticsLabel(RegExp('^Week 1, $name, ')),
        );
        expect(rect.width, greaterThanOrEqualTo(44), reason: name);
        expect(rect.height, greaterThanOrEqualTo(44), reason: name);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(width));
      }
      final options = tester.getSize(find.bySemanticsLabel('Week 1 options'));
      expect(options.height, greaterThanOrEqualTo(44));
      expect(tester.takeException(), isNull);
      await disposePlan(tester);
    });
  }

  Future<void> openWeek(WidgetTester tester, String label) async {
    await tester.tap(find.bySemanticsLabel(label));
    await tester.pumpAndSettle();
  }

  for (final view in ['Calendar', 'Timeline']) {
    testWidgets('$view week label opens the week actions', (tester) async {
      final db = await showSeededPlan(tester, const Size(393, 850));
      final meso = await db.select(db.mesocycles).getSingle();
      await db.setMesoCurrentWeek(meso.id, 0);
      final slot = (await db.select(db.exerciseSlots).get()).first;
      await db.upsertWeekTarget(
        mesoId: meso.id,
        weekIdx: 1,
        slotId: slot.id,
        reps: [21],
        rir: [1],
      );
      await tester.tap(find.text(view));
      await tester.pumpAndSettle();
      Future<Mesocycle> saved() => db.select(db.mesocycles).getSingle();

      await openWeek(tester, 'Week 1 options');
      expect(find.text('Set as current week'), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      await openWeek(tester, 'Week 2 options');
      await tester.tap(find.text('Mark as deload'));
      await tester.pumpAndSettle();
      expect((await saved()).deloadWeeks, '1');

      await openWeek(tester, 'Week 2 options, deload');
      await tester.tap(find.text('Unmark as deload'));
      await tester.pumpAndSettle();
      expect((await saved()).deloadWeeks, '');

      await openWeek(tester, 'Week 2 options');
      final start = (await saved()).startDate;
      await tester.tap(find.text('Set as current week'));
      await tester.pumpAndSettle();
      expect((await saved()).startDate, isNot(start));

      await openWeek(tester, 'Week 1 options');
      await tester.tap(find.text('Delete week'));
      await tester.pumpAndSettle();
      expect(find.text('Delete week 1?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect((await saved()).numWeeks, 2);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(MesoScreen)),
      );
      Future<Map<String, List<int>>> reps(int week) async => {
        for (final MapEntry(:key, :value) in (await container.read(
          weekTargetsProvider(WeekKey(meso.id, week)).future,
        )).entries)
          key: value.reps,
      };
      final secondWeek = await reps(1);
      expect(await reps(0), isNot(secondWeek));

      await openWeek(tester, 'Week 1 options');
      await tester.tap(find.text('Delete week'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete week').last);
      await tester.pumpAndSettle();
      expect((await saved()).numWeeks, 1);
      expect(await reps(0), secondWeek);

      await openWeek(tester, 'Week 1 options');
      expect(find.text('Delete week'), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await disposePlan(tester);
    });
  }

  testWidgets('timeline shows and protects exercises of single weeks', (
    tester,
  ) async {
    final db = await showSeededPlan(tester, const Size(393, 2000));
    final meso = await db.select(db.mesocycles).getSingle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MesoScreen)),
    );
    final [press, row, ...] = await container.read(
      dayPlanProvider(DayKey(meso.id, 0, 0)).future,
    );
    await db
        .into(db.exercises)
        .insert(press.exercise.copyWith(id: 'flye', name: 'Flye'));
    container.invalidate(allExercisesProvider);
    final once = await db.createExerciseSlot(meso.id, press.exercise.id);
    await db.setDayOverride(
      meso.id,
      1,
      0,
      [once.id],
      swappedOut: press.slot.id,
      swappedIn: once.id,
    );
    await db.upsertWeekTarget(
      mesoId: meso.id,
      weekIdx: 1,
      slotId: once.id,
      reps: [7],
      rir: [1],
    );
    await db.setDayOverride(meso.id, 0, 3, []);
    await db.setDayOverride(meso.id, 1, 3, [row.slot.id]);
    refreshSchedule(container);
    await tester.tap(find.text('Timeline'));
    await tester.pumpAndSettle();

    expect(
      find.bySemanticsLabel(RegExp('^DB press, week 2')),
      findsNWidgets(2),
    );
    final unscheduled = find.bySemanticsLabel(
      RegExp('^DB row, week 2, not scheduled'),
    );
    expect(unscheduled, findsOneWidget);
    await tester.tap(unscheduled);
    await tester.pumpAndSettle();
    expect(find.byType(MesoEditSheet), findsNothing);

    final others = await container.read(
      dayPlanProvider(DayKey(meso.id, 0, 0)).future,
    );
    final onceRow = find.ancestor(
      of: find.bySemanticsLabel(RegExp('^DB press, week 1, not scheduled')),
      matching: find.byType(Column),
    );
    await tester.tap(
      find.descendant(of: onceRow.first, matching: find.text('DB press')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Swap exercise'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(ExercisePicker),
        matching: find.text('Flye'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      (await container.read(
        dayPlanProvider(DayKey(meso.id, 0, 0)).future,
      )).map((item) => item.slot.id),
      others.map((item) => item.slot.id),
    );
    final swapped = (await db.getDayOverride(meso.id, 1, 0))!.exerciseIdsCsv;
    expect(swapped, isNot(once.id));

    await tester.tap(find.byTooltip('Day options').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Duplicate to…'));
    await tester.pumpAndSettle();
    Finder restDay(String name) => find.descendant(
      of: find.byType(ListTile),
      matching: find.text(name, findRichText: true),
    );
    expect(restDay('Thursday'), findsNothing);
    await tester.tap(restDay('Friday'));
    await tester.pumpAndSettle();
    final copied = (await db.getDayOverride(meso.id, 1, 4))!.exerciseIdsCsv;
    expect(copied, isNot(swapped));
    final targets = container.read(weekTargetsProvider(WeekKey(meso.id, 1)));
    expect(targets.value?[copied]?.reps, [7]);
    await disposePlan(tester);
  });

  testWidgets('timeline rows stay while the schedule reloads', (tester) async {
    await tester.binding.setSurfaceSize(const Size(393, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await seedWorkout(db);
    final row = ExerciseSlotWithExercise(
      (await db.select(db.exerciseSlots).get()).first,
      (await db.select(db.exercises).get()).first,
    );
    var loaded = Future<void>.value();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(db),
          dayPlanProvider.overrideWith((ref, key) async {
            await loaded;
            return [if (key.dayIdx == 0) row];
          }),
        ],
        child: MaterialApp(home: MesoScreen(onOpenLog: (_) {})),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Timeline'));
    await tester.pumpAndSettle();
    final name = find.text(row.name);
    expect(name, findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(MesoScreen)),
    );
    final meso = await db.select(db.mesocycles).getSingle();
    for (final addsWeek in [false, true]) {
      final reload = Completer<void>();
      loaded = reload.future;
      if (addsWeek) await db.setMesoNumWeeks(meso.id, meso.numWeeks + 1);
      refreshSchedule(container);
      await tester.pumpAndSettle();
      expect(name, findsOneWidget, reason: 'adds a week: $addsWeek');
      expect(find.text('Loading...'), findsNothing);
      reload.complete();
      await tester.pumpAndSettle();
    }
    await disposePlan(tester);
  });

  testWidgets('a progression starts from the first week that trains it', (
    tester,
  ) async {
    final db = await showSeededPlan(tester, const Size(393, 2000));
    final meso = await db.select(db.mesocycles).getSingle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MesoScreen)),
    );
    final row = (await container.read(
      dayPlanProvider(DayKey(meso.id, 0, 0)).future,
    ))[1];
    await db.setDayOverride(meso.id, 0, 3, []);
    await db.setDayOverride(meso.id, 1, 3, [row.slot.id]);
    refreshSchedule(container);
    await tester.tap(find.text('Timeline'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('DB row').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Set progression arc'));
    await tester.pumpAndSettle();
    final wizard = tester.widget<ExerciseProgressionSheet>(
      find.byType(ExerciseProgressionSheet),
    );
    expect(wizard.weeks.first, 0);
    expect(wizard.initialTarget?.weekIdx, 0);
    await disposePlan(tester);
  });

  testWidgets('a week of a plan that was just removed cannot be deleted', (
    tester,
  ) async {
    final db = await showSeededPlan(tester, const Size(393, 850));
    final meso = await db.select(db.mesocycles).getSingle();
    await tester.tap(find.text('Timeline'));
    await tester.pumpAndSettle();
    await openWeek(tester, 'Week 1 options');
    await db.customStatement('PRAGMA foreign_keys = OFF');
    await (db.delete(
      db.mesocycles,
    )..where((row) => row.id.equals(meso.id))).go();
    await tester.tap(find.text('Delete week'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    expect(find.text('Delete week 1?'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('day headers stay in view with full titles and 44 px actions', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final db = await showSeededPlan(tester, const Size(320, 1600));
    final meso = await db.select(db.mesocycles).getSingle();
    await db.setMesoNumWeeks(meso.id, 6);
    await tester.tap(find.text('Timeline'));
    await tester.pumpAndSettle();

    final edit = find.widgetWithText(TextButton, 'Edit').first;
    final menu = find
        .ancestor(
          of: find.byTooltip('Day options').first,
          matching: find.byType(IconButton),
        )
        .first;
    for (final action in [edit, menu]) {
      final size = tester.getSize(action);
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
      expect(tester.getRect(action).right, lessThanOrEqualTo(300));
    }
    final title = find.textContaining('Monday').first;
    final before = (tester.getTopLeft(title), tester.getTopLeft(edit));
    final cell = find.byType(TimelineCell).first;
    final cellStart = tester.getTopLeft(cell).dx;
    await tester.drag(cell, const Offset(-150, 0));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(cell).dx, lessThan(cellStart));
    expect((tester.getTopLeft(title), tester.getTopLeft(edit)), before);

    expect(tester.takeException(), isNull);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(find.text('Weekly review'), findsNothing);
    expect(find.text('Swap day'), findsOneWidget);
    expect(find.text('Duplicate to…'), findsOneWidget);
    expect(find.text('Clear day'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    await tester.binding.setSurfaceSize(const Size(393, 1600));
    await tester.pumpAndSettle();
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(find.byType(DayProgramEditor), findsOneWidget);
    await disposePlan(tester);
  });
}
