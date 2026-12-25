import 'dart:math';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/meso_screen.dart';
import 'package:strength_guru/theme/groups.dart';
import 'package:strength_guru/theme/sg_atoms.dart';
import 'package:strength_guru/theme/sg_motion.dart';
import 'package:strength_guru/theme/tokens.dart';
import 'package:strength_guru/widgets/day_program_editor.dart';
import 'package:strength_guru/widgets/meso_switcher.dart';
import 'package:strength_guru/widgets/timeline_cell.dart';
import 'package:strength_guru/widgets/volume_validation_sheet.dart';

import 'workout_logger_test.dart' show seedWorkout;

void main() {
  final openedLogs = <DayKey?>[];

  void sizeScreen(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<AppDatabase> showPlan(WidgetTester tester, double width) async {
    openedLogs.clear();
    sizeScreen(tester, Size(width, 650));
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

  Future<AppDatabase> showSeededPlan(
    WidgetTester tester,
    Size size, {
    bool tabBar = false,
  }) async {
    sizeScreen(tester, size);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await seedWorkout(db);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp(
          home: Scaffold(
            body: MesoScreen(onOpenLog: (_) {}),
            bottomNavigationBar: tabBar
                ? SGTabBar(currentIndex: 1, onTabChanged: (_) {})
                : null,
          ),
        ),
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

      await openWeek(tester, 'Week 1 options');
      await tester.tap(find.text('Delete week'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete week').last);
      await tester.pumpAndSettle();
      expect((await saved()).numWeeks, 1);

      await openWeek(tester, 'Week 1 options');
      expect(find.text('Delete week'), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await disposePlan(tester);
    });
  }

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
    tester.view.physicalSize = const Size(393, 1600);
    await tester.pumpAndSettle();
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(find.byType(DayProgramEditor), findsOneWidget);
    await disposePlan(tester);
  });

  group('plan actions', () {
    setUpAll(() async {
      final manrope = FontLoader('Manrope')
        ..addFont(rootBundle.load('assets/fonts/Manrope.ttf'));
      await manrope.load();
    });

    const labels = ['Plans', 'Check volume', "Today's session"];

    Finder action(String label) => find.widgetWithText(SGButton, label);

    List<Rect> actionRects(WidgetTester tester) => [
      for (final label in labels) tester.getRect(action(label)),
    ];

    void expectReadableTargets(WidgetTester tester, double width) {
      for (final label in labels) {
        final rect = tester.getRect(action(label));
        expect(rect.height, greaterThanOrEqualTo(44), reason: label);
        expect(rect.width, greaterThanOrEqualTo(44), reason: label);
        expect(rect.left, greaterThanOrEqualTo(20), reason: label);
        expect(rect.right, lessThanOrEqualTo(width - 20), reason: label);
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(of: action(label), matching: find.text(label)),
        );
        for (final word in RegExp(r'\S+').allMatches(label)) {
          final boxes = paragraph.getBoxesForSelection(
            TextSelection(baseOffset: word.start, extentOffset: word.end),
          );
          expect(boxes, hasLength(1), reason: '$label: ${word[0]}');
        }
      }
      expect(tester.takeException(), isNull);
    }

    void expectOneRow(WidgetTester tester) {
      final [plans, volume, today] = actionRects(tester);
      expect(volume.center.dy, plans.center.dy);
      expect(today.center.dy, plans.center.dy);
      expect(plans.right, lessThan(volume.left));
      expect(volume.right, lessThan(today.left));
    }

    void expectTodayOnItsOwnLine(WidgetTester tester) {
      final [plans, volume, today] = actionRects(tester);
      expect(volume.center.dy, plans.center.dy);
      expect(plans.right, lessThan(volume.left));
      expect(today.top, greaterThan(max(plans.bottom, volume.bottom)));
      expect(today.width, greaterThan(plans.width + volume.width));
    }

    for (final view in ['Calendar', 'Timeline']) {
      testWidgets('share one fixed row in the $view view', (tester) async {
        final db = await showSeededPlan(tester, const Size(393, 852));
        final meso = await db.select(db.mesocycles).getSingle();
        await db.setMesoNumWeeks(meso.id, 16);
        await tester.tap(find.text(view));
        await tester.pumpAndSettle();
        expectOneRow(tester);
        expectReadableTargets(tester, 393);
        final before = actionRects(tester);
        final heading = find.textContaining('TRAINING PLAN');
        final headingStart = tester.getTopLeft(heading).dy;
        await tester.dragFrom(const Offset(10, 500), const Offset(0, -300));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(heading).dy, lessThan(headingStart));
        expect(actionRects(tester), before);
        await disposePlan(tester);
      });
    }

    testWidgets('replace the header controls on phones', (tester) async {
      final db = await showSeededPlan(tester, const Size(393, 852));
      final meso = await db.select(db.mesocycles).getSingle();
      expect(find.byTooltip('Validate training volume'), findsNothing);
      expect(
        find.ancestor(of: find.text(meso.name), matching: find.byType(InkWell)),
        findsNothing,
      );

      await tester.tap(action('Plans'));
      await tester.pumpAndSettle();
      expect(find.byType(MesoSwitcher), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      await tester.tap(action('Check volume'));
      await tester.pumpAndSettle();
      expect(find.byType(VolumeValidationSheet), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await disposePlan(tester);
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('wrap at 320 px with $scale text', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await showSeededPlan(tester, const Size(320, 700));
        expectTodayOnItsOwnLine(tester);
        expectReadableTargets(tester, 320);
        final [plans, _, today] = actionRects(tester);
        expect(today.top - plans.bottom, 8 * scale);
        await disposePlan(tester);
      });
    }

    Finder planScroll() => find.byType(SingleChildScrollView).first;

    Finder inPlanScroll(Finder finder) =>
        find.descendant(of: planScroll(), matching: finder);

    Future<void> showPlanAboveTabs(
      WidgetTester tester,
      Size size,
      double scale,
      String view,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await showSeededPlan(tester, size, tabBar: true);
      await tester.ensureVisible(find.text(view));
      await tester.pumpAndSettle();
      await tester.tap(find.text(view));
      await tester.pumpAndSettle();
    }

    Future<void> expectReachable(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      expect(finder.hitTestable(), findsOneWidget);
    }

    for (final view in ['Calendar', 'Timeline']) {
      for (final (size, scale) in [
        (const Size(393, 852), 1.0),
        (const Size(393, 852), 2.0),
        (const Size(320, 568), 1.0),
        (const Size(320, 568), 1.3),
      ]) {
        testWidgets('stay fixed at $size with $scale text in $view', (
          tester,
        ) async {
          await showPlanAboveTabs(tester, size, scale, view);
          for (final label in labels) {
            expect(inPlanScroll(action(label)), findsNothing);
            expect(action(label).hitTestable(), findsOneWidget);
          }
          expectReadableTargets(tester, size.width);
          await disposePlan(tester);
        });
      }

      for (final (size, scale) in [
        (const Size(568, 320), 1.0),
        (const Size(568, 320), 2.0),
        (const Size(320, 568), 2.0),
        (const Size(320, 568), 3.1),
      ]) {
        testWidgets('follow the plan at $size with $scale text in $view', (
          tester,
        ) async {
          await showPlanAboveTabs(tester, size, scale, view);
          expect(
            tester.getSize(planScroll()).height,
            greaterThanOrEqualTo(200),
          );
          await expectReachable(
            tester,
            find.bySemanticsLabel('Week 1 options'),
          );
          for (final label in labels) {
            expect(inPlanScroll(action(label)), findsOneWidget);
            await expectReachable(tester, action(label));
          }
          expectReadableTargets(tester, size.width);
          await disposePlan(tester);
        });
      }
    }

    testWidgets('take a line each rather than breaking a word', (tester) async {
      await showPlanAboveTabs(tester, const Size(320, 568), 3.1, 'Calendar');
      final [plans, volume, today] = actionRects(tester);
      expect(volume.top, greaterThan(plans.bottom));
      expect(today.top, greaterThan(volume.bottom));
      for (final rect in [plans, volume, today]) {
        expect(rect.width, 280);
      }
      await disposePlan(tester);
    });

    for (final width in [900.0, 1100.0]) {
      testWidgets('stay in the header on a $width px screen', (tester) async {
        final db = await showSeededPlan(tester, Size(width, 844));
        final meso = await db.select(db.mesocycles).getSingle();
        expect(find.byTooltip('Validate training volume'), findsOneWidget);
        expect(
          find.ancestor(
            of: find.text(meso.name),
            matching: find.byType(InkWell),
          ),
          findsOneWidget,
        );
        expect(action('Plans'), findsNothing);
        expect(action('Check volume'), findsNothing);
        expect(action("Today's session"), findsOneWidget);
        await disposePlan(tester);
      });
    }
  });
}
