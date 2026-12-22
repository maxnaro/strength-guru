import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/history_import_screen.dart';
import 'package:strength_guru/services/block_records.dart';
import 'package:strength_guru/services/weekly_review.dart';
import 'package:strength_guru/theme/app_shell.dart';

const header = 'Date,Workout Name,Exercise Name,Set Order,Weight,Reps,RPE';
final export = [
  header,
  '2025-04-01 18:00:00,Upper,Bench Press (Barbell),W,95,5,',
  '2025-04-01 18:00:00,Upper,Bench Press (Barbell),1,135,5,8',
  '2025-04-01 18:00:00,Upper,Bench Press (Barbell),2,135,5,8',
  '2025-04-01 18:00:00,Upper,Sled Drag Special,1,225,3,',
  'yesterday,Upper,Sled Drag Special,1,225,3,',
].join('\n');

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

Future<AppDatabase> open(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(393, 2000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await db.findOrCreateExerciseByName('Barbell Bench Press', 'chest');
  await tester.pumpWidget(
    ProviderScope(
      overrides: [dbProvider.overrideWithValue(db)],
      child: AppShell(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => HistoryImportScreen(
                  pickFile: () async => utf8.encode(export),
                ),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Choose CSV file'));
  await tester.pumpAndSettle();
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
}
