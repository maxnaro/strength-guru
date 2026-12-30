import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/main.dart';
import 'package:strength_guru/models/workout_route.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/log_screen.dart';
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

    final yesterday = DateFormat.E().format(
      today.subtract(const Duration(days: 1)),
    );
    expect(find.text('$yesterday · Week 1'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await db.close();
  });

  testWidgets('an open workout offers the new day after midnight', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(393, 852));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());
    await Seeder.seedExerciseLibrary(db);
    await db.createMeso('Midweek');
    await db
        .update(db.mesocycles)
        .write(
          MesocyclesCompanion(
            startDate: Value(DateTime(2024, 1, 1)),
            numWeeks: const Value(2),
          ),
        );
    var now = DateTime(2024, 1, 2, 23, 50);
    var route = WorkoutRoute(WorkoutRoute.session(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
        ],
        child: AppShell(
          home: StatefulBuilder(
            builder: (context, setState) => LogScreen(
              route: route,
              onNavigate: (uri, {bool replace = false}) {
                if (uri != route.uri) {
                  setState(() => route = WorkoutRoute(uri));
                }
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tue · Week 1'));
    await tester.pumpAndSettle();
    expect(find.text('Today'), findsNothing);
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();

    now = DateTime(2024, 1, 3, 0, 10);
    await tester.tap(find.text('Tue · Week 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(find.text('Wed · Week 1'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await db.close();
  });

  testWidgets(
    'next day after Sunday opens Monday of week 1 in a midweek block',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(393, 852));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = AppDatabase(NativeDatabase.memory());
      await Seeder.seedExerciseLibrary(db);

      final meso = await db.createMeso('Midweek');
      await db
          .update(db.mesocycles)
          .write(
            MesocyclesCompanion(
              startDate: Value(DateTime(2024, 1, 3)),
              numWeeks: const Value(2),
            ),
          );
      Uri? navigated;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [dbProvider.overrideWithValue(db)],
          child: AppShell(
            home: LogScreen(
              route: WorkoutRoute(WorkoutRoute.session(DayKey(meso.id, 0, 6))),
              onNavigate: (uri, {bool replace = false}) => navigated = uri,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sun · Week 1'), findsOneWidget);

      await tester.tap(find.byTooltip('Next day'));
      await tester.pumpAndSettle();
      expect(navigated, WorkoutRoute.session(DayKey(meso.id, 0, 0)));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await db.close();
    },
  );
}
