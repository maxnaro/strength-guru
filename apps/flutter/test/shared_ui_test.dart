import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/models/meso_import_data.dart';
import 'package:strength_guru/screens/invitations_screen.dart';
import 'package:strength_guru/theme/groups.dart';
import 'package:strength_guru/theme/relative_layout.dart';
import 'package:strength_guru/theme/sg_atoms.dart';
import 'package:strength_guru/theme/sg_forms.dart';
import 'package:strength_guru/theme/sg_list.dart';
import 'package:strength_guru/theme/tokens.dart';
import 'package:strength_guru/widgets/import_week_edit_sheet.dart';
import 'package:strength_guru/widgets/week_target_editor.dart';

void main() {
  testWidgets('root sizing scales gaps, controls and text once', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var tapped = false;
    const key = Key('control');
    for (final (size, scale, layout) in [
      (const Size(800, 900), 1.0, 1.0),
      (const Size(800, 900), 1.5, 1.5),
      (const Size(400, 852), 2.0, 1.25),
      (const Size(320, 568), 2.0, 1.0),
    ]) {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(scale),
            viewInsets: const EdgeInsets.only(bottom: 240),
            padding: const EdgeInsets.only(top: 30),
          ),
          child: RelativeLayout(
            child: Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: GestureDetector(
                  key: key,
                  behavior: HitTestBehavior.opaque,
                  onTap: () => tapped = true,
                  child: const SizedBox.square(dimension: 48),
                ),
              ),
            ),
          ),
        ),
      );
      final control = find.byKey(key);
      final media = MediaQuery.of(tester.element(control));
      expect(media.size, size / layout);
      expect(media.viewInsets.bottom * layout, closeTo(240, .001));
      expect(media.padding.top * layout, closeTo(30, .001));
      expect(media.textScaler.scale(14) * layout, closeTo(14 * scale, .001));
      expect(tester.getTopLeft(control).dx, closeTo(16 * layout, .001));
      expect(tester.getBottomRight(control).dx, closeTo(64 * layout, .001));
      tapped = false;
      await tester.tapAt(Offset(60, 60) * layout);
      expect(tapped, isTrue);
    }
  });

  testWidgets('a failed target update keeps the draft open for retry', (
    tester,
  ) async {
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WeekTargetEditor.fixedSets(
            exerciseName: 'Row',
            group: MuscleGroup.back,
            weekIdx: 1,
            reps: const [8],
            rir: const [2],
            onSave: (reps, rir, forward) async {
              attempts++;
              throw StateError('offline');
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not save targets. Please try again.'),
      findsOneWidget,
    );
    expect(find.text('Row'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
  });

  testWidgets('a review edits reps without changing set count or later weeks', (
    tester,
  ) async {
    List<int>? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WeekTargetEditor.fixedSets(
            exerciseName: 'Row',
            group: MuscleGroup.back,
            weekIdx: 1,
            reps: const [8],
            rir: const [2],
            onSave: (reps, rir, forward) async {
              expect(forward, isFalse);
              expect(rir, [2]);
              saved = reps;
            },
          ),
        ),
      ),
    );
    expect(find.text('SETS'), findsNothing);
    expect(find.textContaining('Apply from'), findsNothing);
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(SGStepper, 'REPS'),
        matching: find.byIcon(Icons.add),
      ),
    );
    await tester.pumpAndSettle();
    expect(saved, isNull);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(saved, [9]);
  });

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
      expect(
        tester.getSemantics(find.text('First')),
        containsSemantics(isButton: true, isSelected: true),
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
    final saved = Completer<void>();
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
                        await saved.future;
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
    await tap('Match all sets to set 1');
    final sets = find.widgetWithText(SGStepper, 'SETS');
    await tester.tap(
      find.descendant(of: sets, matching: find.byIcon(Icons.add)),
    );
    await tester.pumpAndSettle();
    expect(find.text('SET 3'), findsOneWidget);
    await tap('Apply from week 1');
    await tap('Cancel');
    expect(saves, isEmpty);
    expect(reps, [8, 6]);
    expect(rir, [3, 2]);
    await tap('Apply from week 1');
    await tap('Replace targets');
    expect(saves, [
      [8, 8, 8],
    ]);
    for (final stepper in tester.widgetList<SGStepper>(
      find.byType(SGStepper),
    )) {
      expect(stepper.enabled, isFalse);
    }
    saved.complete();
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsOneWidget);
  });

  testWidgets('list actions have their own accessible button label', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SGListItem(
            title: 'active · Jan 1, 2027',
            trailing: SGButton.ghost(label: 'Revoke invitation', onTap: () {}),
          ),
        ),
      ),
    );
    expect(
      tester.getSemantics(find.text('Revoke invitation')),
      containsSemantics(
        label: 'Revoke invitation',
        isButton: true,
        hasTapAction: true,
      ),
    );
  });

  testWidgets(
    'non-owners can navigate back from invitations without creating links',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const InvitationsScreen(),
                    ),
                  ),
                  child: const Text('Open invitations'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open invitations'));
      await tester.pumpAndSettle();
      expect(
        find.text('Only the account owner can invite people.'),
        findsOneWidget,
      );
      expect(find.text('Create invitation'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Open invitations'), findsOneWidget);
    },
  );

  testWidgets(
    'Done updates only the selected import week and closes its sheet',
    (tester) async {
      final exercise = ImportExercise(
        name: 'Row',
        muscleGroup: 'back',
        weekTargets: [
          const ImportWeekTarget(weekIdx: 0, reps: [8], rir: [2]),
          const ImportWeekTarget(weekIdx: 1, reps: [6], rir: [1]),
        ],
      );
      var changes = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showSGSheet<void>(
                  context,
                  maxHeightFraction: .9,
                  child: ImportWeekEditSheet(
                    ex: exercise,
                    weekIdx: 0,
                    numWeeks: 2,
                    group: MuscleGroup.back,
                    onChanged: () => changes++,
                  ),
                ),
                child: const Text('Open week'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open week'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.widgetWithText(SGStepper, 'REPS'),
          matching: find.byIcon(Icons.add),
        ),
      );
      await tester.pumpAndSettle();
      expect(exercise.targetForWeek(0).reps, [8]);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(exercise.targetForWeek(0).reps, [9]);
      expect(exercise.targetForWeek(1).reps, [6]);
      expect(changes, 1);
      expect(find.byType(ImportWeekEditSheet), findsNothing);
    },
  );

  for (final week in [0, 2]) {
    testWidgets(
      'editing week ${week + 1} of a repeated target keeps the rest',
      (tester) async {
        final exercise = ImportExercise(
          name: 'Row',
          muscleGroup: 'back',
          weekTargets: [
            ImportWeekTarget(weekIdx: 0, reps: [8], rir: [2]),
          ],
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ImportWeekEditSheet(
                  ex: exercise,
                  weekIdx: week,
                  numWeeks: 4,
                  group: MuscleGroup.back,
                  onChanged: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.widgetWithText(SGStepper, 'REPS'),
            matching: find.byIcon(Icons.add),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();
        expect(
          [for (var w = 0; w < 4; w++) exercise.targetForWeek(w).reps.single],
          [for (var w = 0; w < 4; w++) w == week ? 9 : 8],
        );
      },
    );
  }

  testWidgets('a target entered in a skipped week can fill later ones', (
    tester,
  ) async {
    final exercise = ImportExercise(
      name: 'Row',
      muscleGroup: 'back',
      weekTargets: [
        ImportWeekTarget(weekIdx: 0, reps: [8], rir: [2]),
        for (final week in [1, 2])
          ImportWeekTarget(weekIdx: week, reps: [], rir: []),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ImportWeekEditSheet(
              ex: exercise,
              weekIdx: 1,
              numWeeks: 3,
              group: MuscleGroup.back,
              onChanged: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final forward = find.widgetWithText(SGButton, 'Apply from week 2');
    expect(tester.widget<SGButton>(forward).onTap, isNull);
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    await tester.tap(forward);
    await tester.pumpAndSettle();
    expect(
      [for (var week = 0; week < 3; week++) exercise.targetForWeek(week).reps],
      [
        [8],
        [8],
        [8],
      ],
    );
  });

  testWidgets('applying a target forward leaves skipped weeks out', (
    tester,
  ) async {
    final exercise = ImportExercise(
      name: 'Row',
      muscleGroup: 'back',
      weekTargets: [
        for (final reps in [
          [8],
          <int>[],
          [6],
        ].indexed)
          ImportWeekTarget(
            weekIdx: reps.$1,
            reps: reps.$2,
            rir: [for (final _ in reps.$2) 2],
          ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ImportWeekEditSheet(
              ex: exercise,
              weekIdx: 0,
              numWeeks: 3,
              group: MuscleGroup.back,
              onChanged: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Apply from week 1'));
    await tester.tap(find.text('Apply from week 1'));
    await tester.pumpAndSettle();
    if (find.text('Replace targets').evaluate().isNotEmpty) {
      await tester.tap(find.text('Replace targets'));
      await tester.pumpAndSettle();
    }
    expect(
      [for (var week = 0; week < 3; week++) exercise.targetForWeek(week).reps],
      [
        [8],
        <int>[],
        [8],
      ],
    );
  });
}
