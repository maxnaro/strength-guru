import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/theme/app_shell.dart';
import 'package:strength_guru/theme/groups.dart';
import 'package:strength_guru/widgets/progression_wizard_sheet.dart';

void main() {
  Future<(AppDatabase, String, String)> showWizard(
    WidgetTester tester,
    List<int> weeks,
  ) async {
    await tester.binding.setSurfaceSize(const Size(393, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());
    final meso = await db.createMeso('Block');
    final dips = await db.findOrCreateExerciseByName('Dips', 'chest');
    final slot = await db.createExerciseSlot(meso.id, dips.id);
    for (final week in weeks) {
      await db.setDayOverride(meso.id, week, 0, [slot.id]);
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: AppShell(
          home: Scaffold(
            body: ExerciseProgressionSheet(
              mesoId: meso.id,
              numWeeks: meso.numWeeks,
              weeks: weeks,
              slotId: slot.id,
              exerciseName: 'Dips',
              group: MuscleGroup.chest,
              initialTarget: WeekTarget(
                mesocycleId: meso.id,
                weekIdx: weeks.first,
                slotId: slot.id,
                reps: [6],
                rir: [3],
              ),
              deloadWeeks: const {1},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (db, meso.id, slot.id);
  }

  testWidgets('a progression names its first and last training weeks', (
    tester,
  ) async {
    final (db, _, _) = await showWizard(tester, [1, 2, 3]);
    expect(find.text('START · W3'), findsOneWidget);
    expect(find.text('FINISH · W4'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await db.close();
  });

  testWidgets('one training week takes its target as entered', (tester) async {
    final (db, mesoId, slotId) = await showWizard(tester, [1, 2]);
    expect(find.textContaining('FINISH'), findsNothing);
    await tester.tap(find.byIcon(Icons.add).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply arc'));
    await tester.pumpAndSettle();
    final target = await db.getWeekTarget(mesoId, 2, slotId);
    expect(target?.reps, [7]);
    expect(target?.rir, [3]);
    await tester.pumpWidget(const SizedBox.shrink());
    await db.close();
  });
}
