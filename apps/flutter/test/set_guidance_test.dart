import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/services/guidance_dismissal.dart';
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

  SetEntry logged(
    String session, {
    double? weight = 100,
    int? reps = 8,
    int? rir = 2,
    int setIndex = 0,
    int daysAgo = 1,
  }) => SetEntry(
    id: '$session-$setIndex',
    sessionId: session,
    exerciseId: 'dips',
    setIndex: setIndex,
    weight: weight,
    reps: reps,
    rir: rir,
    loggedAt: now.subtract(Duration(days: daysAgo)),
    done: true,
  );

  LoggedSet regular(SetEntry entry) => (entry: entry, deload: false);
  LoggedSet easy(SetEntry entry) => (entry: entry, deload: true);

  String? advise(List<LoggedSet> history, {bool deload = false}) {
    final evidence = SetEvidence.from(history, setIndex: 0);
    return setGuidance(
      previous: evidence.basis,
      targetReps: 8,
      targetRir: 2,
      deload: deload,
      now: now,
      lastTrained: evidence.latest?.loggedAt,
      afterDeload: evidence.afterDeload,
      plateau: evidence.plateau,
    );
  }

  group('plateau', () {
    final flat = [
      regular(logged('c', weight: 101)),
      regular(logged('b')),
      regular(logged('a')),
    ];

    test('three regular sessions within 2% are explained', () {
      expect(SetEvidence.from(flat, setIndex: 0).plateau, isTrue);
      expect(advise(flat), contains('within 2%'));
    });

    test('fewer than three sessions claim nothing', () {
      for (final count in [0, 1, 2]) {
        final history = flat.sublist(0, count);
        expect(SetEvidence.from(history, setIndex: 0).plateau, isFalse);
        expect(advise(history) ?? '', isNot(contains('within 2%')));
      }
      expect(advise([]), isNull);
    });

    test('several sets from one session count once', () {
      final history = [
        for (var index = 0; index < 3; index++)
          regular(logged('a', setIndex: index)),
      ];
      expect(SetEvidence.from(history, setIndex: 0).plateau, isFalse);
    });

    test('progress beyond 2% is not a plateau', () {
      final history = [regular(logged('c', weight: 103)), ...flat.skip(1)];
      expect(SetEvidence.from(history, setIndex: 0).plateau, isFalse);
    });

    test('deload sessions neither count nor break the run', () {
      final history = [easy(logged('d', weight: 60)), ...flat];
      expect(SetEvidence.from(history, setIndex: 0).plateau, isTrue);
      expect(
        SetEvidence.from([
          easy(logged('d')),
          ...flat.skip(1),
        ], setIndex: 0).plateau,
        isFalse,
      );
    });

    test('a session without comparable sets claims nothing', () {
      for (final entry in [
        logged('c', reps: null),
        logged('c', reps: 20),
        logged('c', weight: null),
      ]) {
        final history = [regular(entry), ...flat.skip(1)];
        expect(SetEvidence.from(history, setIndex: 0).plateau, isFalse);
      }
    });

    test('bodyweight sessions compare reps', () {
      final history = [
        for (final session in ['c', 'b', 'a'])
          regular(logged(session, weight: null)),
      ];
      expect(SetEvidence.from(history, setIndex: 0).plateau, isTrue);
    });

    test('falling RIR at the same load is not a plateau', () {
      final history = [
        for (final (rir, session) in ['c', 'b', 'a'].indexed)
          regular(logged(session, rir: rir)),
      ];
      expect(SetEvidence.from(history, setIndex: 0).plateau, isFalse);
    });

    test('one session without RIR compares reps alone', () {
      final history = [
        regular(logged('c', rir: null)),
        regular(logged('b', rir: 3)),
        regular(logged('a', rir: 3)),
      ];
      expect(SetEvidence.from(history, setIndex: 0).plateau, isTrue);
    });

    test('missing RIR still allows the estimate', () {
      final history = [
        for (final session in ['c', 'b', 'a'])
          regular(logged(session, rir: null)),
      ];
      expect(advise(history), contains('within 2%'));
    });
  });

  group('after a deload', () {
    final history = [
      easy(logged('deload', weight: 60)),
      regular(logged('regular', daysAgo: 8)),
    ];

    test('the latest regular set is the basis and is named', () {
      final evidence = SetEvidence.from(history, setIndex: 0);
      expect(evidence.basis!.weight, 100);
      expect(evidence.afterDeload, isTrue);
      expect(advise(history), contains('before the deload'));
      expect(advise(history), contains('8 reps at 2 RIR'));
    });

    test('the deload session keeps a recent basis from counting as a gap', () {
      final older = [
        history.first,
        regular(logged('regular', daysAgo: 15, reps: 10, rir: 3)),
      ];
      expect(advise(older), isNot(contains('warm-up before')));
      expect(
        suggestedSetLoad(
          previous: older.last.entry,
          targetReps: 8,
          targetRir: 2,
          deload: false,
          now: now,
          lastTrained: older.first.entry.loggedAt,
        ),
        greaterThan(100),
      );
    });

    test('only deload history suggests no change', () {
      expect(advise([history.first]), contains('no load change'));
    });

    test('a basis without RIR is still explained', () {
      final sparse = [history.first, regular(logged('regular', rir: null))];
      expect(advise(sparse), contains('before the deload'));
    });

    test('a current deload week is not compared with a regular week', () {
      expect(advise(history, deload: true), isNot(contains('before the')));
    });
  });

  test('history marks sets from the deload weeks of their own plan', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db
        .into(db.mesocycles)
        .insert(
          MesocyclesCompanion.insert(
            id: 'plan',
            name: 'Plan',
            startDate: DateTime.utc(2026),
            deloadWeeks: const Value('1'),
          ),
        );
    await db
        .into(db.exercises)
        .insert(
          ExercisesCompanion.insert(id: 'dips', name: 'Dips', group: 'chest'),
        );
    await db
        .into(db.exerciseSlots)
        .insert(
          ExerciseSlotsCompanion.insert(
            id: 'slot',
            exerciseId: 'dips',
            mesocycleId: 'plan',
          ),
        );
    Future<String> record(int week) async {
      final session = await db.getOrCreateSessionLog('plan', week, 0);
      await db.upsertSetEntry(
        sessionId: session.id,
        exerciseId: 'dips',
        slotId: 'slot',
        setIndex: 0,
        weight: 100,
        reps: 8,
        rir: 2,
        done: true,
        loggedAt: DateTime.utc(2026, 1, 1 + week),
      );
      return session.id;
    }

    await record(0);
    await record(1);
    final current = await record(2);
    final history = await db
        .watchExerciseHistory('dips', excludingSessionId: current)
        .first;
    expect(history.map((set) => set.deload), [true, false]);
  });

  testWidgets('dismissal restores the previous load, keeps the draft and '
      'survives reopening', (tester) async {
    final values = <String>{};
    final store = GuidanceDismissalStore(
      readValue: () async => values.toList(),
      writeValue: (value) async => values
        ..clear()
        ..addAll(value),
    );
    final last = previous(loggedAt: DateTime.now());
    Future<void> open(String key) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await showSet(
        tester,
        targetReps: 8,
        targetRir: 1,
        previous: last,
        guidanceKey: key,
        store: store,
      );
    }

    String value(String label) =>
        tester.widget<TextField>(field(label)).controller!.text;

    await open('monday:dips');
    expect(value('Weight (kg)'), '35');
    await tester.tap(find.text('Dismiss'));
    await tester.pumpAndSettle();
    expect(find.text('Why this target?'), findsNothing);
    expect(value('Weight (kg)'), '32');
    expect(find.text('32 kg × 8 · 1 RIR'), findsOneWidget);
    await open('monday:dips');
    expect(find.text('Why this target?'), findsNothing);
    await tester.enterText(field('Reps'), '6');
    await tester.tap(find.text('Show suggestion'));
    await tester.pumpAndSettle();
    expect(value('Reps'), '6');
    expect(find.text('35 kg × 8 · 1 RIR'), findsOneWidget);
    await tester.tap(find.text('Dismiss'));
    await tester.pumpAndSettle();
    expect(value('Reps'), '6');
    await open('thursday:dips');
    expect(find.text('Why this target?'), findsOneWidget);
    expect(value('Weight (kg)'), '35');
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
