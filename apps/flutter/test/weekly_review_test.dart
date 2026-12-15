import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/services/weekly_review.dart';
import 'package:strength_guru/theme/groups.dart';
import 'package:strength_guru_core/sync/protocol.dart';

const current = WeekTarget(
  mesocycleId: 'meso',
  weekIdx: 2,
  slotId: 'slot',
  reps: [8, 8],
  rir: [2, 2],
);
const next = WeekTarget(
  mesocycleId: 'meso',
  weekIdx: 3,
  slotId: 'slot',
  reps: [9, 9],
  rir: [2, 2],
);

List<ReviewSet> exposure(int week, int reps, int? rir) => [
  for (final i in [0, 1])
    (week: week, weight: 100.0, reps: reps, rir: rir, index: i),
];

ReviewRecommendation? score(
  List<ReviewSet> sets, {
  Set<int> deloads = const {},
  WeekTarget? nextTarget = next,
}) => reviewExercise(
  slotId: 'slot',
  name: 'Bench press',
  group: MuscleGroup.chest,
  week: 2,
  sets: sets,
  deloads: deloads,
  current: current,
  next: nextTarget,
);

void main() {
  test('fatigue combines declining performance with hard missed targets', () {
    final sets = [...exposure(1, 8, 2), ...exposure(2, 6, 1)];
    expect(score(sets)?.signal, ReviewSignal.fatigue);
    expect(score(sets)?.rir, [3, 3]);
    expect(score([...exposure(1, 8, 2), ...exposure(2, 6, null)]), isNull);
  });

  test('plateau needs three consecutive comparable training weeks', () {
    final sets = [
      ...exposure(0, 8, 2),
      ...exposure(1, 8, 2),
      ...exposure(2, 8, 2),
    ];
    expect(score(sets)?.signal, ReviewSignal.plateau);
    expect(score(sets)?.reps, [8, 8]);
    expect(score(sets, deloads: {1}), isNull);
    expect(score(sets, deloads: {3})?.target, isNull);
  });

  test('surplus RIR at target reps progresses the following week', () {
    expect(score(exposure(2, 8, 3))?.signal, ReviewSignal.progression);
    expect(score(exposure(2, 8, 3))?.reps, [10, 10]);
    expect(score(exposure(2, 8, 2)), isNull);
  });

  test('only recommendations with paired set targets can be edited', () {
    final sets = exposure(2, 8, 3);
    expect(score(sets)?.canEdit, isTrue);
    expect(score(sets, nextTarget: null)?.canEdit, isFalse);

    final legacy = score(sets, nextTarget: next.copyWith(rir: [2]));
    expect(legacy?.target, isNotNull);
    expect(legacy?.reps, [10, 10]);
    expect(legacy?.rir, [2]);
    expect(legacy?.canEdit, isFalse);
  });

  test(
    'accept applies next-week targets and persists a decision atomically',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db
          .into(db.mesocycles)
          .insert(
            MesocyclesCompanion.insert(
              id: 'meso',
              name: 'Training',
              startDate: DateTime(2025, 1, 1),
            ),
          );
      await db
          .into(db.exercises)
          .insert(
            ExercisesCompanion.insert(
              id: 'exercise',
              name: 'Bench press',
              group: 'chest',
            ),
          );
      await db
          .into(db.exerciseSlots)
          .insert(
            ExerciseSlotsCompanion.insert(
              id: 'slot',
              mesocycleId: 'meso',
              exerciseId: 'exercise',
            ),
          );
      await db
          .into(db.dayOverrides)
          .insert(
            DayOverridesCompanion.insert(
              mesocycleId: 'meso',
              weekIdx: 3,
              dayIdx: 0,
              exerciseIdsCsv: 'slot',
            ),
          );
      await db.upsertWeekTarget(
        mesoId: 'meso',
        weekIdx: 3,
        slotId: 'slot',
        reps: next.reps,
        rir: next.rir,
      );
      await db
          .into(db.dayOverrides)
          .insert(
            DayOverridesCompanion.insert(
              mesocycleId: 'meso',
              weekIdx: -1,
              dayIdx: 0,
              exerciseIdsCsv: 'slot',
            ),
          );
      await db.customStatement(
        "INSERT INTO session_logs (id, mesocycle_id, week_idx, day_idx) VALUES ('session', 'meso', 2, 0)",
      );
      await db.customStatement(
        'INSERT INTO set_entries (id, session_id, exercise_id, set_index, reps, done) '
        "VALUES ('set', 'session', 'exercise', 0, 8, 1), ('draft', 'session', 'exercise', 1, 8, 0)",
      );
      final meso = await db.select(db.mesocycles).getSingle();
      final summary = await loadWeeklyReview(db, meso, 2);
      expect(summary.sets, 1);
      expect(summary.plannedSets, 3);
      expect(summary.sessions, 1);
      expect(summary.byGroup, {MuscleGroup.chest: (planned: 3, completed: 1)});
      final payload = <String, dynamic>{
        'mesoId': 'meso',
        'weekIdx': 2,
        'slotId': 'slot',
        'decision': 'Accepted',
        'expectedReps': '9,9',
        'expectedRir': '2,2',
        'reps': [8, 8],
        'rir': [2, 2],
      };
      await expectLater(
        executeCommand(db, 'saveWeeklyReview', {
          ...payload,
          'expectedReps': '10,10',
        }),
        throwsA(isA<ProtocolException>()),
      );
      final key = reviewFeedbackKey('meso', 2, 'slot');
      expect(await db.getSetting(key), isNull);
      expect((await db.getWeekTarget('meso', 3, 'slot'))?.reps, [9, 9]);
      await executeCommand(db, 'saveWeeklyReview', payload);
      await executeCommand(db, 'saveWeeklyReview', payload);
      expect(await db.getSetting(key), 'Accepted');
      expect((await db.getWeekTarget('meso', 3, 'slot'))?.reps, [8, 8]);
    },
  );
}
