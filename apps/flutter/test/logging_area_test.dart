import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/default_exercises.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/services/guidance_dismissal.dart';
import 'package:strength_guru/services/rest_settings.dart';
import 'package:strength_guru/services/rest_timer.dart';
import 'package:strength_guru/services/workout_layout.dart';
import 'package:strength_guru/theme/groups.dart';
import 'package:strength_guru/theme/tokens.dart';
import 'package:strength_guru/widgets/logging_area.dart';
import 'package:strength_guru/widgets/set_target.dart';

const day = DayKey('plan', 0, 0);
const longName = 'Barbell Shoulder Press';
const repsError = 'Enter a whole number of reps between 1 and 50.';

SetEntry savedSet(int index) => SetEntry(
  id: 'saved-$index',
  sessionId: 'session',
  exerciseId: 'press',
  setIndex: index,
  weight: 40,
  reps: 9,
  rir: 1,
  loggedAt: DateTime(2026, 12, 20),
  done: true,
);

class AreaHarness {
  AreaHarness(this.tester);

  final WidgetTester tester;
  final calls = <String>[];
  final drafts = <(String, int), SetInput>{};
  double width = 393;
  double scale = 1;
  bool enabled = true;
  bool scrolling = false;
  bool showTarget = false;
  bool perHand = false;
  bool done = false;
  bool removable = false;
  String slotId = 'slot';
  String name = longName;
  int setIndex = 0;
  SetEntry? saved;
  Object? logError;
  Completer<void>? saving;
  DayKey shownDay = day;

  Future<void> show() async {
    tester.view.physicalSize = Size(width, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        key: ValueKey(enabled),
        overrides: [
          restTimerStoreProvider.overrideWithValue(
            RestTimerStore(
              readValue: () async => null,
              writeValue: (_) async {},
            ),
          ),
          restClockProvider.overrideWithValue(tester.binding.clock.now),
          restSettingsProvider.overrideWith(
            (_) => Stream.value((
              enabled: enabled,
              compoundSeconds: 180,
              accessorySeconds: 90,
              sound: false,
            )),
          ),
          suggestedSetProvider.overrideWith((_, _) => Stream.value(null)),
          exerciseHistoryProvider.overrideWith((_, _) => Stream.value([])),
          guidanceDismissalStoreProvider.overrideWithValue(
            GuidanceDismissalStore(
              readValue: () async => null,
              writeValue: (_) async {},
            ),
          ),
        ],
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: SingleChildScrollView(child: area()),
            ),
          ),
        ),
      ),
    );
    await settle();
  }

  LoggingArea area() => LoggingArea(
    day: shownDay,
    kind: ExerciseKind.compound,
    slotId: slotId,
    exerciseName: name,
    request: done
        ? null
        : SetTargetRequest(
            setIndex: setIndex,
            exerciseId: 'press',
            sessionId: null,
            targetReps: 12,
            targetRir: 2,
            suggestedWeight: 32,
            initialEntry: saved,
            group: MuscleGroup.shoulders,
            perHand: perHand,
          ),
    setCount: 4,
    openSets: const [(setIndex: 2, target: '10 reps at 1 RIR')],
    draft: drafts[(slotId, setIndex)],
    showTarget: showTarget,
    scrolling: scrolling,
    onDraft: (draft) => drafts[(slotId, setIndex)] = draft,
    onLogSet: (weight, reps, rir) async {
      if (logError case final error?) throw error;
      calls.add('log $weight $reps $rir');
      await saving?.future;
    },
    onSwap: () => calls.add('swap'),
    onAddSet: () => calls.add('add'),
    onRemoveSet: removable ? () => calls.add('remove') : null,
    onGuide: () => calls.add('guide'),
    onViewProgress: () => calls.add('progress'),
    onGoToSet: (index) => calls.add('go $index'),
    onChangeKind: (kind) => calls.add('kind ${kind.name}'),
    onCancelEdit: () => calls.add('cancel'),
    onDeleteSet: (_) {
      drafts.remove((slotId, setIndex));
      calls.add('delete');
    },
  );

  Future<void> settle() async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tap(Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await settle();
  }

  Future<void> openMenu() => tap(find.byTooltip('Exercise actions for $name'));

  Future<void> startRest() async {
    await rest.start(day, 180);
    await settle();
  }

  RestTimerController get rest =>
      ProviderScope.containerOf(tester.element(find.byType(LoggingArea)))
          .read(restTimerProvider.notifier);

  double get height => tester.getSize(find.byType(LoggingArea)).height;

  String input(String label) =>
      tester.widget<TextField>(field(label)).controller!.text;
}

