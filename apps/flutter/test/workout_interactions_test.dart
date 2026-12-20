import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/theme/groups.dart';
import 'package:strength_guru/widgets/set_row_active.dart';
import 'package:strength_guru/widgets/workout_action.dart';

Future<void> showSet(
  WidgetTester tester, {
  double width = 352,
  double scale = 1,
  bool reduced = false,
  bool perHand = false,
  SetEntry? savedEntry,
  SetEntry? previous,
  VoidCallback? cancel,
  Future<void> Function(double?, int, int)? save,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        suggestedSetProvider(const PrevSetKey('dips', 0))
            .overrideWith((ref) => Stream.value(previous)),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(
              disableAnimations: reduced,
              textScaler: TextScaler.linear(scale),
            ),
            child: Center(
              child: SizedBox(
                width: width,
                child: SetRowActive(
                  setIndex: 0,
                  setCount: 4,
                  exerciseId: 'dips',
                  sessionId: null,
                  targetReps: 6,
                  targetRir: 2,
                  suggestedWeight: null,
                  initialEntry: savedEntry,
                  perHand: perHand,
                  onCancel: cancel,
                  group: MuscleGroup.chest,
                  onDraft: (_) {},
                  onLogSet: save ?? (_, _, _) async {},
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

void main() {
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

    expect(find.text('Target'), findsOneWidget);
    expect(find.text('6 reps · 2 RIR'), findsOneWidget);
    expect(find.text('Last session'), findsOneWidget);
    expect(find.text('27.5 kg/hand · 5 reps · 3 RIR'), findsOneWidget);
    expect(find.text('KG PER HAND'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Target')).dx,
      lessThan(tester.getTopLeft(find.text('Last session')).dx),
    );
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
    await tester.tap(action('Increase REPS'));
    await tester.pumpAndSettle();
    expect(find.text('7'), findsOneWidget);
    expect(find.text('27.5 kg · 6 reps · 2 RIR'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    expect(cancelled, isTrue);
  });

  testWidgets('RIR stays in place and the chosen value is saved once', (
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
    await tester.tap(action('Adjust RIR'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(SetRowActive)), before);
    await tester.tap(action('RIR 4'));
    await tester.pumpAndSettle();
    expect(find.text('RIR 4'), findsOneWidget);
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
    await tester.tap(action('Increase REPS'));
    await tester.pumpAndSettle();
    await tester.tap(action('Log set 1'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Write failed'), findsOneWidget);
    await tester.tap(action('Log set 1'));
    await tester.pumpAndSettle();
    expect(saved, [7, 7]);
    expect(find.textContaining('Write failed'), findsNothing);
  });

  testWidgets('small screens keep RIR targets usable with reduced motion', (
    tester,
  ) async {
    await showSet(tester, width: 280, reduced: true, scale: 1.5);
    final press = await tester.startGesture(
      tester.getCenter(action('Adjust RIR')),
    );
    await tester.pump(const Duration(milliseconds: 160));
    expect(
      tester
          .widgetList<AnimatedScale>(find.byType(AnimatedScale))
          .every((s) => s.scale == 1),
      isTrue,
    );
    await press.up();
    await tester.pumpAndSettle();
    for (var i = 0; i < 6; i++) {
      final size = tester.getSize(action('RIR $i'));
      expect(size.shortestSide, greaterThanOrEqualTo(44));
    }
    await tester.tap(action('RIR 0'));
    await tester.pumpAndSettle();
    expect(find.text('RIR 0'), findsOneWidget);
  });
}
