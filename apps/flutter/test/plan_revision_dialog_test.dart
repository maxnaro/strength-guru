import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/models/meso_import_data.dart';
import 'package:strength_guru/models/plan_revision_diff.dart';
import 'package:strength_guru/theme/sg_atoms.dart';
import 'package:strength_guru/theme/tokens.dart';
import 'package:strength_guru/widgets/plan_revision_dialog.dart';

MesoImportData _plan(String exercise) => MesoImportData(
  name: 'Lower body',
  numWeeks: 1,
  days: [
    ImportDay(
      dayIdx: 0,
      label: 'Lower',
      exercises: [
        ImportExercise(
          name: exercise,
          muscleGroup: 'quads',
          weekTargets: const [
            ImportWeekTarget(weekIdx: 0, reps: [8, 8], rir: [2, 2]),
          ],
        ),
      ],
    ),
  ],
);

void main() {
  test('a revision of the order in one week is a change', () {
    MesoImportData plan(List<int?> squat, List<int?> curl) => MesoImportData(
      name: 'Lower body',
      numWeeks: 2,
      days: [
        ImportDay(
          dayIdx: 0,
          label: 'Lower',
          exercises: [
            for (final (name, positions) in [('Squat', squat), ('Curl', curl)])
              ImportExercise(
                name: name,
                muscleGroup: 'quads',
                weekTargets: [
                  for (final (week, position) in positions.indexed)
                    ImportWeekTarget(
                      weekIdx: week,
                      reps: [8],
                      rir: [2],
                      position: position,
                    ),
                ],
              ),
          ],
        ),
      ],
    );
    final original = plan([null, 1], [null, 0]);
    expect(planRevisionDiff(original, original), isEmpty);
    expect(planRevisionDiff(original, plan([null, null], [null, null])), [
      (
        label: 'Day 1 · Week 2 · Order',
        before: 'Curl, Squat',
        after: 'Squat, Curl',
      ),
    ]);
  });

  testWidgets(
    'previews a revision and passes follow-ups the current proposal',
    (tester) async {
      final original = _plan('Squat');
      final first = _plan('Leg Press');
      final second = _plan('Hack Squat');
      final requests = <(MesoImportData, String)>[];
      final accepted = <MesoImportData>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            body: Builder(
              builder: (context) => SGButton.solid(
                label: 'Open revisions',
                onTap: () => showDialog<MesoImportData>(
                  context: context,
                  builder: (_) => PlanRevisionDialog(
                    original: original,
                    propose: (current, request) async {
                      requests.add((current, request));
                      return requests.length == 1 ? first : second;
                    },
                    accept: (proposal) async => accepted.add(proposal),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open revisions'));
      await tester.pumpAndSettle();

      Future<void> preview(String request) async {
        await tester.ensureVisible(find.byType(TextField));
        await tester.enterText(find.byType(TextField), request);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Preview changes'));
        await tester.tap(find.text('Preview changes'));
        await tester.pumpAndSettle();
      }

      await preview('Use a leg press');
      expect(find.text('Day 1 · Squat'), findsOneWidget);
      expect(find.text('Day 1 · Leg Press'), findsOneWidget);
      expect(accepted, isEmpty);
      expect(original.days.single.exercises.single.name, 'Squat');

      await preview('Use a hack squat instead');
      expect(requests, [
        (original, 'Use a leg press'),
        (first, 'Use a hack squat instead'),
      ]);
      expect(find.text('Day 1 · Hack Squat'), findsOneWidget);
      await tester.tap(find.text('Accept changes'));
      await tester.pumpAndSettle();
      expect(accepted, [second]);
    },
  );

  testWidgets('can be left while a revision is running', (tester) async {
    final pending = Completer<MesoImportData>();
    var left = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: PlanRevisionDialog(
          original: _plan('Squat'),
          propose: (_, _) => pending.future,
          accept: (_) async {},
          onBackground: () => left++,
        ),
      ),
    );
    expect(find.text('Continue in background'), findsNothing);
    await tester.enterText(find.byType(TextField), 'Use a leg press');
    await tester.pump();
    await tester.tap(find.text('Preview changes'));
    await tester.pump();
    await tester.tap(find.text('Continue in background'));
    expect(left, 1);
  });
}
