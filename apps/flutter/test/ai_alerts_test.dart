import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/meso_import_screen.dart';
import 'package:strength_guru/services/api.dart';
import 'package:strength_guru/theme/tokens.dart';
import 'package:strength_guru/widgets/ai_alerts.dart';
import 'package:strength_guru/widgets/ai_jobs_sheet.dart';

import 'ai_job_fakes.dart';

void main() {
  late FakeDrafts drafts;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> open(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(600, 852));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(db),
          syncClientProvider.overrideWithValue(drafts),
          apiProvider.overrideWithValue(drafts.api),
        ],
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: AiAlerts(
            child: Scaffold(
              body: Builder(
                builder: (context) => Column(
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              const MesoImportScreen(csvContent: 'Squat,3x8'),
                        ),
                      ),
                      child: const Text('Start import'),
                    ),
                    const Expanded(child: SizedBox()),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.tap(find.text(label));
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  }

  setUp(() => drafts = FakeDrafts());

  testWidgets('a left import announces itself and opens its review', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'Start import');
    expect(
      find.text("You can leave. We'll tell you when it's ready."),
      findsOneWidget,
    );
    await tap(tester, 'Continue in background');
    expect(find.text('Start import'), findsOneWidget);
    drafts.complete('job-1');
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(find.text('Import ready'), findsOneWidget);
    await tap(tester, 'Review');
    expect(find.text('Save reviewed plan'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a watched import opens its review without an alert', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'Start import');
    drafts.complete('job-1');
    await tester.pump(const Duration(seconds: 6));
    await settle(tester);
    expect(find.text('Save reviewed plan'), findsOneWidget);
    expect(find.text('Import ready'), findsNothing);
    await close(tester);
  });

  testWidgets('a failed import can be retried from its alert', (tester) async {
    await open(tester);
    await tap(tester, 'Start import');
    await tap(tester, 'Continue in background');
    drafts.fail('job-1');
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(find.text('CSV import failed'), findsOneWidget);
    await tap(tester, 'View');
    expect(find.text('The model stopped.'), findsOneWidget);
    await tap(tester, 'Retry');
    expect(drafts.submitted, 2);
    await close(tester);
  });

  testWidgets('a left revision returns with its proposal unapplied', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'Start import');
    drafts.complete('job-1');
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
    await tap(tester, 'Revise with AI');
    await tester.enterText(find.byType(TextField).last, 'Use a leg press');
    await settle(tester);
    await tap(tester, 'Preview changes');
    await tap(tester, 'Continue in background');
    expect(find.text('Start import'), findsOneWidget);

    drafts.jobs['job-2'] = {
      'id': 'job-2',
      'state': 'complete',
      'progress': 'Complete',
      'result': planJson('Finished plan', 'Leg Press'),
    };
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(find.text('Changes ready'), findsOneWidget);
    await tap(tester, 'Review');
    expect(find.text('You · Use a leg press'), findsOneWidget);
    expect(find.text('Day 1 · Leg Press'), findsOneWidget);
    await tap(tester, 'Accept changes');
    expect(find.text('Save reviewed plan'), findsOneWidget);
    expect(
      drafts.values.keys.where((key) => key.startsWith('track:')),
      hasLength(1),
    );
    await close(tester);
  });

  testWidgets('an earlier proposal can be accepted after a follow-up fails', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'Start import');
    drafts.complete('job-1');
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
    await tap(tester, 'Revise with AI');
    for (final (request, finish) in [
      ('Rename it', () => drafts.complete('job-2', 'Renamed plan')),
      ('Add a day', () => drafts.fail('job-3')),
    ]) {
      await tester.enterText(find.byType(TextField).last, request);
      await settle(tester);
      await tap(tester, 'Preview changes');
      finish();
      await tester.pump(const Duration(seconds: 2));
      await settle(tester);
    }
    expect(find.text('The model stopped.'), findsOneWidget);
    await tap(tester, 'Accept changes');
    expect(find.text('Renamed plan'), findsOneWidget);
    expect(
      drafts.values.keys.where((key) => key.startsWith('track:')),
      hasLength(1),
    );
    await close(tester);
  });

  testWidgets('saved jobs lists a revision in place of its draft', (
    tester,
  ) async {
    drafts.values.addAll({
      'active:parent': 'job-1',
      'review:parent': planJson('Draft'),
      'active:child': 'job-2',
      'track:child': {
        'kind': 'revision',
        'notify': false,
        'revision': {'parent': 'parent'},
      },
    });
    drafts.jobs['job-2'] = {
      'id': 'job-2',
      'kind': 'fix',
      'state': 'running',
      'progress': 'Working',
    };
    drafts.complete('job-1');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          syncClientProvider.overrideWithValue(drafts),
          apiProvider.overrideWithValue(drafts.api),
        ],
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: const Scaffold(body: AiJobsSheet()),
        ),
      ),
    );
    await settle(tester);
    expect(find.text('Plan changes'), findsOneWidget);
    expect(find.text('Working'), findsOneWidget);
    expect(find.text('Ready to review'), findsNothing);
    drafts.complete('job-2');
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    expect(find.text('Ready to review'), findsOneWidget);
    await close(tester);
  });
}
