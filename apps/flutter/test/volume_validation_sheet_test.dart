import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/theme/app_shell.dart';
import 'package:strength_guru/widgets/volume_validation_sheet.dart';
import 'package:strength_guru_core/models/meso_import_data.dart';

void main() {
  for (final changesLater in [true, false]) {
    testWidgets(
      'the volume check ${changesLater ? 'explains' : 'omits'} what an AI fix '
      'leaves out',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(393, 1600));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final db = AppDatabase(NativeDatabase.memory());
        final meso = await db.importMesoFromPlan(
          MesoImportData(
            name: 'Block',
            numWeeks: 2,
            days: [
              ImportDay(
                dayIdx: 0,
                label: 'Push',
                exercises: [
                  ImportExercise(
                    name: 'Dips',
                    muscleGroup: 'chest',
                    weekTargets: [
                      ImportWeekTarget(weekIdx: 0, reps: [8, 8], rir: [2, 2]),
                    ],
                  ),
                ],
                changedWeeks: {if (changesLater) 1: []},
              ),
            ],
          ),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [dbProvider.overrideWithValue(db)],
            child: AppShell(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: VolumeValidationSheet(meso: meso),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Check this plan'));
        await tester.pumpAndSettle();
        expect(find.text('Fix with AI'), findsOneWidget);
        expect(
          find.textContaining('It leaves out supersets'),
          changesLater ? findsOneWidget : findsNothing,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await db.close();
      },
    );
  }
}