Finder field(String label) => find.byKey(ValueKey(label));

void main() {
  for (final width in [320.0, 393.0]) {
    for (final scale in [1.0, 1.3, 1.5, 2.0]) {
      testWidgets('errors and weights are readable at $width px and $scale', (
        tester,
      ) async {
        final harness = AreaHarness(tester)
          ..width = width
          ..scale = scale;
        await harness.show();
        for (final weight in ['102.5', '1002.5']) {
          await tester.enterText(field('Weight (kg)'), weight);
          await tester.pump();
          final value = tester.state<EditableTextState>(
            find.descendant(
              of: field('Weight (kg)'),
              matching: find.byType(EditableText),
            ),
          );
          expect(
            value.renderEditable.maxScrollExtent,
            0,
            reason: '$weight has hidden width',
          );
        }
        await tester.enterText(field('Weight (kg)'), '100');
        await tester.enterText(field('Reps'), '');
        await harness.tap(find.bySemanticsLabel('Log set 1'));
        final error = tester.renderObject<RenderParagraph>(
          find.text(repsError),
        );
        expect(error.didExceedMaxLines, isFalse);
        expect(
          harness.height,
          moreOrLessEquals(loggingAreaExtent(TextScaler.linear(scale))),
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('a very long error stays inside the set row', (tester) async {
    final harness = AreaHarness(tester)
      ..width = 320
      ..logError = 'The set could not be saved. ' * 12;
    await harness.show();
    await harness.tap(find.bySemanticsLabel('Log set 1'));
    expect(find.textContaining('could not be saved'), findsOneWidget);
    expect(harness.height, 248);
    expect(tester.takeException(), isNull);
  });

  testWidgets('one save runs at a time and locks what it depends on', (
    tester,
  ) async {
    final harness = AreaHarness(tester)
      ..setIndex = 1
      ..saved = savedSet(1)
      ..saving = Completer<void>();
    await harness.show();
    final save = tester.getCenter(find.text('Save set 2'));
    await tester.tapAt(save);
    await tester.tapAt(save);
    await tester.pump();
    await tester.tapAt(save);
    for (final label in ['Cancel', 'Delete']) {
      await tester.tap(find.text(label));
    }
    await harness.settle();
    expect(harness.calls, ['log 40.0 9 1']);
    expect(find.text('Delete saved set 2?'), findsNothing);
    for (final label in ['Weight (kg)', 'Reps', 'RIR']) {
      expect(tester.widget<TextField>(field(label)).enabled, isFalse);
    }

    harness.saving!.complete();
    await harness.settle();
    expect(tester.widget<TextField>(field('Reps')).enabled, isTrue);
    await harness.tap(find.text('Cancel'));
    expect(harness.calls.last, 'cancel');
  });

  testWidgets('editing shows the target instead of the rest to come', (
    tester,
  ) async {
    final harness = AreaHarness(tester)
      ..setIndex = 1
      ..saved = savedSet(1);
    await harness.show();
    expect(find.text('Target · 12 reps at 2 RIR'), findsOneWidget);
    expect(find.textContaining('rest after this set'), findsNothing);
    await harness.startRest();
    expect(find.text('3:00'), findsOneWidget);
    await harness.rest.clear();
  });

  testWidgets('the fields name their set to screen readers', (tester) async {
    final semantics = tester.ensureSemantics();
    final harness = AreaHarness(tester);
    await harness.show();
    expect(find.bySemanticsLabel('Set 1 of 4 fields'), findsOneWidget);
    for (final label in ['Weight (kg)', 'Reps', 'RIR']) {
      expect(find.bySemanticsLabel(label), findsOneWidget);
    }
    semantics.dispose();
  });

  setUpAll(() async {
    final manrope = FontLoader('Manrope')
      ..addFont(rootBundle.load('assets/fonts/Manrope.ttf'));
    await manrope.load();
  });

  for (final width in [320.0, 393.0]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('the height holds in every state at $width px and $scale', (
        tester,
      ) async {
        final harness = AreaHarness(tester)
          ..width = width
          ..scale = scale;
        final reserved = loggingAreaExtent(TextScaler.linear(scale));
        void expectReserved(String state) {
          expect(harness.height, moreOrLessEquals(reserved), reason: state);
          expect(tester.takeException(), isNull, reason: state);
        }

        await harness.show();
        expect(
          find.text('Compound · 3:00 rest after this set'),
          findsOneWidget,
        );
        expectReserved('idle');
        final fieldTops = {
          for (final label in ['Weight (kg)', 'Reps', 'RIR'])
            tester.getTopLeft(field(label)).dy,
        };
        expect(fieldTops, hasLength(1));
        final button = tester.getRect(find.bySemanticsLabel('Log set 1'));

        await harness.startRest();
        expect(find.text('Skip'), findsOneWidget);
        expectReserved('resting');
        expect(tester.getRect(find.bySemanticsLabel('Log set 1')), button);

        await tester.enterText(field('Reps'), '');
        await harness.tap(find.bySemanticsLabel('Log set 1'));
        expect(find.text(repsError), findsOneWidget);
        expect(find.text(longName), findsNothing);
        expectReserved('error');
        await harness.rest.clear();

        harness
          ..setIndex = 1
          ..saved = savedSet(1);
        await harness.show();
        expect(find.text('Save set 2'), findsOneWidget);
        expectReserved('editing');

        harness.done = true;
        await harness.show();
        expect(find.text('All sets done'), findsOneWidget);
        expectReserved('done');

        harness
          ..done = false
          ..saved = null
          ..perHand = true
          ..enabled = false;
        await harness.show();
        expect(find.text('Target · 12 reps at 2 RIR'), findsOneWidget);
        expectReserved('timer off');
      });
    }
  }

  testWidgets('the set row offers swap, another set and the menu', (
    tester,
  ) async {
    final harness = AreaHarness(tester);
    await harness.show();
    expect(find.text('Set 1 of 4'), findsOneWidget);
    expect(find.text(longName), findsOneWidget);
    await harness.tap(find.text('Swap'));
    await harness.tap(find.text('+ Set'));
    await harness.openMenu();
    expect(find.text('Remove extra set'), findsNothing);
    for (final label in [
      'Exercise guide',
      'View progress',
      'Go to set 3 · 10 reps at 1 RIR',
      'Rest as accessory',
    ]) {
      await harness.tap(find.text(label));
      await harness.openMenu();
    }
    await harness.tap(find.text('Type a set'));
    await tester.enterText(
      find.byType(EditableText).last,
      '80 kg for 8 at 2 RIR',
    );
    await harness.tap(find.text('Review set'));
    expect(harness.input('Weight (kg)'), '80');

    harness.removable = true;
    await harness.show();
    await harness.openMenu();
    await harness.tap(find.text('Remove extra set'));
    expect(harness.calls, [
      'swap',
      'add',
      'guide',
      'progress',
      'go 2',
      'kind accessory',
      'remove',
    ]);
  });

  testWidgets('a saved set can be changed, left alone or deleted', (
    tester,
  ) async {
    final harness = AreaHarness(tester)
      ..setIndex = 1
      ..saved = savedSet(1);
    await harness.show();
    expect(find.text('Edit set 2'), findsOneWidget);
    expect(find.text('Swap'), findsNothing);
    expect(find.text('+ Set'), findsNothing);
    await harness.tap(find.text('Save set 2'));
    await harness.tap(find.text('Cancel'));
    expect(harness.calls, ['log 40.0 9 1', 'cancel']);

    await tester.enterText(field('Reps'), '7');
    await harness.tap(find.text('Delete'));
    expect(find.text('Delete saved set 2?'), findsOneWidget);
    await harness.tap(find.text('Cancel').last);
    expect(harness.calls, hasLength(2));
    expect(harness.input('Reps'), '7');

    await harness.tap(find.text('Delete'));
    await harness.tap(find.text('Delete set'));
    expect(harness.calls.last, 'delete');
    harness.saved = null;
    await harness.show();
    expect(harness.input('Reps'), '12');
  });

  testWidgets('a finished exercise still takes another set', (tester) async {
    final harness = AreaHarness(tester)..done = true;
    await harness.show();
    expect(find.text('All sets done'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await harness.tap(find.text('+ Set'));
    expect(harness.calls, ['add']);
    await harness.openMenu();
    expect(find.text('Type a set'), findsNothing);
    expect(find.text('View progress'), findsOneWidget);
  });

  testWidgets('dumbbell loads stay per hand', (tester) async {
    final harness = AreaHarness(tester)..perHand = true;
    await harness.show();
    expect(find.text('kg per hand'), findsOneWidget);
    expect(find.text('Weight (kg)'), findsNothing);
  });

  testWidgets('the target replaces the rest time when its cards are hidden', (
    tester,
  ) async {
    final harness = AreaHarness(tester)..showTarget = true;
    await harness.show();
    expect(find.text('Target · 12 reps at 2 RIR'), findsOneWidget);
    await harness.startRest();
    expect(find.text('Target · 12 reps at 2 RIR'), findsNothing);
    expect(find.text('3:00'), findsOneWidget);
    await harness.rest.clear();
  });

  testWidgets('text stays with its own set and exercise', (tester) async {
    final harness = AreaHarness(tester);
    await harness.show();
    await tester.enterText(field('Reps'), '5');
    harness.setIndex = 1;
    await harness.show();
    expect(harness.input('Reps'), '12');
    harness
      ..setIndex = 0
      ..slotId = 'other';
    await harness.show();
    expect(harness.input('Reps'), '12');
    harness.slotId = 'slot';
    await harness.show();
    expect(harness.input('Reps'), '5');
    harness
      ..drafts.clear()
      ..shownDay = const DayKey('plan', 1, 0);
    await harness.show();
    expect(harness.input('Reps'), '12');
  });

  testWidgets('a change of layout keeps the focused field and its text', (
    tester,
  ) async {
    final harness = AreaHarness(tester)
      ..width = 320
      ..scale = 1.3;
    await harness.show();
    await tester.showKeyboard(field('Reps'));
    tester.testTextInput.enterText('7');
    await tester.pump();
    for (final scrolling in [true, false]) {
      harness.scrolling = scrolling;
      await harness.show();
      final reps = tester.state<EditableTextState>(
        find.descendant(of: field('Reps'), matching: find.byType(EditableText)),
      );
      expect(reps.widget.focusNode.hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
      expect(harness.input('Reps'), '7');
    }
  });

  testWidgets('a failed save is explained in place of the name', (
    tester,
  ) async {
    final harness = AreaHarness(tester)..logError = 'Could not save';
    await harness.show();
    await harness.tap(find.text('Log set 1'));
    expect(find.text('Could not save'), findsOneWidget);
    expect(find.text('Set 1 of 4'), findsOneWidget);
    expect(find.text(longName), findsNothing);
    await tester.enterText(field('Reps'), '8');
    await tester.pump();
    expect(find.text(longName), findsOneWidget);
  });

  for (final width in [320.0, 852.0]) {
    for (final scale in [1.0, 2.0, 3.0]) {
      testWidgets('the scrolling area fits $width px at $scale', (
        tester,
      ) async {
        final harness = AreaHarness(tester)
          ..width = width
          ..scale = scale
          ..scrolling = true;
        await harness.show();
        final stacked =
            tester.getTopLeft(field('Reps')).dy >
            tester.getTopLeft(field('Weight (kg)')).dy;
        expect(stacked, scale > 1);
        await tester.enterText(field('Reps'), '');
        await harness.tap(find.bySemanticsLabel('Log set 1'));
        expect(find.text(repsError), findsOneWidget);
        await harness.startRest();
        await harness.rest.clear();
        harness
          ..setIndex = 1
          ..saved = savedSet(1);
        await harness.show();
        harness.done = true;
        await harness.show();
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('every control is large enough to touch at $scale', (
      tester,
    ) async {
      final harness = AreaHarness(tester)
        ..width = 320
        ..scale = scale;
      void expectLarge(Iterable<Finder> controls) {
        for (final control in controls) {
          final size = tester.getSize(control);
          expect(size.width, greaterThanOrEqualTo(44), reason: '$control');
          expect(size.height, greaterThanOrEqualTo(44), reason: '$control');
        }
      }

      await harness.show();
      await harness.startRest();
      expectLarge([
        find.bySemanticsLabel('Take 15 seconds off rest'),
        find.bySemanticsLabel('Add 15 seconds of rest'),
        find.bySemanticsLabel('Skip rest'),
        find.bySemanticsLabel('Swap $longName'),
        find.bySemanticsLabel('Add set'),
        find.byTooltip('Exercise actions for $longName'),
        field('Reps'),
        find.bySemanticsLabel('Log set 1'),
      ]);
      await harness.rest.clear();
      harness.saved = savedSet(0);
      await harness.show();
      expectLarge([
        find.bySemanticsLabel('Cancel'),
        find.bySemanticsLabel('Delete saved set 1'),
        find.bySemanticsLabel('Save set 1'),
      ]);
    });
  }
}
