import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/models/history_import_data.dart';
import 'package:strength_guru/models/workout_route.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/history_import_screen.dart';
import 'package:strength_guru/screens/log_screen.dart';
import 'package:strength_guru/screens/meso_screen.dart';
import 'package:strength_guru/services/block_records.dart';
import 'package:strength_guru/services/weekly_review.dart';
import 'package:strength_guru/theme/app_shell.dart';
import 'package:strength_guru/widgets/meso_switcher.dart';

const header = 'Date,Workout Name,Exercise Name,Set Order,Weight,Reps,RPE';
final export = [
  header,
  '2025-04-01 18:00:00,Upper,Bench Press (Barbell),W,95,5,',
  '2025-04-01 18:00:00,Upper,Bench Press (Barbell),1,135,5,8',
  '2025-04-01 18:00:00,Upper,Bench Press (Barbell),2,135,5,8',
  '2025-04-01 18:00:00,Upper,Sled Drag Special,1,225,3,',
  'yesterday,Upper,Sled Drag Special,1,225,3,',
].join('\n');

var picked = export;

Future<void> openImport(WidgetTester tester, String csv) async {
  picked = csv;
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Choose CSV file'));
  await tester.pumpAndSettle();
}

Future<void> tapText(WidgetTester tester, String text) async {
  await tester.scrollUntilVisible(
    find.text(text),
    200,
    scrollable: find.byType(Scrollable).last,
  );
  await tester.ensureVisible(find.text(text));
  await tester.pumpAndSettle();
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

Future<AppDatabase> open(
  WidgetTester tester, {
  String library = 'chest',
}) async {
  await tester.binding.setSurfaceSize(const Size(393, 2000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await db.findOrCreateExerciseByName('Barbell Bench Press', library);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [dbProvider.overrideWithValue(db)],
      child: AppShell(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => HistoryImportScreen(
                  pickFile: () async => utf8.encode(picked),
                ),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await openImport(tester, export);
  return db;
}

void main() {
  testWidgets('asks for the unit, previews and can be cancelled without '
      'writing', (tester) async {
    final db = await open(tester);
    expect(find.textContaining('Choose one to continue'), findsOneWidget);
    expect(find.text('Matches Barbell Bench Press'), findsOneWidget);
    expect(find.textContaining('New exercise'), findsOneWidget);

    await tester.tap(find.text('pounds'));
    await tester.pumpAndSettle();
    expect(find.text('3 sets · 13 reps'), findsOneWidget);
    expect(find.text('918.52 kg volume'), findsOneWidget);
    expect(find.text('Line 6: Unrecognised date "yesterday".'), findsOneWidget);

    await tapText(tester, 'Sled Drag Special');
    await tester.tap(find.text('Create new exercise'));
    await tester.pumpAndSettle();

    await tapText(tester, 'Cancel');
    expect(await db.select(db.mesocycles).get(), isEmpty);
    expect(await db.select(db.setEntries).get(), isEmpty);
    expect(await db.select(db.settings).get(), isEmpty);
    expect(await db.allExercises(), hasLength(1));
  });

  testWidgets('imports history that reports and records can read', (
    tester,
  ) async {
    final db = await open(tester);
    await tester.tap(find.text('pounds'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Import 3 sets');
    expect(find.textContaining('Imported 3 new sets'), findsOneWidget);

    final block = (await db.select(db.mesocycles).get()).single;
    expect(block.name, 'Strong history 2025');
    final review = await loadWeeklyReview(db, block, 13);
    expect(review.sets, 3);
    expect(review.plannedSets, 0);
    expect(review.scheduledDays, 0);
    final bench = (await db.exercisesByNames(['Barbell Bench Press'])).single;
    final records = await blockRecords(db, bench.id, TrendMetric.load);
    expect(records.single.score, closeTo(61.23, 0.01));
    final previous = await db.previousSetEntry(
      exerciseId: bench.id,
      setIndex: 1,
    );
    expect(previous!.reps, 5);
  });

  testWidgets('offers to change a match from an old muscle group', (
    tester,
  ) async {
    final db = await open(tester, library: 'Legs');
    await tapText(tester, 'Bench Press (Barbell)');
    expect(find.text('Create new exercise'), findsOneWidget);
    expect(await db.select(db.mesocycles).get(), isEmpty);
  });

  testWidgets('an account with only history blocks is offered a first plan', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final current = await db.createMeso('Current');
    await db.importHistory(
      HistoryImportData(
        source: HistorySource.hevy,
        year: 2025,
        startDate: DateTime(2024, 12, 30, 12),
        exercises: const [HistoryExercise(title: 'Squat', name: 'Squat')],
        workouts: [
          HistoryWorkout(
            start: '2025-04-01T10:00:00',
            at: DateTime.utc(2025, 4, 1, 10),
            sets: const [HistorySet(exercise: 0, ordinal: 0, reps: 5)],
          ),
        ],
      ),
    );
    await db.deleteMeso(current.id);
    for (final screen in [
      MesoScreen(onOpenLog: (_) {}),
      LogScreen(
        route: WorkoutRoute(Uri(path: '/today')),
        onNavigate: (_, {replace = false}) {},
      ),
    ]) {
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [dbProvider.overrideWithValue(db)],
          child: AppShell(home: screen),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('View imported history'), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a history block offers no way to move its dates', (
    tester,
  ) async {
    final db = await open(tester);
    await tapText(tester, 'pounds');
    await tapText(tester, 'Import 3 sets');
    final block = (await db.select(db.mesocycles).get()).single;
    await db.activateMeso(block.id);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [dbProvider.overrideWithValue(db)],
        child: AppShell(home: MesoScreen(onOpenLog: (_) {})),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('+ Add week'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Week 1 options').first);
    await tester.pumpAndSettle();
    expect(find.text('Mark as deload'), findsOneWidget);
    expect(find.text('Set as current week'), findsNothing);
    expect(find.text('Delete week'), findsNothing);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [dbProvider.overrideWithValue(db)],
        child: const AppShell(home: Scaffold(body: MesoSwitcher())),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Actions for ${block.name}'));
    await tester.pumpAndSettle();
    expect(find.text('Rename'), findsOneWidget);
    expect(find.text('Share plan'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('an imported day lists its sets without a day plan', (
    tester,
  ) async {
    final db = await open(tester);
    await tapText(tester, 'pounds');
    await tapText(tester, 'Import 3 sets');
    final session = (await db.select(db.sessionLogs).get()).single;
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [dbProvider.overrideWithValue(db)],
        child: AppShell(
          home: LogScreen(
            route: WorkoutRoute(
              WorkoutRoute.session(
                DayKey(session.mesocycleId, session.weekIdx, session.dayIdx),
              ),
            ),
            onNavigate: (_, {replace = false}) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Barbell Bench Press'), findsOneWidget);
    expect(find.text('Sled Drag Special'), findsOneWidget);
    expect(find.textContaining('61.23'), findsNWidgets(2));
    expect(find.text('Rest day'), findsNothing);
    expect(find.text('Next training day'), findsNothing);
    expect(find.text('Edit'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('says which changed sets were left alone', (tester) async {
    final db = await open(tester);
    await tapText(tester, 'pounds');
    await tapText(tester, 'Import 3 sets');
    await tapText(tester, 'Done');
    final edited = export
        .replaceFirst(',2,135,5,8', ',2,140,4,8')
        .split('\n')
        .where((row) => !row.startsWith('yesterday'))
        .join('\n');
    await openImport(tester, edited);
    await tapText(tester, 'pounds');
    await tapText(tester, 'Import 3 sets');
    expect(find.textContaining('already here'), findsNothing);
    expect(find.textContaining('1 set differs'), findsOneWidget);
    expect(await db.select(db.setEntries).get(), hasLength(3));
  });

  testWidgets('warns before overriding a stated unit', (tester) async {
    await open(tester);
    await tapText(tester, 'Cancel');
    await openImport(
      tester,
      'Date,Exercise Name,Set Order,Weight (kg),Reps\n'
      '2025-04-01 10:00:00,Squat,1,100,5',
    );
    expect(find.textContaining('The file states kg'), findsNothing);
    await tapText(tester, 'pounds');
    expect(find.textContaining('The file states kg'), findsOneWidget);
  });

  testWidgets('says that only some rows lack a unit', (tester) async {
    await open(tester);
    await tapText(tester, 'Cancel');
    await openImport(
      tester,
      'Date,Exercise Name,Set Order,Weight,Weight Unit,Reps\n'
      '2025-04-01 10:00:00,Squat,1,100,kg,5\n'
      '2025-04-01 10:00:00,Squat,2,100,,5',
    );
    expect(find.textContaining('Some rows'), findsOneWidget);
  });
}
