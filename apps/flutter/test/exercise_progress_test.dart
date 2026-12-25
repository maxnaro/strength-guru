import 'package:drift/drift.dart' show InsertMode, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/exercise_progress_screen.dart';
import 'package:strength_guru/services/exercise_summaries.dart';
import 'package:strength_guru/theme/tokens.dart';

void main() {
  late AppDatabase db;

  Future<void> addPlan(String id, DateTime start, {bool active = false}) => db
      .into(db.mesocycles)
      .insert(
        MesocyclesCompanion.insert(
          id: id,
          name: id,
          startDate: start,
          isActive: Value(active),
          numWeeks: const Value(2),
        ),
      );

  Future<void> addExercise(String id, String name) => db
      .into(db.exercises)
      .insert(ExercisesCompanion.insert(id: id, name: name, group: 'chest'));

  Future<void> log(
    String plan,
    String exercise,
    DateTime at, {
    int week = 0,
    int set = 0,
    double? weight,
    int reps = 10,
    int? rir,
    bool done = true,
  }) async {
    final slot = '$plan-$exercise';
    await db
        .into(db.exerciseSlots)
        .insert(
          ExerciseSlotsCompanion.insert(
            id: slot,
            mesocycleId: plan,
            exerciseId: exercise,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    final session = await db.getOrCreateSessionLog(plan, week, 0);
    await db.upsertSetEntry(
      sessionId: session.id,
      exerciseId: exercise,
      slotId: slot,
      setIndex: set,
      weight: weight,
      reps: reps,
      rir: rir,
      done: done,
      loggedAt: at,
    );
  }

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await addPlan('Older', DateTime(2024));
    await addPlan('Current', DateTime(2025), active: true);
    await addExercise('bench', 'Bench press');
    await addExercise('dip', 'Dip');
    await addExercise('fly', 'Cable fly');
    await addExercise('unused', 'Unused press');
  });
  tearDown(() => db.close());

  Future<void> show(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(393, 852));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: const Scaffold(body: ExerciseList()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }

  String date(DateTime at) => DateFormat('d MMM yyyy').format(at);

  test(
    'summaries use the latest estimate across plans, most recent first',
    () async {
      await log('Older', 'bench', DateTime(2024, 1, 1), weight: 120);
      await log('Current', 'bench', DateTime(2025, 1, 1), weight: 90);
      await log('Current', 'bench', DateTime(2025, 1, 1), set: 1, weight: 75);
      await log('Current', 'bench', DateTime(2025, 1, 8), week: 1, reps: 15);
      await log('Older', 'dip', DateTime(2024, 1, 2), reps: 12);
      await log('Current', 'fly', DateTime(2025, 2, 1), done: false);

      final summaries = await exerciseSummaries(db);
      expect(summaries.map((s) => s.exercise.id), ['bench', 'dip']);
      final bench = summaries.first;
      expect(bench.lastTrained, DateTime(2025, 1, 8));
      expect(bench.latestEstimate!.estimate, 120);
      expect(bench.latestEstimate!.date, DateTime(2025, 1, 1));
      expect(summaries.last.latestEstimate, isNull);
      expect(summaries.last.latestReps!.reps, 12);
    },
  );

  testWidgets('the list searches by name and follows newly logged sets', (
    tester,
  ) async {
    await show(tester);
    expect(find.textContaining('Log a set'), findsOneWidget);

    await log('Current', 'bench', DateTime(2025, 1, 1), weight: 90);
    await log('Older', 'dip', DateTime(2024, 1, 2), reps: 12);
    await tester.pumpAndSettle();
    expect(
      find.text('Est. 1RM 120 kg · ${date(DateTime(2025, 1, 1))}'),
      findsOneWidget,
    );
    expect(
      find.text('Best 12 reps · ${date(DateTime(2024, 1, 2))}'),
      findsOneWidget,
    );
    expect(find.text('Unused press'), findsNothing);

    await tester.enterText(find.byType(TextField), 'BEN');
    await tester.pumpAndSettle();
    expect(find.text('Bench press'), findsOneWidget);
    expect(find.text('Dip'), findsNothing);

    await tester.enterText(find.byType(TextField), 'squat');
    await tester.pumpAndSettle();
    expect(find.text('No exercises match "squat".'), findsOneWidget);
    await close(tester);
  });

  testWidgets('the estimate counts reps in reserve and shows them', (
    tester,
  ) async {
    await log('Current', 'bench', DateTime(2025, 1, 1), weight: 90, rir: 2);
    await show(tester);
    expect(
      find.text('Est. 1RM 126 kg · ${date(DateTime(2025, 1, 1))}'),
      findsOneWidget,
    );
    await tester.tap(find.text('Bench press'));
    await tester.pumpAndSettle();
    expect(
      find.text('Epley estimate = load × (1 + (reps + RIR) ÷ 30)'),
      findsOneWidget,
    );
    expect(find.text('90 kg × 10 reps · 2 RIR'), findsOneWidget);
    expect(find.text('126 kg'), findsOneWidget);
    await close(tester);
  });

  testWidgets('an exercise from an older plan keeps its records', (
    tester,
  ) async {
    await log('Older', 'dip', DateTime(2024, 1, 2), weight: 30);
    await show(tester);
    await tester.tap(find.text('Dip'));
    await tester.pumpAndSettle();
    expect(
      find.text('Nothing logged for this exercise in the current plan.'),
      findsOneWidget,
    );
    expect(find.text('Records across plans'), findsOneWidget);
    expect(find.text('Best · 40 kg'), findsOneWidget);
    await close(tester);
  });

  testWidgets('the list and detail work without an active plan', (
    tester,
  ) async {
    await db.customStatement('UPDATE mesocycles SET is_active = 0');
    await log('Older', 'bench', DateTime(2024, 1, 2), weight: 90);
    await show(tester);
    await tester.tap(find.text('Bench press'));
    await tester.pumpAndSettle();
    expect(find.text('No active plan.'), findsOneWidget);
    expect(find.text('Best · 120 kg'), findsOneWidget);
    await close(tester);
  });
}
