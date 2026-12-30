import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/models/workout_route.dart';
import 'package:strength_guru/services/plan_files.dart';
import 'package:strength_guru/theme/app_shell.dart';
import 'package:strength_guru/theme/sg_atoms.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/widgets/meso_switcher.dart';
import 'package:strength_guru_core/data/starter_plans.dart';
import 'package:strength_guru_core/models/meso_import_data.dart';
import 'package:strength_guru_core/seed/seeder.dart';
import 'package:strength_guru_core/services/plan_file.dart';

Future<AppDatabase> openSwitcher(
  WidgetTester tester, {
  Future<Uint8List?> Function()? pick,
  Future<void> Function(Uint8List)? share,
}) async {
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
        planFilePickerProvider.overrideWithValue(pick ?? () async => null),
        planFileSharerProvider.overrideWithValue(share ?? (_) async {}),
      ],
      child: AppShell(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showSGSheet(
                context,
                maxHeightFraction: 0.9,
                child: const MesoSwitcher(),
              ),
              child: const Text('Blocks'),
            ),
          ),
        ),
      ),
    ),
  );
  return db;
}

Future<void> tapText(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.pumpAndSettle();
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

Future<void> close(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
  await db.close();
}

void main() {
  final plan = starterPlans.first;

  testWidgets('previews, renames and shares a block', (tester) async {
    Uint8List? shared;
    final db = await openSwitcher(
      tester,
      share: (bytes) async => shared = bytes,
    );
    await db.importMesoFromPlan(plan.build());
    await tapText(tester, 'Blocks');
    await tester.tap(find.byTooltip('Actions for ${plan.name}'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Share plan');

    expect(find.text('Included'), findsOneWidget);
    expect(find.text('Not included'), findsOneWidget);
    expect(shared, isNull);
    await tester.enterText(find.byType(TextField), 'For a friend');
    await tester.scrollUntilVisible(
      find.text('Weekly sets per muscle'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Share file'));
    await tester.pumpAndSettle();

    final data = decodePlanFile(shared!);
    expect(data.name, 'For a friend');
    expect(data.days.length, plan.build().days.length);
    expect((await db.getActiveMesocycle())!.name, plan.name);
    expect(tester.takeException(), isNull);
    await close(tester, db);
  });

  testWidgets('previews and imports a shared plan as a new block', (
    tester,
  ) async {
    final file = encodePlanFile(plan.build()..name = 'From a friend');
    final db = await openSwitcher(tester, pick: () async => file);
    await db.createMeso('Mine');
    await tapText(tester, 'Blocks');
    await tapText(tester, 'Import shared plan');

    expect(find.text('From a friend'), findsOneWidget);
    expect(find.textContaining('becomes your active plan'), findsOneWidget);
    expect(find.text('Deload: week 5'), findsOneWidget);
    expect((await db.getActiveMesocycle())!.name, 'Mine');

    await tester.tap(find.text('Import plan'));
    await tester.pumpAndSettle();
    final meso = (await db.getActiveMesocycle())!;
    expect(meso.name, 'From a friend');
    expect(meso.deloadWeeks, '4');
    expect(await db.select(db.mesocycles).get(), hasLength(2));
    expect(tester.takeException(), isNull);
    await close(tester, db);
  });

  testWidgets('a plan that starts empty opens on its first training week', (
    tester,
  ) async {
    final source = plan.build();
    final monday = source.days.firstWhere((day) => day.exercises.isNotEmpty);
    final file = encodePlanFile(
      MesoImportData(
        name: 'Starts later',
        numWeeks: source.numWeeks,
        days: [
          ImportDay(
            dayIdx: 0,
            label: 'Push',
            exercises: [],
            changedWeeks: {1: monday.exercises},
          ),
        ],
      ),
    );
    final db = await openSwitcher(tester, pick: () async => file);
    await tapText(tester, 'Blocks');
    await tapText(tester, 'Import shared plan');
    final container = ProviderScope.containerOf(
      tester.element(find.text('Import plan')),
    );
    Uri? opened;
    container.listen(workoutRequestProvider, (_, next) => opened = next);
    await tester.tap(find.text('Import plan'));
    await tester.pumpAndSettle();
    final meso = (await db.getActiveMesocycle())!;
    expect(opened, WorkoutRoute.session(DayKey(meso.id, 1, 0)));
    await close(tester, db);
  });

  testWidgets('explains an invalid file and writes nothing', (tester) async {
    final file = utf8.encode('{"format":"strength-guru-plan","version":9}');
    final db = await openSwitcher(tester, pick: () async => file);
    await tapText(tester, 'Blocks');
    await tapText(tester, 'Import shared plan');

    expect(find.textContaining('newer version'), findsOneWidget);
    expect(find.text('Import plan'), findsNothing);
    expect(await db.select(db.mesocycles).get(), isEmpty);
    await close(tester, db);
  });
}
