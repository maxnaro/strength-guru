import 'dart:math' show min;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/services/workout_layout.dart';
import 'package:strength_guru/theme/tokens.dart';
import 'package:strength_guru/widgets/set_target.dart';
import 'package:strength_guru/widgets/workout_exercise_list.dart';

ExerciseSlotWithExercise exercise(int index, [String? name]) =>
    ExerciseSlotWithExercise(
      ExerciseSlot(
        id: 'slot-$index',
        mesocycleId: 'plan',
        exerciseId: 'exercise-$index',
      ),
      Exercise(
        id: 'exercise-$index',
        name: name ?? 'Exercise ${index + 1}',
        group: 'chest',
      ),
    );

SetEntry savedSet(int slot, int index) => SetEntry(
  id: 'saved-$slot-$index',
  sessionId: 'session',
  exerciseId: 'exercise-$slot',
  slotId: 'slot-$slot',
  setIndex: index,
  weight: 40,
  reps: 9,
  rir: 1,
  done: true,
);

class ListHarness {
  ListHarness(this.tester);

  final WidgetTester tester;
  final chosen = <(String, int?)>[];
  final drafts = <(String, int), SetInput>{};
  Map<String, List<SetEntry>> entries = {};
  List<ExerciseSlotWithExercise> items = [
    for (var i = 0; i < 10; i++) exercise(i),
  ];
  int selected = 0;
  double width = 393;
  double height = 132;
  double scale = 1;
  bool reduced = false;

