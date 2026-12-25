import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/weekly_review_screen.dart';
import 'package:strength_guru/services/api.dart';
import 'package:strength_guru/theme/tokens.dart';
import 'package:strength_guru/widgets/ai_alerts.dart';
import 'package:strength_guru_core/sync/client.dart';

import 'workout_logger_test.dart' show seedWorkout;

void main() {
  const ask = 'Send review summary for AI interpretation';
  late Completer<http.Response> answer;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> open(WidgetTester tester) async {
    answer = Completer();
    await tester.binding.setSurfaceSize(const Size(393, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await seedWorkout(db);
    await db.customStatement(
      'INSERT OR IGNORE INTO session_logs (id, mesocycle_id, week_idx, day_idx) '
      "SELECT 'weekly', id, 0, 0 FROM mesocycles LIMIT 1",
    );
    await db.customStatement(
      'INSERT INTO set_entries (id, session_id, exercise_id, set_index, reps, weight, done) '
      "SELECT 'weekly-set', (SELECT id FROM session_logs WHERE week_idx = 0 LIMIT 1), id, 9, 8, 60, 1 FROM exercises LIMIT 1",
    );
    final meso = (await db.select(db.mesocycles).get()).first;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(db),
          apiProvider.overrideWithValue(
            ApiClient(
              Uri.parse('http://localhost'),
              client: MockClient((_) => answer.future),
            ),
          ),
        ],
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: AiAlerts(
            child: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          WeeklyReviewScreen(meso: meso, initialWeek: 0),
                    ),
                  ),
                  child: const Text('Open review'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open review'));
    await settle(tester);
    await tester.tap(find.text(ask));
    await settle(tester);
    expect(find.text('Getting interpretation…'), findsOneWidget);
  }

  void reply() =>
      answer.complete(http.Response('{"interpretation":"Steady week."}', 200));

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  }

  testWidgets('shows the answer in place while the week is open', (
    tester,
  ) async {
    await open(tester);
    reply();
    await settle(tester);
    expect(find.text('Steady week.'), findsOneWidget);
    expect(find.text('Week 1 interpretation ready'), findsNothing);
    await close(tester);
  });

  testWidgets('announces an answer after leaving and reopens its week', (
    tester,
  ) async {
    await open(tester);
    await tester.pageBack();
    await settle(tester);
    reply();
    await settle(tester);
    expect(find.text('Week 1 interpretation ready'), findsOneWidget);
    await tester.tap(find.text('Review'));
    await settle(tester);
    expect(find.text('Steady week.'), findsOneWidget);
    await close(tester);
  });

  testWidgets('another week can be chosen while waiting', (tester) async {
    await open(tester);
    await tester.tap(find.text('2').first);
    await settle(tester);
    expect(find.text('Getting interpretation…'), findsNothing);
    reply();
    await settle(tester);
    expect(find.text('Steady week.'), findsNothing);
    expect(find.text('Week 1 interpretation ready'), findsOneWidget);
    await close(tester);
  });
}
