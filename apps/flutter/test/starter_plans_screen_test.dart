import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/main.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/starter_plans_screen.dart';
import 'package:strength_guru/theme/app_shell.dart';
import 'package:strength_guru_core/data/starter_plans.dart';
import 'package:strength_guru_core/models/starter_plan.dart';
import 'package:strength_guru_core/seed/seeder.dart';

void main() {
  test('the first session is today or the next training day of week one', () {
    const dayIdxs = [0, 2, 4];
    const expected = [0, 2, 2, 4, 4, 0, 0];
    for (var today = 0; today < 7; today++) {
      final first = firstSessionDay(
        'meso',
        dayIdxs,
        DateTime(2024, 1, 1 + today),
      );
      expect(first, DayKey('meso', 0, expected[today]));
    }
  });

  testWidgets('filters start from the requested goal and days', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: StarterPlansScreen(goal: StarterGoal.strength, daysPerWeek: 4),
        ),
      ),
    );
    expect(find.text('Upper/Lower Strength'), findsOneWidget);
    expect(find.text('Upper/Lower Size'), findsNothing);
    await tester.tap(find.text('Size'));
    await tester.pumpAndSettle();
    expect(find.text('Upper/Lower Size'), findsOneWidget);
    await tester.tap(find.text('Upper/Lower Size'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('6 D'), 200);
    expect(find.text('6 D'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('previews and copies a plan without inference', (tester) async {
    await tester.binding.setSurfaceSize(const Size(393, 852));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());
    await Seeder.seedExerciseLibrary(db);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(db),
          llmServiceProvider.overrideWith(
            (ref) => throw StateError('No inference service'),
          ),
        ],
        child: const AppShell(home: RootScaffold()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Starter plans'));
    await tester.pumpAndSettle();

    final plan = starterPlans.firstWhere(
      (plan) => plan.goal == StarterGoal.mix && plan.daysPerWeek == 3,
    );
    await tester.tap(find.text(plan.name));
    await tester.pumpAndSettle();
    expect(find.text('Weekly sets per muscle'), findsOneWidget);
    expect(
      find.text(
        'Deload: week ${plan.build().deloadWeeks.map((w) => w + 1).join(', ')}',
      ),
      findsOneWidget,
    );
    expect(find.text(plan.progression), findsOneWidget);
    expect(await db.getActiveMesocycle(), isNull);

    await tester.tap(find.text('Use this plan'));
    await tester.pumpAndSettle();
    final meso = (await db.getActiveMesocycle())!;
    expect(meso.name, plan.name);
    expect(meso.deloadWeeks, plan.build().deloadWeeks.join(','));
    final data = plan.build();
    final first = firstSessionDay(
      meso.id,
      data.days.map((d) => d.dayIdx),
      DateTime.now(),
    );
    final opening = data.days.firstWhere((d) => d.dayIdx == first.dayIdx);
    expect(find.byType(StarterPlansScreen), findsNothing);
    expect(find.text(opening.exercises.first.name), findsWidgets);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await db.close();
  });
}
