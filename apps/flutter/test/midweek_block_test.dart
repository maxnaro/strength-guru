import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/main.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/theme/app_shell.dart';
import 'package:strength_guru_core/seed/seeder.dart';

void main() {
  test('block days run from the start date', () {
    final meso = Mesocycle(
      id: 'm',
      name: 'Midweek',
      startDate: DateTime(2024, 1, 3),
      isActive: true,
      numWeeks: 2,
      deloadWeeks: '',
    );
    expect(dayAt(meso, 0), const DayKey('m', 0, 2));
    expect(dayAt(meso, 5), const DayKey('m', 0, 0));
    expect(dayAt(meso, 7), const DayKey('m', 1, 2));
    for (var elapsed = 0; elapsed < 14; elapsed++) {
      expect(daysIntoBlock(meso, dayAt(meso, elapsed)), elapsed);
    }
  });

  testWidgets('next training day follows the calendar in a midweek block', (
    tester,
  ) async {
    final today = DateTime.now();
    await tester.binding.setSurfaceSize(const Size(393, 852));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());
    await Seeder.seedExerciseLibrary(db);

    final meso = await db.createMeso('Midweek');
    final exercise = (await db.allExercises()).first;
    final slot = await db.createExerciseSlot(meso.id, exercise.id);
    await db.setDayOverride(meso.id, -1, (today.weekday + 5) % 7, [slot.id]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: const AppShell(home: RootScaffold()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next training day'));
    await tester.pumpAndSettle();

    final yesterday = DateFormat.EEEE().format(
      today.subtract(const Duration(days: 1)),
    );
    expect(find.text('WEEK 1 · $yesterday'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await db.close();
  });
}
