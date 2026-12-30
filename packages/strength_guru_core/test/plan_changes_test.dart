import 'package:drift/native.dart';
import 'package:strength_guru_core/db/database.dart';
import 'package:strength_guru_core/db/queries.dart';
import 'package:strength_guru_core/models/meso_import_data.dart';
import 'package:strength_guru_core/sync/deload.dart';
import 'package:test/test.dart';

ImportExercise _exercise(String name) => ImportExercise(
  name: name,
  muscleGroup: 'chest',
  weekTargets: [
    const ImportWeekTarget(weekIdx: 0, reps: [8, 8], rir: [2, 2]),
  ],
);

MesoImportData _plan() => MesoImportData(
  name: 'Block',
  numWeeks: 3,
  days: [
    ImportDay(
      dayIdx: 0,
      label: 'Push',
      exercises: [_exercise('Dips'), _exercise('Rows')],
    ),
  ],
);

void main() {
  late AppDatabase db;
  late Mesocycle meso;
  late ExerciseSlot slot;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.customStatement('PRAGMA foreign_keys = ON');
    addTearDown(db.close);
    meso = await db.importMesoFromPlan(_plan());
    final slotId = (await db.getDayOverride(
      meso.id,
      0,
      0,
    ))!.exerciseIdsCsv.split(',').first;
    slot = (await db.getSlotsByIds([slotId])).single;
  });

  Future<SessionLog> logSet(int week, int day, double weight) async {
    final session = await db.getOrCreateSessionLog(meso.id, week, day);
    await db.upsertSetEntry(
      sessionId: session.id,
      exerciseId: slot.exerciseId,
      slotId: slot.id,
      setIndex: 0,
      weight: weight,
      reps: 8,
      rir: 2,
      done: true,
    );
    return session;
  }

  test(
    'logging a vacated position creates a separate session after swap and week deletion',
    () async {
      final swappedFirst = await logSet(0, 0, 50);
      await db.swapDays(meso.id, 0, 2);
      final swappedSecond = await logSet(0, 0, 60);

      expect(swappedSecond.id, isNot(swappedFirst.id));
      expect((await db.getSetsForSession(swappedFirst.id)).single.weight, 50);
      expect((await db.getSetsForSession(swappedSecond.id)).single.weight, 60);

      final deletedFirst = await logSet(1, 0, 70);
      await db.deleteWeek(meso.id, 0);
      final deletedSecond = await logSet(1, 0, 80);

      expect(deletedSecond.id, isNot(deletedFirst.id));
      expect((await db.getSetsForSession(deletedFirst.id)).single.weight, 70);
      expect((await db.getSetsForSession(deletedSecond.id)).single.weight, 80);
    },
  );

  test('clearDay and duplicateDay keep logged sessions and sets', () async {
    final monday = await logSet(0, 0, 50);
    await db.clearDay(meso.id, 0);

    expect(await db.getSessionLog(meso.id, 0, 0), isNotNull);
    expect((await db.getSetsForSession(monday.id)).single.weight, 50);
    expect(await db.getOverridesForDay(meso.id, 0), isEmpty);
    expect((await db.watchProgramDay(meso.id, 0).first)?.label, isNull);

    await db.setDayOverride(meso.id, 0, 1, [slot.id]);
    final wednesday = await logSet(0, 2, 65);
    await db.duplicateDay(meso.id, 1, 2);

    expect((await db.getSetsForSession(wednesday.id)).single.weight, 65);
    expect((await db.getDayOverride(meso.id, 0, 2))?.exerciseIdsCsv, slot.id);
  });

  test(
    'deleteWeek shifts targets and overrides inserted in descending week order',
    () async {
      final block = await db.createMeso('Descending');
      await db.setMesoNumWeeks(block.id, 3);
      final exercise = await db.findOrCreateExerciseByName('Squat', 'legs');
      final blockSlot = await db.createExerciseSlot(block.id, exercise.id);

      await db.upsertWeekTarget(
        mesoId: block.id,
        weekIdx: 2,
        slotId: blockSlot.id,
        reps: [12],
        rir: [1],
      );
      await db.upsertWeekTarget(
        mesoId: block.id,
        weekIdx: 1,
        slotId: blockSlot.id,
        reps: [10],
        rir: [2],
      );
      await db.setDayOverride(block.id, 2, 0, [blockSlot.id, blockSlot.id]);
      await db.setDayOverride(block.id, 1, 0, [blockSlot.id]);

      await db.deleteWeek(block.id, 0);

      expect((await db.getWeekTarget(block.id, 0, blockSlot.id))?.reps, [10]);
      expect((await db.getWeekTarget(block.id, 1, blockSlot.id))?.reps, [12]);
      expect(await db.getWeekTarget(block.id, 2, blockSlot.id), isNull);
      expect(
        (await db.getDayOverride(block.id, 0, 0))?.exerciseIdsCsv,
        blockSlot.id,
      );
      expect(
        (await db.getDayOverride(block.id, 1, 0))?.exerciseIdsCsv,
        '${blockSlot.id},${blockSlot.id}',
      );
      expect(await db.getDayOverride(block.id, 2, 0), isNull);
    },
  );

  test(
    'swapDays moves a label when the other weekday has no program day row',
    () async {
      expect((await db.watchProgramDay(meso.id, 0).first)?.label, 'Push');
      expect(await db.watchProgramDay(meso.id, 2).first, isNull);

      await db.swapDays(meso.id, 0, 2);
      expect((await db.watchProgramDay(meso.id, 0).first)?.label, isNull);
      expect((await db.watchProgramDay(meso.id, 2).first)?.label, 'Push');

      await db.swapDays(meso.id, 0, 2);
      expect((await db.watchProgramDay(meso.id, 0).first)?.label, 'Push');
      expect((await db.watchProgramDay(meso.id, 2).first)?.label, isNull);
    },
  );

  test(
    'deleteWeek shifts weekly-effort and weekly-review settings down',
    () async {
      for (var week = 0; week < 3; week++) {
        await db.setSetting(weekEffortKey(meso.id, week), 'effort-$week');
        await db.setSetting(
          'weekly-review:${meso.id}:$week:${slot.id}',
          'review-$week',
        );
      }

      await db.deleteWeek(meso.id, 0);

      expect(await db.getSetting(weekEffortKey(meso.id, 0)), 'effort-1');
      expect(await db.getSetting(weekEffortKey(meso.id, 1)), 'effort-2');
      expect(await db.getSetting(weekEffortKey(meso.id, 2)), isNull);
      expect(
        await db.getSetting('weekly-review:${meso.id}:0:${slot.id}'),
        'review-1',
      );
      expect(
        await db.getSetting('weekly-review:${meso.id}:1:${slot.id}'),
        'review-2',
      );
      expect(
        await db.getSetting('weekly-review:${meso.id}:2:${slot.id}'),
        isNull,
      );
    },
  );

  test(
    'wipeAllData removes import, review, effort and deload-guidance settings',
    () async {
      await db.setSetting('history-import:${meso.id}:w1', '{}');
      await db.setSetting('weekly-review:${meso.id}:0:${slot.id}', 'Accepted');
      await db.setSetting(weekEffortKey(meso.id, 0), 'hard');
      await db.setSetting(deloadRecordKey(meso.id, 0), '{}');

      await db.wipeAllData();

      expect(await db.select(db.settings).get(), isEmpty);
    },
  );

  test(
    'separateRepeatedExercises keeps distinct targets on different days',
    () async {
      final plan = MesoImportData(
        name: 'Upper Lower',
        numWeeks: 1,
        days: [
          ImportDay(
            dayIdx: 0,
            label: 'Day 1',
            exercises: [
              ImportExercise(
                name: 'Squat',
                muscleGroup: 'quads',
                weekTargets: [
                  const ImportWeekTarget(
                    weekIdx: 0,
                    reps: [5, 5, 5, 5, 5],
                    rir: [2, 2, 2, 2, 2],
                  ),
                ],
              ),
            ],
          ),
          ImportDay(
            dayIdx: 3,
            label: 'Day 4',
            exercises: [
              ImportExercise(
                name: 'Squat',
                muscleGroup: 'quads',
                weekTargets: [
                  const ImportWeekTarget(
                    weekIdx: 0,
                    reps: [10, 10, 10],
                    rir: [2, 2, 2],
                  ),
                ],
              ),
            ],
          ),
        ],
      );

      plan.separateRepeatedExercises();
      final imported = await db.importMesoFromPlan(plan);
      final day0SlotId = (await db.getDayOverride(
        imported.id,
        0,
        0,
      ))!.exerciseIdsCsv;
      final day3SlotId = (await db.getDayOverride(
        imported.id,
        0,
        3,
      ))!.exerciseIdsCsv;

      expect(day3SlotId, isNot(day0SlotId));
      expect((await db.getWeekTarget(imported.id, 0, day0SlotId))?.reps, [
        5,
        5,
        5,
        5,
        5,
      ]);
      expect((await db.getWeekTarget(imported.id, 0, day3SlotId))?.reps, [
        10,
        10,
        10,
      ]);
    },
  );

  test(
    'separateRepeatedExercises keeps one shared slot for identical targets',
    () async {
      final plan = MesoImportData(
        name: 'Shared',
        numWeeks: 1,
        days: [
          ImportDay(dayIdx: 0, label: 'Day 1', exercises: [_exercise('Squat')]),
          ImportDay(dayIdx: 3, label: 'Day 4', exercises: [_exercise('Squat')]),
        ],
      );

      plan.separateRepeatedExercises();
      final imported = await db.importMesoFromPlan(plan);
      final day0SlotId = (await db.getDayOverride(
        imported.id,
        0,
        0,
      ))!.exerciseIdsCsv;
      final day3SlotId = (await db.getDayOverride(
        imported.id,
        0,
        3,
      ))!.exerciseIdsCsv;

      expect(day3SlotId, day0SlotId);
      expect(plan.days[0].exercises.single.slot, 0);
      expect(plan.days[1].exercises.single.slot, 0);
    },
  );

  test(
    'separateRepeatedExercises keeps both when repeated in the same day',
    () async {
      final plan = MesoImportData(
        name: 'Same Day',
        numWeeks: 1,
        days: [
          ImportDay(
            dayIdx: 0,
            label: 'Day 1',
            exercises: [
              ImportExercise(
                name: 'Squat',
                muscleGroup: 'quads',
                weekTargets: [
                  const ImportWeekTarget(
                    weekIdx: 0,
                    reps: [5, 5, 5],
                    rir: [2, 2, 2],
                  ),
                ],
              ),
              ImportExercise(
                name: 'Squat',
                muscleGroup: 'quads',
                weekTargets: [
                  const ImportWeekTarget(
                    weekIdx: 0,
                    reps: [10, 10],
                    rir: [1, 1],
                  ),
                ],
              ),
            ],
          ),
        ],
      );

      plan.separateRepeatedExercises();
      final imported = await db.importMesoFromPlan(plan);
      final slotIds = (await db.getDayOverride(
        imported.id,
        0,
        0,
      ))!.exerciseIdsCsv.split(',');

      expect(slotIds, hasLength(2));
      expect(slotIds[1], isNot(slotIds[0]));
      expect((await db.getWeekTarget(imported.id, 0, slotIds[0]))?.reps, [
        5,
        5,
        5,
      ]);
      expect((await db.getWeekTarget(imported.id, 0, slotIds[1]))?.reps, [
        10,
        10,
      ]);
    },
  );

  test(
    'deleteWeek shifts targets and overrides stored beyond numWeeks',
    () async {
      final block = await db.createMeso('Shortened');
      await db.setMesoNumWeeks(block.id, 3);
      final exercise = await db.findOrCreateExerciseByName('Bench', 'chest');
      final blockSlot = await db.createExerciseSlot(block.id, exercise.id);

      await db.upsertWeekTarget(
        mesoId: block.id,
        weekIdx: 2,
        slotId: blockSlot.id,
        reps: [8],
        rir: [2],
      );
      await db.setDayOverride(block.id, 2, 0, [blockSlot.id]);
      await db.setMesoNumWeeks(block.id, 2);

      await db.deleteWeek(block.id, 0);

      expect((await db.getWeekTarget(block.id, 1, blockSlot.id))?.reps, [8]);
      expect(await db.getWeekTarget(block.id, 2, blockSlot.id), isNull);
      expect(
        (await db.getDayOverride(block.id, 1, 0))?.exerciseIdsCsv,
        blockSlot.id,
      );
      expect(await db.getDayOverride(block.id, 2, 0), isNull);
    },
  );

  test(
    'separateRepeatedExercises reuses the same new slot for matching targets',
    () {
      ImportExercise squat(List<int> reps) => ImportExercise(
        name: 'Squat',
        muscleGroup: 'quads',
        weekTargets: [
          ImportWeekTarget(
            weekIdx: 0,
            reps: reps,
            rir: List.filled(reps.length, 2),
          ),
        ],
      );

      final plan = MesoImportData(
        name: 'Three Days',
        numWeeks: 1,
        days: [
          ImportDay(
            dayIdx: 0,
            label: 'Day 1',
            exercises: [
              squat([5, 5, 5]),
            ],
          ),
          ImportDay(
            dayIdx: 2,
            label: 'Day 3',
            exercises: [
              squat([10, 10]),
            ],
          ),
          ImportDay(
            dayIdx: 4,
            label: 'Day 5',
            exercises: [
              squat([10, 10]),
            ],
          ),
        ],
      );

      plan.separateRepeatedExercises();

      expect(plan.days.map((d) => d.exercises.single.slot).toList(), [0, 1, 1]);
    },
  );

  test(
    'separateRepeatedExercises shares a slot when single and explicit targets match',
    () {
      final plan = MesoImportData(
        name: 'Two Weeks',
        numWeeks: 2,
        days: [
          ImportDay(
            dayIdx: 0,
            label: 'Day 1',
            exercises: [
              ImportExercise(
                name: 'Squat',
                muscleGroup: 'quads',
                weekTargets: [
                  const ImportWeekTarget(weekIdx: 0, reps: [8, 8], rir: [2, 2]),
                ],
              ),
            ],
          ),
          ImportDay(
            dayIdx: 3,
            label: 'Day 4',
            exercises: [
              ImportExercise(
                name: 'Squat',
                muscleGroup: 'quads',
                weekTargets: [
                  const ImportWeekTarget(weekIdx: 0, reps: [8, 8], rir: [2, 2]),
                  const ImportWeekTarget(weekIdx: 1, reps: [8, 8], rir: [2, 2]),
                ],
              ),
            ],
          ),
        ],
      );

      plan.separateRepeatedExercises();

      expect(plan.days.map((d) => d.exercises.single.slot).toList(), [0, 0]);
    },
  );
}
