import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/models/meso_import_data.dart';
import 'package:strength_guru/models/workout_route.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/log_screen.dart';
import 'package:strength_guru/services/guidance_dismissal.dart';
import 'package:strength_guru/theme/app_shell.dart';
import 'package:strength_guru/widgets/set_row_done.dart';

Future<DayKey> seedWorkout(AppDatabase db) async {
  final plan = await db.importMesoFromPlan(
    MesoImportData(
      name: 'Training',
      numWeeks: 2,
      days: [
        ImportDay(
          dayIdx: 0,
          label: 'Upper body',
          exercises: [
            for (final name in ['DB press', 'DB row'])
              ImportExercise(
                name: name,
                muscleGroup: name == 'DB press' ? 'chest' : 'back',
                weekTargets: [
                  for (var week = 0; week < 2; week++)
                    ImportWeekTarget(
                      weekIdx: week,
                      reps: const [11, 10],
                      rir: const [2, 2],
                    ),
                ],
              ),
          ],
        ),
      ],
    ),
  );
  final previous = await db.getOrCreateSessionLog(plan.id, 0, 0);
  final day = await db.getDayOverride(plan.id, 0, 0);
  final press = (await db.getSlotsByIds([
    day!.exerciseIdsCsv.split(',').first,
  ])).single;
  await db.upsertSetEntry(
    sessionId: previous.id,
    exerciseId: press.exerciseId,
    slotId: press.id,
    setIndex: 0,
    weight: 32,
    reps: 10,
    rir: 3,
    done: true,
  );
  return DayKey(plan.id, 1, 0);
}

void main() {
  testWidgets('dismissing guidance and logging leave the week target alone', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(393, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final day = await seedWorkout(db);
    Future<String> targets() async =>
        '${await db.getWeekTargets(day.mesoId, day.weekIdx)}';
    final planned = await targets();
    var dismissed = <String>[];
    var route = WorkoutRoute(WorkoutRoute.session(day));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(db),
          guidanceDismissalStoreProvider.overrideWithValue(
            GuidanceDismissalStore(
              readValue: () async => dismissed,
              writeValue: (value) async => dismissed = value,
            ),
          ),
        ],
        child: AppShell(
          home: StatefulBuilder(
            builder: (context, setState) => LogScreen(
              route: route,
              onNavigate: (uri, {replace = false}) {
                setState(() => route = WorkoutRoute(uri));
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String text) async {
      await tester.ensureVisible(find.text(text));
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    await tap('Dismiss');
    expect(dismissed.single, startsWith('${day.mesoId}:1:0:'));
    expect(await targets(), planned);
    await tap('DB row');
    await tap('DB press');
    expect(find.text('Show suggestion'), findsOneWidget);
    await tap('Log set 1');
    expect(await targets(), planned);
    await tap('Skip');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('switching exercises restores the draft and cancelling an edit '
      'preserves the logged set and target', (tester) async {
    await tester.binding.setSurfaceSize(const Size(393, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final day = await seedWorkout(db);
    var route = WorkoutRoute(WorkoutRoute.session(day));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: AppShell(
          home: StatefulBuilder(
            builder: (context, setState) => LogScreen(
              route: route,
              onNavigate: (uri, {replace = false}) {
                setState(() => route = WorkoutRoute(uri));
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder field(String label) => find.byKey(ValueKey(label));
    String value(String label) =>
        tester.widget<TextField>(field(label)).controller!.text;
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    final target = find.text('32 kg × 11 · 2 RIR');
    expect(target, findsOneWidget);
    await tester.enterText(field('kg per hand'), '27.5');
    await tester.enterText(field('Reps'), '9');
    await tester.enterText(field('RIR'), '1');
    await tester.pumpAndSettle();
    await tap(find.text('DB row'));
    expect(value('kg per hand'), isEmpty);
    expect(find.text('Draft · 27.5 kg/hand · 9 reps · 1 RIR'), findsOneWidget);
    await tap(find.text('DB press'));
    expect(find.text('DRAFT RESTORED'), findsOneWidget);
    expect(value('kg per hand'), '27.5');
    expect(value('Reps'), '9');
    expect(value('RIR'), '1');
    expect(target, findsOneWidget);

    await tap(find.text('Log set 1'));
    expect(find.text('REST TIMER'), findsOneWidget);
    final completed = find.byType(SetRowDone);
    final saved = tester.widget<SetRowDone>(completed).entry;
    expect((saved.weight, saved.reps, saved.rir), (27.5, 9, 1));
    expect(saved.done, isTrue);
    await tap(completed);
    expect(target, findsOneWidget);
    await tester.enterText(field('Reps'), '7');
    await tester.pumpAndSettle();
    await tap(find.text('Cancel'));
    expect(tester.widget<SetRowDone>(completed).entry, saved);
    final session = await db.getSessionLog(day.mesoId, day.weekIdx, day.dayIdx);
    expect(await db.getSetsForSession(session!.id), [saved]);
    await tap(find.text('Skip'));
    expect(find.text('REST TIMER'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
