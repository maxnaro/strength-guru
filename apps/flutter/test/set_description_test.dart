import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/util/set_description.dart';

import 'workout_interactions_test.dart' show action, field, showSet;

void main() {
  test('parses a single weighted or bodyweight set', () {
    expect(parseSetDescription('80 kg for 8 at 2 RIR'), (
      weight: 80.0,
      reps: 8,
      rir: 2,
    ));
    expect(parseSetDescription('  82.5 KG × 10 reps @ RIR 3 '), (
      weight: 82.5,
      reps: 10,
      rir: 3,
    ));
    expect(parseSetDescription('body weight for 6 reps at RIR 0'), (
      weight: null,
      reps: 6,
      rir: 0,
    ));
    expect(parseSetDescription('500kg x50 @5RIR'), (
      weight: 500.0,
      reps: 50,
      rir: 5,
    ));
  });

  test('rejects invalid ranges, missing data, and multiple sets', () {
    for (final input in [
      '',
      '80 kg for 8',
      '80 lbs for 8 at 2 RIR',
      '-80 kg for 8 at 2 RIR',
      '501 kg for 8 at 2 RIR',
      '80 kg for 0 at 2 RIR',
      '80 kg for 51 at 2 RIR',
      '80 kg for 8.5 at 2 RIR',
      '80 kg for 8 at 6 RIR',
      '80 kg for 8 at 2 RIR and 85 kg for 6 at 1 RIR',
    ]) {
      expect(
        () => parseSetDescription(input),
        throwsFormatException,
        reason: input,
      );
    }
  });

  testWidgets('description updates the draft and waits for Log set', (
    tester,
  ) async {
    final saved = <SetDraft>[];
    await showSet(
      tester,
      save: (weight, reps, rir) async {
        saved.add((weight: weight, reps: reps, rir: rir));
      },
    );

    final log = action('Log set 1');
    await tester.longPress(log);
    await tester.pumpAndSettle();
    final description = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(description, '80 kg for 8 at 9 RIR');
    await tester.tap(find.text('Review set'));
    await tester.pumpAndSettle();
    expect(find.text('Choose an RIR between 0 and 5.'), findsOneWidget);
    expect(saved, isEmpty);

    await tester.enterText(description, '80 kg for 8 at 3 RIR');
    await tester.tap(find.text('Review set'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('80'), findsOneWidget);
    expect(find.text('8'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(saved, isEmpty);

    await tester.enterText(field('Reps'), '9');
    await tester.pumpAndSettle();
    await tester.tap(log);
    await tester.pumpAndSettle();
    expect(saved, [(weight: 80.0, reps: 9, rir: 3)]);
  });

  testWidgets('decimal comma weight stores as a double', (tester) async {
    final saved = <double?>[];
    await showSet(
      tester,
      save: (weight, reps, rir) async {
        saved.add(weight);
      },
    );

    expect(validateSetWeight(' 82,5 '), isNull);
    expect(parseSetWeight(' 82,5 '), 82.5);

    await tester.enterText(field('Weight (kg)'), '82,5');
    await tester.pumpAndSettle();
    await tester.tap(action('Log set 1'));
    await tester.pumpAndSettle();
    expect(saved, [82.5]);
  });
}
