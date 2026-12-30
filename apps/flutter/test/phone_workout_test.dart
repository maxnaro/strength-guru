import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/log_screen.dart';
import 'package:strength_guru/services/reserved_height.dart';
import 'package:strength_guru/theme/app_shell.dart';
import 'package:strength_guru/widgets/day_control.dart';
import 'package:strength_guru/widgets/logging_area.dart';
import 'package:strength_guru/widgets/phone_rest_day.dart';
import 'package:strength_guru/widgets/saved_sets_row.dart';
import 'package:strength_guru/widgets/sync_status.dart';
import 'package:strength_guru/widgets/workout_exercise_list.dart';

import 'phone_harness.dart';

void expectNothingCutOff(WidgetTester tester) {
  for (final element in find.byType(RichText).evaluate()) {
    final paragraph = element.renderObject! as RenderParagraph;
    expect(
      paragraph.didExceedMaxLines,
      isFalse,
      reason: paragraph.text.toPlainText(),
    );
  }
  expect(tester.takeException(), isNull);
}

void main() {
  setUpAll(loadManrope);

  testWidgets('logging leaves the button and the list in place', (
    tester,
  ) async {
    final harness = PhoneHarness(tester);
    await harness.open();
    final logButton = tester.getRect(button('Log set 1'));
    final row = harness.exerciseRow;
    expect(tester.getRect(find.text('0 / 18')).right, closeTo(373, 1));
    final savedSets = tester.getRect(find.byType(SavedSetsRow));
    expect(
      savedSets.top - tester.getRect(find.byType(WorkoutExerciseList)).bottom,
      8,
    );
    expect(tester.getRect(find.byType(LoggingArea)).top - savedSets.bottom, 8);
    expectNothingCutOff(tester);
    for (var set = 1; set <= 4; set++) {
      expect(tester.getRect(button('Log set $set')), logButton);
      expect(harness.exerciseRow, row);
      await harness.log(set);
      expectNothingCutOff(tester);
    }
    expect(find.text('Set 1 of 2'), findsOneWidget);
    expect(tester.getRect(button('Log set 1')), logButton);
    expect(harness.exerciseRow, row);
    expect(find.text('4 / 18'), findsOneWidget);
    await harness.close();
  });

  testWidgets('workout actions are within reach of a thumb', (tester) async {
    final harness = PhoneHarness(tester);
    await harness.open();
    await harness.log(1);
    for (final control in [
      button('Skip rest'),
      find.byTooltip('Exercise actions for Dips'),
      field('Weight (kg)'),
      field('Reps'),
      field('RIR'),
      button('Log set 2'),
      find.byTooltip('Previous day'),
      button('Mon · Week 1'),
      find.byTooltip('Next day'),
    ]) {
      final rect = tester.getRect(control);
      expect(rect.top, greaterThanOrEqualTo(426), reason: '$control');
      expect(rect.width, greaterThanOrEqualTo(44), reason: '$control');
      expect(rect.height, greaterThanOrEqualTo(44), reason: '$control');
    }
    await harness.close();
  });

  testWidgets('a finished exercise leads to the first open set in the plan', (
    tester,
  ) async {
    final harness = PhoneHarness(tester);
    await harness.open();
    await harness.log(1);
    await harness.tap(find.text('Barbell Shoulder Press'));
    await harness.log(1);
    await harness.log(2);
    expect(find.text('Set 2 of 4'), findsOneWidget);
    expect(exerciseMenu('Dips'), findsOneWidget);
    await harness.close();
  });

  for (final (name, exercise, finished) in [
    ('mid-workout', 'Barbell Shoulder Press', ['Barbell Shoulder Press']),
    ('in a complete workout', 'Cable Chest Flyes', exercises.keys.toList()),
  ]) {
    final sets = exercises[exercise]!;
    final complete = finished.length == exercises.length;

    Future<PhoneHarness> openFinished(WidgetTester tester) async {
      final harness = PhoneHarness(tester);
      await harness.open(finished: finished);
      await harness.choose(exercise);
      return harness;
    }

    void expectFinished(WidgetTester tester) {
      expect(find.text('All sets done'), findsOneWidget);
      expect(find.byTooltip('Exercise actions for $exercise'), findsOneWidget);
      expect(savedSet(1), findsOneWidget);
      expect(tester.getSize(find.byType(LoggingArea)).height, 248);
      expectNothingCutOff(tester);
    }

    testWidgets('a finished exercise $name takes another set', (tester) async {
      final harness = await openFinished(tester);
      expectFinished(tester);
      await harness.chooseAction(exercise, 'Add set');
      expect(find.text('Set ${sets + 1} of ${sets + 1}'), findsOneWidget);
      expect(exerciseMenu(exercise), findsOneWidget);
      await harness.tap(find.byTooltip('Exercise actions for $exercise'));
      await harness.tap(find.text('Remove extra set'));
      expectFinished(tester);

      await harness.chooseAction(exercise, 'Add set');
      await harness.log(sets + 1);
      expect(
        button('$exercise, ${sets + 1} of ${sets + 1} sets, Complete'),
        findsOneWidget,
      );
      if (!complete) {
        expect(exerciseMenu('Dips'), findsOneWidget);
        await harness.choose(exercise);
      }
      expectFinished(tester);
      expect(savedSet(sets + 1), findsOneWidget);
      await harness.close();
    });

    testWidgets('an added set of an exercise $name keeps its form', (
      tester,
    ) async {
      final harness = await openFinished(tester);
      await harness.chooseAction(exercise, 'Add set');
      await tester.enterText(field('Reps'), '7');
      await harness.deleteSet(exercise, 0);
      await harness.settle();
      expect(savedSet(1), findsNothing);
      expect(find.text('Set ${sets + 1} of ${sets + 1}'), findsOneWidget);
      expect(tester.widget<TextField>(field('Reps')).controller!.text, '7');
      await harness.close();
    });

    testWidgets('an exercise $name with an added set takes one more', (
      tester,
    ) async {
      final harness = PhoneHarness(tester);
      await harness.open(finished: finished);
      await harness.logSet(harness.day, exercise, sets);
      await harness.settle();
      await harness.choose(exercise);
      await harness.chooseAction(exercise, 'Add set');
      expect(find.text('Set ${sets + 2} of ${sets + 2}'), findsOneWidget);
      await harness.close();
    });

    testWidgets('a finished exercise $name can be swapped', (tester) async {
      final harness = await openFinished(tester);
      await harness.chooseAction(exercise, 'Swap $exercise');
      expect(harness.route.panel, 'swap');
      expect(harness.route.panelSlot, await harness.slotOf(exercise));
      await harness.tap(find.byTooltip('Back'));
      expect(harness.route.panel, isNull);
      expectFinished(tester);
      await harness.close();
    });

    testWidgets('editing a finished exercise $name stays on it', (
      tester,
    ) async {
      final harness = await openFinished(tester);
      await harness.tap(savedSet(1));
      expect(find.text('Edit set 1'), findsOneWidget);
      await harness.tap(button('Cancel'));
      expectFinished(tester);

      await harness.tap(savedSet(1));
      await tester.enterText(field('Reps'), '9');
      await harness.save('Save set 1');
      expectFinished(tester);
      expect(button('Set 1, 32 kilograms, 9 reps, 3 RIR. Edit.'), findsOne);

      await harness.tap(savedSet(sets));
      await harness.tap(button('Delete saved set $sets'));
      await harness.tap(find.text('Delete set'));
      expect(find.text('Set $sets of $sets'), findsOneWidget);
      expect(exerciseMenu(exercise), findsOneWidget);
      await harness.log(sets);
      expect(exerciseMenu(complete ? exercise : 'Dips'), findsOneWidget);
      await harness.close();
    });

    testWidgets('deleting an added set of an exercise $name stays on it', (
      tester,
    ) async {
      final harness = PhoneHarness(tester);
      await harness.open(finished: finished);
      await harness.logSet(harness.day, exercise, sets);
      await harness.settle();
      await harness.choose(exercise);
      await harness.tap(savedSet(sets + 1));
      await harness.tap(button('Delete saved set ${sets + 1}'));
      await harness.tap(find.text('Delete set'));
      expectFinished(tester);
      await harness.close();
    });
  }

  for (final (name, unfinished) in [
    ('an open exercise', 1),
    ('a finished exercise', null),
  ]) {
    testWidgets('each added set on $name adds one', (tester) async {
      final harness = PhoneHarness(tester);
      await harness.open(finished: ['Dips']);
      if (unfinished != null) await harness.deleteSet('Dips', unfinished);
      await harness.settle();
      await harness.choose('Dips');
      for (final sets in [5, 6]) {
        await harness.chooseAction('Dips', 'Add set');
        expect(
          find.text('Set ${(unfinished ?? 4) + 1} of $sets'),
          findsOneWidget,
        );
      }
      await harness.close();
    });
  }

  testWidgets('an added set follows a set saved beyond the plan', (
    tester,
  ) async {
    final harness = PhoneHarness(tester);
    await harness.open(finished: ['Dips']);
    await harness.deleteSet('Dips', 1);
    await harness.logSet(harness.day, 'Dips', 4);
    await harness.settle();
    await harness.choose('Dips');
    expect(find.text('Set 2 of 5'), findsOneWidget);
    await harness.chooseAction('Dips', 'Add set');
    expect(find.text('Set 2 of 6'), findsOneWidget);
    await harness.close();
  });

  testWidgets('a desktop set follows a set saved beyond the plan', (
    tester,
  ) async {
    final harness = PhoneHarness(tester);
    await harness.open(size: const Size(1200, 1000), finished: exercises.keys);
    await harness.logSet(harness.day, 'Dips', 4);
    await harness.settle();
    expect(button('Log set 6'), findsNothing);
    await harness.tap(find.byType(PopupMenuButton<VoidCallback>).first);
    await harness.tap(find.text('Add set'));
    expect(button('Log set 6'), findsOneWidget);
    await harness.close();
  });

  test('a conflict is not hidden by a later queued edit', () {
    const conflict = {'resource': 'set:a', 'state': 'conflict'};
    const queued = {'resource': 'set:a', 'state': 'pending'};
    const other = {'resource': null, 'state': 'conflict'};
    for (final rows in [
      [conflict, queued, other],
      [queued, conflict],
    ]) {
      expect(setSyncStates(rows), {'set:a': SetSync.conflict});
    }
    expect(setSyncStates([queued]), {'set:a': SetSync.queued});
  });

  for (final added in [false, true]) {
    testWidgets('${added ? 'an added' : 'a planned'} set that completes the '
        'workout stays on the exercise the app chose', (tester) async {
      const last = 'Cable Rear Delt Flyes';
      final harness = PhoneHarness(tester);
      await harness.open(finished: exercises.keys);
      await harness.deleteSet(last, 2);
      await harness.settle();
      expect(harness.route.set, isNull);
      if (added) await harness.chooseAction(last, 'Add set');
      expect(harness.route.set, isNull);
      await harness.log(3);
      if (added) await harness.log(4);
      expect(find.text('All sets done'), findsOneWidget);
      expect(exerciseMenu(last), findsOneWidget);
      await harness.close();
    });
  }

  testWidgets('a set removed by sync can still be confirmed for deletion', (
    tester,
  ) async {
    final harness = PhoneHarness(tester);
    await harness.open();
    await harness.log(1);
    await harness.tap(savedSet(1));
    await harness.tap(button('Delete saved set 1'));
    await harness.db.delete(harness.db.setEntries).go();
    await harness.settle();
    await harness.tap(find.text('Delete set'));
    expect(tester.takeException(), isNull);
    expect(find.text('Set 1 of 4'), findsOneWidget);
    await harness.close();
  });

  testWidgets('an imported day mentions sync only when it matters', (
    tester,
  ) async {
    final sync = FakeSync();
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => unawaited(db.close()));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(db),
          syncClientProvider.overrideWithValue(sync),
        ],
        child: AppShell(
          home: Scaffold(
            body: PhoneRestDay(
              history: [
                SetEntry(
                  id: 'set',
                  sessionId: 'session',
                  exerciseId: 'press',
                  setIndex: 0,
                  weight: 40,
                  reps: 9,
                  rir: 1,
                  loggedAt: DateTime(2026, 12, 20),
                  done: true,
                ),
              ],
              onNextTrainingDay: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Imported sets'), findsOneWidget);
    final status = find.descendant(
      of: find.byType(SyncStatus),
      matching: find.byType(InkWell),
    );
    expect(status, findsNothing);
    for (final (connected, pending, conflicts, label) in [
      (false, 0, 0, 'Offline'),
      (true, 2, 0, '2 pending'),
      (true, 0, 1, '1 conflict'),
    ]) {
      sync
        ..connected = connected
        ..pending = pending
        ..conflicts = conflicts
        ..events.add(null);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text(label), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the arrows, the picker and a swipe change the day', (
    tester,
  ) async {
    final harness = PhoneHarness(tester);
    await harness.open();
    IconButton arrow(String tooltip) => tester.widget(
      find.ancestor(
        of: find.byTooltip(tooltip),
        matching: find.byType(IconButton),
      ),
    );
    expect(arrow('Previous day').onPressed, isNull);
    await harness.tap(find.byTooltip('Next day'));
    expect(harness.shownDay, (0, 1));
    expect(find.text('Rest day'), findsOneWidget);
    expect(find.text('Tue · Week 1'), findsOneWidget);
    await harness.tap(find.byTooltip('Previous day'));
    expect(find.text('Mon · Week 1'), findsOneWidget);

    await tester.fling(find.text('Dips').first, const Offset(-300, 0), 1200);
    await harness.settle();
    expect(find.text('Tue · Week 1'), findsOneWidget);

    await harness.tap(find.text('Tue · Week 1'));
    expect(find.text('Change day'), findsOneWidget);
    final showsToday = DateTime.now().weekday == DateTime.tuesday;
    expect(find.text('Today'), showsToday ? findsNothing : findsOneWidget);
    await harness.tap(find.text('WEEK 2'));
    await harness.tap(find.text('Tue · Week 2'));
    await harness.tap(find.bySemanticsLabel(RegExp('^Sun, ')));
    expect(harness.shownDay, (1, 6));
    expect(arrow('Next day').onPressed, isNull);
    expect(arrow('Previous day').onPressed, isNotNull);
    await harness.close();
  });

  testWidgets('several taps on an arrow move as many days', (tester) async {
    final harness = PhoneHarness(tester);
    await harness.open();
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byTooltip('Next day'));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await harness.settle();
    expect(harness.shownDay, (0, 3));
    expect(button('Log set 1'), findsOneWidget);
    await harness.close();
  });

  testWidgets('dragging saved sets stays on the day', (tester) async {
    final harness = PhoneHarness(tester);
    await harness.open();
    await harness.log(1);
    await harness.log(2);
    await tester.fling(find.byType(SavedSetsRow), const Offset(-300, 0), 1200);
    await harness.settle();
    expect(harness.shownDay, (0, 0));
    await harness.close();
  });

  testWidgets('the keyboard leaves room for the logging area', (tester) async {
    final harness = PhoneHarness(tester);
    await harness.open();
    await tester.showKeyboard(field('Reps'));
    await harness.setKeyboard(keyboard);
    expect(find.byType(DayControl), findsNothing);
    expect(find.byType(SavedSetsRow), findsNothing);
    expect(
      tester.getRect(button('Log set 1')).bottom,
      lessThanOrEqualTo(852 - keyboard),
    );
    expect(find.text('Dips'), findsNWidgets(2));
    expectNothingCutOff(tester);
    await harness.setKeyboard(0);
    expect(find.byType(DayControl), findsOneWidget);
    expect(find.byType(SavedSetsRow), findsOneWidget);
    await harness.close();
  });

  Future<void> expectFocusKept(
    WidgetTester tester,
    PhoneHarness harness,
    List<Future<void> Function()> changes,
  ) async {
    await tester.showKeyboard(field('Reps'));
    tester.testTextInput.enterText('7');
    await harness.settle();
    for (final (step, change) in changes.indexed) {
      await change();
      await harness.settle();
      final reps = tester.state<EditableTextState>(
        find.descendant(of: field('Reps'), matching: find.byType(EditableText)),
      );
      expect(reps.widget.focusNode.hasFocus, isTrue, reason: 'step $step');
      expect(reps.textEditingValue.text, '7', reason: 'step $step');
      expect(tester.testTextInput.isVisible, isTrue, reason: 'step $step');
      expect(tester.takeException(), isNull, reason: 'step $step');
      if (tester.view.physicalSize.width >= 900) continue;
      final visible =
          tester.view.physicalSize.height - tester.view.viewInsets.bottom;
      final rect = tester.getRect(field('Reps'));
      expect(rect.top, greaterThanOrEqualTo(0), reason: 'step $step');
      expect(rect.bottom, lessThanOrEqualTo(visible), reason: 'step $step');
    }
  }

  testWidgets('a small phone keeps the focused field above the keyboard', (
    tester,
  ) async {
    final harness = PhoneHarness(tester);
    await harness.open(size: smallPhone);
    await expectFocusKept(tester, harness, [
      () => harness.setKeyboard(keyboard),
      () async => expect(find.byType(WorkoutExerciseList), findsNothing),
      () => harness.setKeyboard(420),
      () => harness.setKeyboard(0),
    ]);
    await harness.close();
  });

  for (final portrait in const [phone, Size(430, 932)]) {
    testWidgets('turning a $portrait phone keeps the focused field', (
      tester,
    ) async {
      final harness = PhoneHarness(tester);
      await harness.open(size: portrait);
      await expectFocusKept(tester, harness, [
        () => harness.setKeyboard(keyboard),
        () async {
          tester.view.viewInsets = const FakeViewPadding(bottom: 180);
          harness.resize(portrait.flipped);
        },
        () async {
          tester.view.viewInsets = const FakeViewPadding(bottom: keyboard);
          harness.resize(portrait);
        },
        () => harness.setKeyboard(0),
      ]);
      await harness.close();
    });
  }

  testWidgets('a small phone trades the target cards for a target line', (
    tester,
  ) async {
    final harness = PhoneHarness(tester);
    await harness.open(size: smallPhone, week: 1, lastWeekLogged: true);
    expect(find.text('LAST SESSION'), findsNothing);
    expect(find.text('Target · 12 reps at 2 RIR'), findsOneWidget);
    expect(button('Log set 1').hitTestable(), findsOneWidget);
    expectNothingCutOff(tester);
    await harness.tap(find.byTooltip('Exercise actions for Dips'));
    await harness.tap(find.text('Why this target?'));
    expect(find.text('Dismiss'), findsOneWidget);
    await harness.close();
  });

  for (final (size, scale) in const [
    (Size(852, 393), 1.0),
    (Size(852, 393), 2.0),
    (smallPhone, 2.0),
    (phone, 2.0),
  ]) {
    testWidgets('every action can be scrolled to at $size and $scale', (
      tester,
    ) async {
      final harness = PhoneHarness(tester);
      await harness.open(size: size, textScale: scale);
      expect(tester.takeException(), isNull);
      for (final control in [
        find.text('Chest & Shoulders'),
        find.text('Barbell Shoulder Press'),
        find.byTooltip('Exercise actions for Dips'),
        field('Weight (kg)'),
        field('Reps'),
        field('RIR'),
        button('Log set 1'),
      ]) {
        await tester.ensureVisible(control.first);
        await harness.settle();
        expect(control.hitTestable(), findsWidgets, reason: '$control');
      }
      await harness.log(1);
      for (final control in [
        button('Skip rest'),
        button('Set 1, 12 reps, 2 RIR. Edit.'),
      ]) {
        await tester.ensureVisible(control);
        await harness.settle();
        expect(control.hitTestable(), findsOneWidget, reason: '$control');
      }
      expect(find.byTooltip('Next day').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await harness.close();
    });
  }

  testWidgets('choosing an exercise in landscape shows its fields', (
    tester,
  ) async {
    final harness = PhoneHarness(tester);
    await harness.open(size: phone.flipped);
    expect(field('Reps').hitTestable(), findsNothing);
    await harness.tap(find.text('Cable Chest Flyes'));
    expect(exerciseMenu('Cable Chest Flyes').hitTestable(), findsOneWidget);
    expect(field('Reps').hitTestable(), findsOneWidget);
    await harness.close();
  });

  testWidgets('the header mentions sync only when it matters', (tester) async {
    final sync = FakeSync();
    final harness = PhoneHarness(tester)..sync = sync;
    await harness.open();
    final status = find.descendant(
      of: find.byType(SyncStatus),
      matching: find.byType(InkWell),
    );
    expect(status, findsNothing);
    for (final (connected, pending, conflicts, label) in [
      (false, 0, 0, 'Offline'),
      (true, 2, 0, '2 pending'),
      (true, 0, 1, '1 conflict'),
    ]) {
      sync
        ..connected = connected
        ..pending = pending
        ..conflicts = conflicts
        ..events.add(null);
      await harness.settle();
      expect(find.text(label), findsOneWidget);
      expect(tester.getSize(status).height, greaterThanOrEqualTo(44));
      expectNothingCutOff(tester);
    }
    await harness.tap(status);
    expect(find.text('Sync and pending changes'), findsOneWidget);
    Navigator.pop(tester.element(find.text('Sync and pending changes')));
    await harness.settle();
    sync
      ..conflicts = 0
      ..events.add(null);
    await harness.settle();
    expect(status, findsNothing);
    await harness.close();
  });

  testWidgets('the target card opens a suggestion that can be dismissed', (
    tester,
  ) async {
    final harness = PhoneHarness(tester);
    await harness.open();
    final hint = find.byIcon(Icons.lightbulb_outline);
    expect(hint, findsNothing);
    await harness.tap(find.text('TARGET'));
    expect(find.text('Why this target?'), findsNothing);
    await harness.close();

    await harness.open(week: 1, lastWeekLogged: true);
    expect(hint, findsOneWidget);
    expectNothingCutOff(tester);
    await harness.tap(find.text('TARGET'));
    expect(find.text('Why this target?'), findsOneWidget);
    await harness.tap(find.text('Dismiss'));
    expect(find.text('Dismiss'), findsNothing);

    await harness.tap(find.text('TARGET'));
    expect(find.text('Dismiss'), findsNothing);
    await harness.tap(find.text('Show suggestion'));
    expect(find.text('Dismiss'), findsOneWidget);
    await harness.close();
  });

  testWidgets('a rest day leads on and keeps the day control', (tester) async {
    final harness = PhoneHarness(tester);
    await harness.open(weekday: 1);
    expect(find.text('Rest day'), findsOneWidget);
    expect(find.text('Tue · Week 1'), findsOneWidget);
    expect(button('Log set 1'), findsNothing);
    final next = tester.getRect(find.text('Next training day'));
    expect(next.top, greaterThan(426));
    expect(next.bottom, lessThan(tester.getRect(find.byType(DayControl)).top));
    await harness.tap(find.text('Next training day'));
    expect(harness.shownDay, (0, 3));
    await harness.close();
  });

  testWidgets('the space for messages follows the logging area', (
    tester,
  ) async {
    final harness = PhoneHarness(tester);
    await harness.open();
    double height() => ProviderScope.containerOf(
      tester.element(find.byType(LogScreen)),
    ).read(loggingAreaHeightProvider);
    expect(height(), 248);
    await harness.tap(find.byTooltip('Next day'));
    expect(height(), 0);
    await harness.tap(find.byTooltip('Previous day'));
    expect(height(), 248);
    harness.resize(phone.flipped);
    await harness.settle();
    expect(height(), 0);
    harness.resize(phone);
    await harness.settle();
    expect(height(), 248);
    harness.navigate(
      harness.route.openPanel(
        'swap',
        harness.day,
        await harness.slotOf('Dips'),
      ),
    );
    await harness.settle();
    expect(height(), 0);
    await harness.close();
  });

  testWidgets('a wide layout opens a finished exercise for editing', (
    tester,
  ) async {
    final harness = PhoneHarness(tester);
    await harness.open(
      size: const Size(1100, 900),
      finished: ['Barbell Shoulder Press'],
    );
    for (final leave in ['Cancel', 'Save changes']) {
      await harness.tap(find.text('Barbell Shoulder Press'));
      expect(find.text('Edit set 1'), findsOneWidget);
      await harness.save(leave);
      expect(find.text('Log set 1'), findsOneWidget);
      expect(find.text('Dips'), findsNWidgets(2));
    }
    await harness.close();
  });

  for (final width in [900.0, 1100.0]) {
    testWidgets('the wide layout stays as it was at $width px', (tester) async {
      final harness = PhoneHarness(tester);
      await harness.open(size: Size(width, 900));
      expect(find.byType(DayControl), findsNothing);
      expect(find.byType(WorkoutExerciseList), findsNothing);
      expect(find.text('WEEK 1 · Monday'), findsOneWidget);
      expect(find.text('0 / 18 sets'), findsOneWidget);
      expect(find.text('CURRENT EXERCISE'), findsOneWidget);
      expect(find.text('ACTUAL'), findsOneWidget);
      expect(find.text(compoundIdle), findsOneWidget);
      expect(
        find.text(width < 1025 ? 'OTHER EXERCISES' : '+ Add exercise'),
        findsOneWidget,
      );
      await harness.close();
    });
  }
}