  Future<void> show() {
    tester.view.physicalSize = Size(width, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: reduced,
          ),
          child: child!,
        ),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: height,
                maxWidth: width - 2 * workoutInset(width),
              ),
              child: WorkoutExerciseList(
                items: items,
                entriesBySlot: entries,
                setCounts: {for (final item in items) item.slot.id: 3},
                drafts: drafts,
                selectedSlotId: 'slot-$selected',
                onSelect: (slotId, setIndex) => chosen.add((slotId, setIndex)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Rect get list => tester.getRect(find.byType(WorkoutExerciseList));

  double get offset => tester
      .state<ScrollableState>(find.byType(Scrollable).last)
      .position
      .pixels;

  void expectVisible(String name) {
    final row = tester.getRect(find.text(name));
    expect(row.top, greaterThanOrEqualTo(list.top), reason: name);
    expect(row.bottom, lessThanOrEqualTo(list.bottom), reason: name);
  }
}

void main() {
  setUpAll(() async {
    final manrope = FontLoader('Manrope')
      ..addFont(rootBundle.load('assets/fonts/Manrope.ttf'));
    await manrope.load();
  });

  testWidgets('keeps plan order and marks only the selected exercise', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final harness = ListHarness(tester)
      ..height = 440
      ..selected = 2
      ..entries = {
        'slot-1': [savedSet(1, 0)],
        'slot-3': [for (var i = 0; i < 3; i++) savedSet(3, i)],
      };
    await harness.show();
    final tops = [
      for (final item in harness.items)
        tester.getTopLeft(find.text(item.name)).dy,
    ];
    expect(tops, [...tops]..sort());
    expect(harness.list.height, 440);
    expect(find.text('1 / 3'), findsOneWidget);
    expect(find.text('3 / 3'), findsOneWidget);

    SemanticsNode row(String label) =>
        tester.getSemantics(find.bySemanticsLabel(label));
    expect(
      row('Exercise 3, 0 of 3 sets'),
      isSemantics(isSelected: true, isButton: true, hasTapAction: true),
    );
    expect(row('Exercise 2, 1 of 3 sets'), isSemantics(isSelected: false));
    expect(
      row('Exercise 4, 3 of 3 sets, Complete'),
      isSemantics(isSelected: false),
    );
    semantics.dispose();
  });

  testWidgets('opens on the ninth of ten without animating', (tester) async {
    final harness = ListHarness(tester)..selected = 8;
    await harness.show();
    harness.expectVisible('Exercise 9');
    expect(harness.list.height, 132);
    expect(tester.hasRunningAnimations, isFalse);
  });

  for (final reduced in [false, true]) {
    testWidgets('follows the selection (reduced motion: $reduced)', (
      tester,
    ) async {
      final harness = ListHarness(tester)..reduced = reduced;
      await harness.show();
      expect(harness.offset, 0);
      harness.selected = 8;
      await harness.show();
      await tester.pump();
      expect(tester.hasRunningAnimations, !reduced);
      await tester.pumpAndSettle();
      harness.expectVisible('Exercise 9');
      harness.selected = 0;
      await harness.show();
      await tester.pumpAndSettle();
      harness.expectVisible('Exercise 1');
    });
  }

  testWidgets('keeps the selection visible when its space shrinks', (
    tester,
  ) async {
    final harness = ListHarness(tester)
      ..height = 264
      ..selected = 5;
    await harness.show();
    expect(harness.offset, 0);
    harness.height = 88;
    await harness.show();
    await tester.pump();
    harness.expectVisible('Exercise 6');
  });

  testWidgets('a rebuild leaves the list where it was scrolled', (
    tester,
  ) async {
    final harness = ListHarness(tester);
    await harness.show();
    await tester.drag(find.text('Exercise 2'), const Offset(0, -200));
    await tester.pumpAndSettle();
    final scrolled = harness.offset;
    expect(scrolled, greaterThan(0));
    await harness.show();
    await tester.pumpAndSettle();
    expect(harness.offset, scrolled);
  });

  testWidgets('follows the exercise when another takes its place', (
    tester,
  ) async {
    final harness = ListHarness(tester);
    await harness.show();
    await tester.drag(find.text('Exercise 2'), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(harness.offset, greaterThan(0));
    harness
      ..items = [exercise(20), ...harness.items.skip(1)]
      ..selected = 20;
    await harness.show();
    await tester.pumpAndSettle();
    harness.expectVisible('Exercise 21');
  });

  testWidgets('returns to the current exercise for sets but not for drafts', (
    tester,
  ) async {
    final harness = ListHarness(tester);
    Future<void> scrollAway() async {
      await tester.drag(
        find.byType(WorkoutExerciseList),
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      expect(harness.offset, greaterThan(0));
    }

    await harness.show();
    await scrollAway();
    final scrolled = harness.offset;
    harness.drafts[('slot-0', 0)] = (weight: '30', reps: '', rir: '');
    await harness.show();
    await tester.pumpAndSettle();
    expect(harness.offset, scrolled);

    for (final saved in [1, 2, 1]) {
      harness.entries = {
        'slot-0': [for (var i = 0; i < saved; i++) savedSet(0, i)],
      };
      await harness.show();
      await tester.pumpAndSettle();
      harness.expectVisible('Exercise 1');
      await scrollAway();
    }
  });

  testWidgets('takes only the height its exercises need', (tester) async {
    final harness = ListHarness(tester)
      ..items = [exercise(0), exercise(1)]
      ..height = double.infinity;
    await harness.show();
    expect(harness.list.height, 88);
  });

  testWidgets('a tap resumes the draft, then the first open set, then none', (
    tester,
  ) async {
    final harness = ListHarness(tester)
      ..items[1] = exercise(1, 'Dumbbell Press')
      ..entries = {
        'slot-1': [savedSet(1, 0)],
        'slot-2': [savedSet(2, 0)],
        'slot-0': [for (var set = 0; set < 3; set++) savedSet(0, set)],
      }
      ..drafts[('slot-1', 0)] = (weight: '27.5', reps: '7', rir: '1');
    await harness.show();
    expect(
      find.text('Unsaved edit · 27.5 kg/hand · 7 reps · 1 RIR'),
      findsOneWidget,
    );
    await tester.tap(find.text('Dumbbell Press'));
    await tester.tap(find.text('Exercise 3'));
    harness.drafts[('slot-2', 2)] = (weight: '', reps: '', rir: '');
    await tester.tap(find.text('Exercise 3'));
    await tester.tap(find.text('Exercise 1'));
    expect(harness.chosen, [
      ('slot-1', 0),
      ('slot-2', 1),
      ('slot-2', 2),
      ('slot-0', null),
    ]);
    await harness.show();
    expect(find.text('Draft'), findsOneWidget);
  });

  testWidgets('the selected exercise leaves its draft to the fields', (
    tester,
  ) async {
    final harness = ListHarness(tester)
      ..drafts[('slot-0', 0)] = (weight: '30', reps: '', rir: '');
    await harness.show();
    expect(find.textContaining('Draft'), findsNothing);
  });

  for (final width in [320.0, 393.0]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('names and drafts are readable at $width px and $scale', (
        tester,
      ) async {
        const longName = 'Dumbbell Bulgarian Split Squat';
        const draft = 'Draft · 102.5 kg/hand · 12 reps · 2 RIR';
        final harness = ListHarness(tester)
          ..width = width
          ..scale = scale
          ..height = double.infinity
          ..items = [
            exercise(0, 'Barbell Shoulder Press'),
            exercise(1, longName),
            exercise(2, 'Cable Rear Delt Flyes'),
          ]
          ..drafts[('slot-1', 0)] = (weight: '102.5', reps: '12', rir: '2');
        await harness.show();
        expect(harness.list.height, moreOrLessEquals(3 * 44 * scale));
        for (final text in [
          'Barbell Shoulder Press',
          longName,
          'Cable Rear Delt Flyes',
          draft,
        ]) {
          final paragraph = tester.renderObject<RenderParagraph>(
            find.text(text),
          );
          expect(paragraph.didExceedMaxLines, isFalse, reason: text);
          expect(
            paragraph.size.height,
            lessThanOrEqualTo(min(44 * scale, harness.list.height)),
          );
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
}
