import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/theme/sg_atoms.dart';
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
                child: CustomScrollView(
                  slivers: [
                    ExercisePicker(
                      defaultGroup: MuscleGroup.chest,
                      onSelected: (exercise) => picked = exercise,
                    ),
                  ],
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

  testWidgets('search matches every word in any order', (tester) async {
    await pumpPicker(tester, const [
      Exercise(id: '1', name: 'Barbell Shoulder Press', group: 'shoulders'),
      Exercise(id: '2', name: 'Lateral Raise', group: 'shoulders'),
    ]);

    await tester.enterText(find.byType(TextField), ' press  shoulder ');
    await tester.pumpAndSettle();
    expect(find.text('Barbell Shoulder Press'), findsOneWidget);
    expect(find.text('Lateral Raise'), findsNothing);
    expect(find.text('SHOULDERS'), findsOneWidget);
    expect(find.text('OTHER GROUPS'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'zercher');
    await tester.pumpAndSettle();
    expect(find.text('No exercises match "zercher".'), findsOneWidget);
  });

  testWidgets('only the rows near the screen are built', (tester) async {
    await pumpPicker(tester, [
      for (var i = 0; i < 300; i++)
        Exercise(id: '$i', name: 'Press $i', group: 'chest'),
    ]);

    expect(find.text('Press 0'), findsOneWidget);
    expect(find.text('Press 299', skipOffstage: false), findsNothing);
    expect(
      tester.widgetList(find.byType(IconButton, skipOffstage: false)).length,
      lessThan(30),
    );
  });

  testWidgets('the add row appears only for a new name', (tester) async {
    await pumpPicker(tester, const [
      Exercise(id: '1', name: 'Bench press', group: 'chest'),
    ]);
    final addRow = find.widgetWithText(
      SGButton,
      'Add "Zercher Carry" to Chest',
    );
    expect(find.byType(SGButton), findsNothing);

    await tester.enterText(find.byType(TextField), 'bench PRESS');
    await tester.pumpAndSettle();
    expect(find.byType(SGButton), findsNothing);

    await tester.enterText(find.byType(TextField), 'Zercher Carry');
    await tester.pumpAndSettle();
    expect(addRow, findsOneWidget);
  });

  testWidgets('one row of group chips fits 320 px with 2x text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpPicker(
      tester,
      const [Exercise(id: '1', name: 'Standing calf raise', group: 'calves')],
      defaultGroup: MuscleGroup.calves,
      textScale: 2,
    );

    final chips = find.byType(ChoiceChip);
    expect({
      for (final chip in chips.evaluate())
        tester.getTopLeft(find.byWidget(chip.widget)).dy,
    }, hasLength(1));
    final selected = tester.getRect(find.widgetWithText(ChoiceChip, 'Calves'));
    expect(selected.left, greaterThanOrEqualTo(0));
    expect(selected.right, lessThanOrEqualTo(320));
    expect(selected.height, greaterThanOrEqualTo(44));
    expect(tester.takeException(), isNull);
  });

  testWidgets('keyboard focus scrolls a hidden group chip into view', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpPicker(tester, const []);
    final last = find.widgetWithText(ChoiceChip, MuscleGroup.other.label);
    expect(tester.getRect(last).left, greaterThan(320));

    for (var i = 0; i <= MuscleGroup.values.length; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      if (Focus.of(
        tester.element(find.text(MuscleGroup.other.label)),
      ).hasFocus) {
        break;
      }
    }

    expect(tester.getRect(last).right, lessThanOrEqualTo(320));
  });
}

Future<void> pumpPicker(
  WidgetTester tester,
  List<Exercise> exercises, {
  MuscleGroup defaultGroup = MuscleGroup.chest,
  double textScale = 1,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [allExercisesProvider.overrideWith((ref) async => exercises)],
      child: MaterialApp(
        theme: buildTheme(Brightness.dark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              ExercisePicker(defaultGroup: defaultGroup, onSelected: (_) {}),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
