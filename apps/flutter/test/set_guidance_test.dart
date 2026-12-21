import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/services/set_guidance.dart';

import 'workout_interactions_test.dart' show field, showSet;

void main() {
  final now = DateTime.utc(2026, 3, 18);

  SetEntry previous({int? reps = 10, int? rir = 3, DateTime? loggedAt}) =>
      SetEntry(
        id: 'previous',
        sessionId: 'last',
        exerciseId: 'dips',
        setIndex: 0,
        weight: 32,
        reps: reps,
        rir: rir,
        loggedAt: loggedAt,
        done: true,
      );

  String? explain(SetEntry? entry, {bool deload = false}) => setGuidance(
    previous: entry,
    targetReps: 11,
    targetRir: 2,
    deload: deload,
    now: now,
  );

  test('missing or incomplete sets provide no evidence for guidance', () {
    expect(explain(null), isNull);
    expect(explain(previous(reps: null)), isNull);
    expect(explain(previous(rir: null)), isNull);
  });

  test('a training gap or an unknown date avoids progression advice', () {
    for (final date in [null, now.subtract(const Duration(days: 14))]) {
      expect(explain(previous(loggedAt: date)), contains('warm-up'));
    }
  });

  test('a matched target holds the load and a missed target eases it', () {
    expect(
      explain(previous(loggedAt: now, reps: 11, rir: 2)),
      contains('Keep the same load'),
    );
    expect(
      explain(previous(loggedAt: now, reps: 9, rir: 1)),
      contains('lighter load'),
    );
  });

  test('a scheduled deload overrides an available extra rep', () {
    final entry = previous(loggedAt: now);
    expect(explain(entry), contains('one more rep'));
    expect(explain(entry, deload: true), contains('deload week'));
    expect(explain(entry, deload: true), isNot(contains('one more rep')));
  });

  test('the profile preference survives a new provider container', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    Future<bool> enabled() async {
      final container = ProviderContainer(
        overrides: [dbProvider.overrideWithValue(db)],
      );
      try {
        final subscription = container.listen(
          targetGuidanceProvider.future,
          (_, _) {},
        );
        return await subscription.read();
      } finally {
        container.dispose();
      }
    }

    expect(await enabled(), isTrue);
    await db.setSetting(targetGuidanceKey, 'off');
    expect(await enabled(), isFalse);
    await db.setSetting(targetGuidanceKey, 'on');
    expect(await enabled(), isTrue);
  });

  testWidgets('opening and dismissing guidance preserves the draft and plan', (
    tester,
  ) async {
    await showSet(
      tester,
      targetReps: 11,
      previous: previous(loggedAt: DateTime.now()),
    );
    final disclosure = find.text('Why this target?');
    final evidence = find.textContaining('10 reps at 3 RIR');
    expect(evidence, findsNothing);
    await tester.enterText(field('Reps'), '9');
    await tester.tap(disclosure);
    await tester.pumpAndSettle();
    expect(evidence, findsOneWidget);
    expect(find.textContaining('one more rep'), findsOneWidget);
    await tester.tap(disclosure);
    await tester.pumpAndSettle();
    expect(evidence, findsNothing);
    expect(tester.widget<TextField>(field('Reps')).controller!.text, '9');
    expect(find.text('32 kg × 11 · 2 RIR'), findsOneWidget);
  });
}
