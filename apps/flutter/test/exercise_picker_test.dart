import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/theme/groups.dart';
import 'package:strength_guru/theme/tokens.dart';
import 'package:strength_guru/widgets/exercise_picker.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('Exercise picker shows the selected group in $brightness', (
      tester,
    ) async {
      const bench = Exercise(id: '1', name: 'Bench press', group: 'chest');
      const press = Exercise(
        id: '2',
        name: 'Overhead press',
        group: 'shoulders',
      );
      Exercise? picked;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            allExercisesProvider.overrideWith((ref) async => [bench, press]),
          ],
          child: MaterialApp(
            theme: buildTheme(brightness),
            home: Scaffold(
              body: SizedBox(
                width: 320,
                child: SingleChildScrollView(
                  child: ExercisePicker(
                    defaultGroup: MuscleGroup.chest,
                    onSelected: (exercise) => picked = exercise,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      void checkSelection(MuscleGroup group) {
        final selected = tester
            .widgetList<ChoiceChip>(find.byType(ChoiceChip))
            .singleWhere((chip) => chip.selected);
        expect(selected.selectedColor, group.color);
        expect(selected.showCheckmark, isTrue);
        expect(selected.labelStyle?.fontFamily, 'Manrope');
        expect(
          (selected.shape as RoundedRectangleBorder).borderRadius,
          BorderRadius.circular(6),
        );
      }

      checkSelection(MuscleGroup.chest);
      expect(find.text(bench.name), findsOneWidget);
      expect(find.text(press.name), findsNothing);
      final shoulders = find.widgetWithText(ChoiceChip, 'Shoulders');
      expect(tester.getSize(shoulders).height, greaterThanOrEqualTo(48));
      await tester.tap(shoulders);
      await tester.pumpAndSettle();
      checkSelection(MuscleGroup.shoulders);
      expect(find.text(bench.name), findsNothing);
      await tester.ensureVisible(find.text(press.name));
      await tester.tap(find.text(press.name));
      expect(picked, press);
    });
  }
}
