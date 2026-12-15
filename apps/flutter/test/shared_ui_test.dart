import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/theme/groups.dart';
import 'package:strength_guru/theme/sg_atoms.dart';
import 'package:strength_guru/theme/sg_forms.dart';
import 'package:strength_guru/theme/tokens.dart';
import 'package:strength_guru/widgets/week_target_editor.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('choice rows report the selected value in $brightness', (
      tester,
    ) async {
      int? choice;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(brightness),
          home: Scaffold(
            body: SGChoiceRow<int>(
              value: 1,
              options: const [(1, 'First', 'One'), (2, 'Second', 'Two')],
              onChanged: (value) => choice = value,
            ),
          ),
        ),
      );
      await tester.tap(find.text('Second'));
      expect(choice, 2);
    });
  }

  testWidgets('week edits stay local until the overwrite is confirmed', (
    tester,
  ) async {
    final reps = [8, 6];
    final rir = [3, 2];
    final saves = <List<int>>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    body: WeekTargetEditor(
                      exerciseName: 'Row',
                      group: MuscleGroup.back,
                      weekIdx: 0,
                      reps: reps,
                      rir: rir,
                      defaultRir: 3,
                      hasLaterTargets: (_, _) async => true,
                      onSave: (newReps, newRir, forward) async {
                        expect(forward, isTrue);
                        expect(newRir, [3, 3, 3]);
                        saves.add(newReps);
                      },
                    ),
                  ),
                ),
              ),
              child: const Text('Edit'),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('Edit');
    await tap('Make all sets same as Set 1');
    final sets = find.widgetWithText(SGStepper, 'SETS');
    await tester.tap(
      find.descendant(of: sets, matching: find.byIcon(Icons.add)),
    );
    await tester.pumpAndSettle();
    expect(find.text('SET 3'), findsOneWidget);
    await tap('Apply from this week →');
    await tap('Cancel');
    expect(saves, isEmpty);
    expect(reps, [8, 6]);
    expect(rir, [3, 2]);
    await tap('Apply from this week →');
    await tap('Replace targets');
    expect(saves, [
      [8, 8, 8],
    ]);
    expect(find.text('Edit'), findsOneWidget);
  });
}
