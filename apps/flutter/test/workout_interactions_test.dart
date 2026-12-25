import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/services/guidance_dismissal.dart';
import 'package:strength_guru/theme/groups.dart';
import 'package:strength_guru/theme/tokens.dart';
import 'package:strength_guru/widgets/set_row_active.dart';
import 'package:strength_guru/widgets/set_target.dart';
import 'package:strength_guru/widgets/workout_action.dart';

Future<void> showSet(
  WidgetTester tester, {
  double width = 352,
  Brightness? brightness,
  double scale = 1,
  bool reduced = false,
  bool perHand = false,
  int targetReps = 6,
  int targetRir = 2,
  SetEntry? savedEntry,
  SetEntry? previous,
  VoidCallback? cancel,
  String? guidanceKey,
  GuidanceDismissalStore? store,
  Future<void> Function(double?, int, int)? save,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        suggestedSetProvider(const PrevSetKey('dips', 0))
            .overrideWith((ref) => Stream.value(previous)),
        exerciseHistoryProvider(const PrevSetKey('dips', 0))
            .overrideWith((ref) => Stream.value(const [])),
        guidanceDismissalStoreProvider.overrideWithValue(
          store ??
              GuidanceDismissalStore(
                readValue: () async => null,
                writeValue: (_) async {},
              ),
        ),
      ],
      child: MaterialApp(
        theme: brightness == null ? null : buildTheme(brightness),
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(
              disableAnimations: reduced,
              textScaler: TextScaler.linear(scale),
            ),
            child: SingleChildScrollView(
              child: Center(
                child: SizedBox(
                  width: width,
                  child: SetRowActive(
                    request: SetTargetRequest(
                      setIndex: 0,
                      exerciseId: 'dips',
                      sessionId: null,
                      targetReps: targetReps,
                      targetRir: targetRir,
                      suggestedWeight: null,
                      initialEntry: savedEntry,
                      guidanceKey: guidanceKey,
                      perHand: perHand,
                      group: MuscleGroup.chest,
                    ),
                    setCount: 4,
                    onCancel: cancel,
                    onDraft: (_) {},
                    onLogSet: save ?? (_, _, _) async {},
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder action(String label) => find.byWidgetPredicate(
  (widget) => widget is WorkoutAction && widget.label == label,
);

Finder field(String label) => find.byKey(ValueKey(label));

void main() {
  testWidgets('dips keep planned reps and RIR and adjust the load', (
    tester,
  ) async {
    SetDraft? saved;
    await showSet(
      tester,
      targetReps: 8,
      targetRir: 1,
      previous: SetEntry(
        id: 'last',
        sessionId: 'previous',
        exerciseId: 'dips',
        setIndex: 0,
        weight: 25,
        reps: 10,
        rir: 2,
        loggedAt: DateTime.now(),
        done: true,
      ),
      save: (weight, reps, rir) async {
        saved = (weight: weight, reps: reps, rir: rir);
      },
    );
    expect(find.text('27.5 kg × 8 · 1 RIR'), findsOneWidget);
    expect(find.text('25 kg × 10 · 2 RIR'), findsOneWidget);
    await tester.tap(action('Log set 1'));
    await tester.pumpAndSettle();
    expect(saved, (weight: 27.5, reps: 8, rir: 1));
  });

  test('logger text and controls retain contrast across all palettes', () {
    for (final preset in SGThemePreset.values) {
      for (final brightness in Brightness.values) {
        final p = SGAppearance(preset: preset).paletteFor(brightness);
        for (final (ink, surface) in [
          (p.text, p.inputBg),
          (p.textDim, p.inputBg),
          (p.textDim, p.surface),
          (p.warn, p.surface),
          (p.onAccent, p.accent),
          (p.readableGroupColor(MuscleGroup.chest.color), p.surface),
        ]) {
          expect(
            contrastRatio(ink, surface),
            greaterThanOrEqualTo(4.5),
            reason: '${preset.label} ${brightness.name}: $ink on $surface',
          );
        }
      }
    }
  });

  for (final brightness in Brightness.values) {
    for (final (viewport, width, scale) in [
      (const Size(320, 568), 280.0, 2.0),
      (const Size(1280, 800), 640.0, 1.0),
    ]) {
      testWidgets(
        'saved set actions at $viewport, ${scale}x text, ${brightness.name}',
        (tester) async {
          await tester.binding.setSurfaceSize(viewport);
          addTearDown(() => tester.binding.setSurfaceSize(null));
          var cancelled = false;
          await showSet(
            tester,
            brightness: brightness,
            width: width,
            scale: scale,
            perHand: true,
            savedEntry: SetEntry(
              id: 'saved',
              sessionId: 'current',
              exerciseId: 'dips',
              setIndex: 0,
              weight: 27.5,
              reps: 9,
              rir: 1,
              done: true,
            ),
            cancel: () => cancelled = true,
            save: (_, _, _) async => fail('Unexpected save'),
          );
          final save = action('Save changes');
          final cancel = find.byType(OutlinedButton);
          for (final control in [
            field('kg per hand'),
            field('Reps'),
            field('RIR'),
            save,
            cancel,
          ]) {
            expect(
              tester.getSize(control).shortestSide,
              greaterThanOrEqualTo(48),
            );
          }
          if (scale > 1) {
            expect(
              tester.getTopLeft(cancel).dy,
              greaterThan(tester.getBottomLeft(save).dy),
            );
          } else {
            expect(
              tester.getTopLeft(cancel).dx,
              greaterThan(tester.getTopRight(save).dx),
            );
          }
          await tester.ensureVisible(cancel);
          await tester.pumpAndSettle();
          await tester.tap(cancel);
          expect(cancelled, isTrue);
        },
      );
    }
  }

  testWidgets('compares the planned and previous set with per-hand weight', (
    tester,
  ) async {
    final previous = SetEntry(
      id: 'previous',
      sessionId: 'previous-session',
      exerciseId: 'dips',
      setIndex: 0,
      weight: 27.5,
      reps: 5,
      rir: 3,
      done: true,
    );
    await showSet(tester, previous: previous, perHand: true);

    expect(find.text('TARGET'), findsOneWidget);
    expect(find.text('27.5 kg per hand × 6 · 2 RIR'), findsOneWidget);
    expect(find.text('LAST SESSION'), findsOneWidget);
    expect(find.text('27.5 kg per hand × 5 · 3 RIR'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('Last: 27.5 kg per hand x 5 · RIR 3')),
      findsOneWidget,
    );
    expect(find.text('kg per hand'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('TARGET')).dx,
      lessThan(tester.getTopLeft(find.text('LAST SESSION')).dx),
    );
  });

  testWidgets('per-hand comparisons fit 320 px with doubled text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await showSet(
      tester,
      width: 280,
      scale: 2,
      perHand: true,
      previous: SetEntry(
        id: 'previous',
        sessionId: 'previous-session',
        exerciseId: 'dips',
        setIndex: 0,
        weight: 127.5,
        reps: 12,
        rir: 3,
        done: true,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.textContaining('kg per hand ×'), findsNWidgets(2));
  });

  testWidgets('actual values never replace the prescribed load, reps or RIR', (
    tester,
  ) async {
    final saved = <(double?, int, int)>[];
    await showSet(
      tester,
      targetReps: 11,
      perHand: true,
      previous: SetEntry(
        id: 'previous',
        sessionId: 'previous-session',
        exerciseId: 'dips',
        setIndex: 0,
        weight: 32,
        reps: 10,
        rir: 3,
        done: true,
      ),
      save: (weight, reps, rir) async => saved.add((weight, reps, rir)),
    );
    expect(tester.widget<TextField>(field('Reps')).controller!.text, '11');
    expect(tester.widget<TextField>(field('RIR')).controller!.text, '2');
    await tester.enterText(field('kg per hand'), '27.5');
    await tester.enterText(field('Reps'), '9');
    await tester.enterText(field('RIR'), '1');
    await tester.pumpAndSettle();
    expect(find.text('32 kg per hand × 11 · 2 RIR'), findsOneWidget);
    expect(find.text('32 kg per hand × 10 · 3 RIR'), findsOneWidget);
    await tester.tap(action('Log set 1'));
    await tester.pumpAndSettle();
    expect(saved, [(27.5, 9, 1)]);
  });

  testWidgets('a saved-set edit can be cancelled without writing', (
    tester,
  ) async {
    var cancelled = false;
    final saved = SetEntry(
      id: 'saved',
      sessionId: 'current-session',
      exerciseId: 'dips',
      setIndex: 0,
      weight: 27.5,
      reps: 6,
      rir: 2,
      done: true,
    );
    await showSet(
      tester,
      savedEntry: saved,
      cancel: () => cancelled = true,
      save: (_, _, _) async => fail('Cancelling must not save the edit.'),
    );
    await tester.enterText(field('Reps'), '7');
    await tester.pumpAndSettle();
    expect(find.text('7'), findsOneWidget);
    expect(find.text('27.5 kg × 6 · 2 RIR'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    expect(cancelled, isTrue);
  });

  testWidgets('RIR editing keeps the layout and saves the chosen value once', (
    tester,
  ) async {
    final pending = Completer<void>();
    final saved = <int>[];
    await showSet(
      tester,
      save: (_, _, rir) {
        saved.add(rir);
        return pending.future;
      },
    );
    final before = tester.getSize(find.byType(SetRowActive));
    await tester.enterText(field('RIR'), '4');
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(SetRowActive)), before);
    final log = tester.getCenter(action('Log set 1'));
    await tester.tapAt(log);
    await tester.pump();
    expect(find.text('Saving…'), findsOneWidget);
    await tester.tapAt(log);
    expect(saved, [4]);
    pending.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('failed save preserves the draft for retry', (tester) async {
    final saved = <int>[];
    await showSet(
      tester,
      save: (_, reps, _) async {
        saved.add(reps);
        if (saved.length == 1) throw Exception('Write failed');
      },
    );
    await tester.enterText(field('Reps'), '7');
    await tester.pumpAndSettle();
    await tester.tap(action('Log set 1'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Write failed'), findsOneWidget);
    await tester.tap(action('Log set 1'));
    await tester.pumpAndSettle();
    expect(saved, [7, 7]);
    expect(find.textContaining('Write failed'), findsNothing);
  });

  testWidgets('small screens keep numeric fields usable with larger text', (
    tester,
  ) async {
    final saved = <SetDraft>[];
    await showSet(
      tester,
      width: 280,
      reduced: true,
      scale: 1.5,
      save: (weight, reps, rir) async {
        saved.add((weight: weight, reps: reps, rir: rir));
      },
    );
    expect(
      tester.getTopLeft(field('Reps')).dy,
      greaterThan(tester.getBottomLeft(field('Weight (kg)')).dy),
    );
    for (final label in ['Weight (kg)', 'Reps', 'RIR']) {
      expect(
        tester.getSize(field(label)).shortestSide,
        greaterThanOrEqualTo(44),
      );
    }
    await tester.enterText(field('Weight (kg)'), '27.5');
    await tester.enterText(field('Reps'), '9');
    await tester.enterText(field('RIR'), '6');
    await tester.ensureVisible(action('Log set 1'));
    await tester.tap(action('Log set 1'));
    await tester.pumpAndSettle();
    expect(find.text('Choose an RIR between 0 and 5.'), findsOneWidget);
    expect(saved, isEmpty);
    await tester.enterText(field('RIR'), '1');
    await tester.ensureVisible(action('Log set 1'));
    await tester.tap(action('Log set 1'));
    await tester.pumpAndSettle();
    expect(saved, [(weight: 27.5, reps: 9, rir: 1)]);
  });
}
