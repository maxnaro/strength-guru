import 'dart:convert';

import 'package:drift/native.dart';
import 'package:strength_guru_core/db/database.dart';
import 'package:strength_guru_core/db/queries.dart';
import 'package:strength_guru_core/models/meso_import_data.dart';
import 'package:strength_guru_core/services/supersets.dart';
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

  test(
    'replaceSlotForward preserves per-week schedules, copies per-week and deload targets, and creates no -1 row',
    () async {
      final curls = await db.findOrCreateExerciseByName('Curls', 'biceps');
      final press = await db.findOrCreateExerciseByName('Press', 'chest');
      final curlsSlot = await db.createExerciseSlot(meso.id, curls.id);
      final pressSlot = await db.createExerciseSlot(meso.id, press.id);

      final week0Slots = (await db.getDayOverride(
        meso.id,
        0,
        0,
      ))!.exerciseIdsCsv.split(',');
      final oldSlotId = week0Slots[0];
      final otherSlotId = week0Slots[1];

      await db.setDayOverride(meso.id, 1, 0, [oldSlotId, curlsSlot.id]);
      await db.setDayOverride(meso.id, 2, 0, [otherSlotId]);

      await db.toggleDeloadWeek(meso.id, 1);
      await db.upsertWeekTarget(
        mesoId: meso.id,
        weekIdx: 0,
        slotId: oldSlotId,
        reps: [8, 8],
        rir: [2, 2],
      );
      await db.upsertWeekTarget(
        mesoId: meso.id,
        weekIdx: 1,
        slotId: oldSlotId,
        reps: [6, 6],
        rir: [4, 4],
      );
      await db.upsertWeekTarget(
        mesoId: meso.id,
        weekIdx: 2,
        slotId: oldSlotId,
        reps: [10, 10],
        rir: [1, 1],
      );

      expect(await db.getDayOverride(meso.id, -1, 0), isNull);

      await db.replaceSlotForward(
        mesoId: meso.id,
        fromWeekIdx: 0,
        numWeeks: 3,
        dayIdx: 0,
        oldSlotId: oldSlotId,
        newSlotId: pressSlot.id,
      );

      expect(
        (await db.getDayOverride(meso.id, 0, 0))!.exerciseIdsCsv.split(','),
        [pressSlot.id, otherSlotId],
      );
      expect(
        (await db.getDayOverride(meso.id, 1, 0))!.exerciseIdsCsv.split(','),
        [pressSlot.id, curlsSlot.id],
      );
      expect(
        (await db.getDayOverride(meso.id, 2, 0))!.exerciseIdsCsv.split(','),
        [otherSlotId],
      );
      expect(await db.getDayOverride(meso.id, -1, 0), isNull);

      final w0Target = await db.getWeekTarget(meso.id, 0, pressSlot.id);
      expect(w0Target?.reps, [8, 8]);
      expect(w0Target?.rir, [2, 2]);
      final w1Target = await db.getWeekTarget(meso.id, 1, pressSlot.id);
      expect(w1Target?.reps, [6, 6]);
      expect(w1Target?.rir, [4, 4]);
      expect(await db.getWeekTarget(meso.id, 2, pressSlot.id), isNull);
    },
  );

  test(
    'replaceSlotForward from a later week changes added weeks, not earlier ones',
    () async {
      final press = await db.findOrCreateExerciseByName('Press', 'chest');
      final pressSlot = await db.createExerciseSlot(meso.id, press.id);
      final week0Slots = (await db.getDayOverride(
        meso.id,
        0,
        0,
      ))!.exerciseIdsCsv.split(',');
      final oldSlotId = week0Slots[0];
      final otherSlotId = week0Slots[1];
      await db.setDayOverride(meso.id, -1, 0, [oldSlotId, otherSlotId]);
      await (db.delete(
        db.dayOverrides,
      )..where((row) => row.weekIdx.equals(0))).go();

      await db.replaceSlotForward(
        mesoId: meso.id,
        fromWeekIdx: 1,
        numWeeks: 3,
        dayIdx: 0,
        oldSlotId: oldSlotId,
        newSlotId: pressSlot.id,
      );
      expect(
        (await db.getDayOverride(meso.id, -1, 0))!.exerciseIdsCsv.split(','),
        [pressSlot.id, otherSlotId],
      );
      expect(
        (await db.getDayOverride(meso.id, 0, 0))!.exerciseIdsCsv.split(','),
        [oldSlotId, otherSlotId],
      );
      await db.setMesoNumWeeks(meso.id, 4);
      expect(await db.getDayOverride(meso.id, 3, 0), isNull);

      await db.replaceSlotForward(
        mesoId: meso.id,
        fromWeekIdx: 0,
        numWeeks: 3,
        dayIdx: 0,
        oldSlotId: oldSlotId,
        newSlotId: pressSlot.id,
      );
      expect(
        (await db.getDayOverride(meso.id, -1, 0))!.exerciseIdsCsv.split(','),
        [pressSlot.id, otherSlotId],
      );
    },
  );

  test(
    'setMesoNumWeeks copies last non-deload week override and targets on imported plans',
    () async {
      final plan = MesoImportData(
        name: 'Deloaded',
        numWeeks: 3,
        deloadWeeks: {2},
        days: [
          ImportDay(
            dayIdx: 0,
            label: 'Push',
            exercises: [
              ImportExercise(
                name: 'Dips',
                muscleGroup: 'chest',
                weekTargets: [
                  const ImportWeekTarget(weekIdx: 0, reps: [8, 8], rir: [2, 2]),
                  const ImportWeekTarget(
                    weekIdx: 1,
                    reps: [10, 10],
                    rir: [1, 1],
                  ),
                  const ImportWeekTarget(weekIdx: 2, reps: [6, 6], rir: [4, 4]),
                ],
              ),
            ],
          ),
        ],
      );
      final imported = await db.importMesoFromPlan(plan);
      final slotId = (await db.getDayOverride(
        imported.id,
        1,
        0,
      ))!.exerciseIdsCsv;
      expect(await db.getDayOverride(imported.id, -1, 0), isNull);

      await db.setMesoNumWeeks(imported.id, 5);

      for (final week in [3, 4]) {
        expect(
          (await db.getDayOverride(imported.id, week, 0))?.exerciseIdsCsv,
          slotId,
        );
        final target = await db.getWeekTarget(imported.id, week, slotId);
        expect(target?.reps, [10, 10]);
        expect(target?.rir, [1, 1]);
      }
    },
  );

  test(
    'setMesoNumWeeks uses last week when all earlier weeks are deloads',
    () async {
      final plan = MesoImportData(
        name: 'All Deload',
        numWeeks: 2,
        deloadWeeks: {0, 1},
        days: [
          ImportDay(
            dayIdx: 0,
            label: 'Push',
            exercises: [
              ImportExercise(
                name: 'Dips',
                muscleGroup: 'chest',
                weekTargets: [
                  const ImportWeekTarget(weekIdx: 0, reps: [5, 5], rir: [4, 4]),
                  const ImportWeekTarget(weekIdx: 1, reps: [6, 6], rir: [4, 4]),
                ],
              ),
            ],
          ),
        ],
      );
      final imported = await db.importMesoFromPlan(plan);
      final slotId = (await db.getDayOverride(
        imported.id,
        1,
        0,
      ))!.exerciseIdsCsv;

      await db.setMesoNumWeeks(imported.id, 3);

      expect(
        (await db.getDayOverride(imported.id, 2, 0))?.exerciseIdsCsv,
        slotId,
      );
      final target = await db.getWeekTarget(imported.id, 2, slotId);
      expect(target?.reps, [6, 6]);
      expect(target?.rir, [4, 4]);
    },
  );

  test('a swap made for one week can be extended to the rest', () async {
    final [first, second] = (await db.getDayOverride(
      meso.id,
      0,
      0,
    ))!.exerciseIdsCsv.split(',');
    final once = (await db.createExerciseSlot(meso.id, slot.exerciseId)).id;
    final forward = (await db.createExerciseSlot(meso.id, slot.exerciseId)).id;
    await db.setDayOverride(
      meso.id,
      0,
      0,
      [once, second],
      swappedOut: first,
      swappedIn: once,
    );

    await db.replaceSlotForward(
      mesoId: meso.id,
      fromWeekIdx: 0,
      numWeeks: 3,
      dayIdx: 0,
      oldSlotId: once,
      newSlotId: forward,
    );

    for (var week = 0; week < 3; week++) {
      expect(
        (await db.getDayOverride(meso.id, week, 0))!.exerciseIdsCsv,
        '$forward,$second',
      );
    }
    expect((await db.getWeekTarget(meso.id, 1, forward))?.reps, [8, 8]);
    expect(first, isNot(forward));
  });

  test(
    'extending a one-week swap reaches weeks laid out differently',
    () async {
      final [first, second] = (await db.getDayOverride(
        meso.id,
        0,
        0,
      ))!.exerciseIdsCsv.split(',');
      Future<String> newSlot() async =>
          (await db.createExerciseSlot(meso.id, slot.exerciseId)).id;
      final once = await newSlot();
      final forward = await newSlot();
      final extra = await newSlot();
      await db.setDayOverride(
        meso.id,
        0,
        0,
        [once, second],
        swappedOut: first,
        swappedIn: once,
      );
      await db.setDayOverride(meso.id, 1, 0, [first, second, extra]);
      await db.setDayOverride(meso.id, 2, 0, [second, first]);

      await db.replaceSlotForward(
        mesoId: meso.id,
        fromWeekIdx: 0,
        numWeeks: 3,
        dayIdx: 0,
        oldSlotId: once,
        newSlotId: forward,
      );

      expect(
        [
          for (var week = 0; week < 3; week++)
            (await db.getDayOverride(meso.id, week, 0))!.exerciseIdsCsv,
        ],
        ['$forward,$second', '$forward,$second,$extra', '$second,$forward'],
      );
    },
  );

  test('swapping one of two rotating exercises leaves the other', () async {
    final [first, second] = (await db.getDayOverride(
      meso.id,
      0,
      0,
    ))!.exerciseIdsCsv.split(',');
    final rotating = (await db.createExerciseSlot(meso.id, slot.exerciseId)).id;
    final swapped = (await db.createExerciseSlot(meso.id, slot.exerciseId)).id;
    await db.setWeekForwardOverride(meso.id, 1, 3, 0, [rotating, second]);

    await db.replaceSlotForward(
      mesoId: meso.id,
      fromWeekIdx: 0,
      numWeeks: 3,
      dayIdx: 0,
      oldSlotId: first,
      newSlotId: swapped,
    );

    expect(
      (await db.getDayOverride(meso.id, 0, 0))!.exerciseIdsCsv,
      '$swapped,$second',
    );
    for (final week in [1, 2]) {
      expect(
        (await db.getDayOverride(meso.id, week, 0))!.exerciseIdsCsv,
        '$rotating,$second',
      );
    }
  });

  test('one of two one-week swaps can be extended on its own', () async {
    final [first, second] = (await db.getDayOverride(
      meso.id,
      0,
      0,
    ))!.exerciseIdsCsv.split(',');
    Future<String> newSlot() async =>
        (await db.createExerciseSlot(meso.id, slot.exerciseId)).id;
    final [firstOnce, secondOnce, firstAgain, forward] = [
      for (var i = 0; i < 4; i++) await newSlot(),
    ];
    for (final (schedule, out, into) in [
      ([firstOnce, second], first, firstOnce),
      ([firstOnce, secondOnce], second, secondOnce),
      ([firstAgain, secondOnce], firstOnce, firstAgain),
    ]) {
      await db.setDayOverride(
        meso.id,
        0,
        0,
        schedule,
        swappedOut: out,
        swappedIn: into,
      );
    }
    await db.setDayOverride(meso.id, 1, 0, [second, first]);

    await db.replaceSlotForward(
      mesoId: meso.id,
      fromWeekIdx: 0,
      numWeeks: 3,
      dayIdx: 0,
      oldSlotId: firstAgain,
      newSlotId: forward,
    );

    expect(
      [
        for (var week = 0; week < 3; week++)
          (await db.getDayOverride(meso.id, week, 0))!.exerciseIdsCsv,
      ],
      ['$forward,$secondOnce', '$second,$forward', '$forward,$second'],
    );
    await db.deleteMeso(meso.id);
    expect(
      (await db.select(db.settings).get()).where(
        (row) => row.key.startsWith('swapped_slot:'),
      ),
      isEmpty,
    );
  });

  test('added weeks leave out a swap made for one week', () async {
    final [first, second] = (await db.getDayOverride(
      meso.id,
      2,
      0,
    ))!.exerciseIdsCsv.split(',');
    final once = (await db.createExerciseSlot(meso.id, slot.exerciseId)).id;
    await db.setDayOverride(
      meso.id,
      2,
      0,
      [once, second],
      swappedOut: first,
      swappedIn: once,
    );

    await db.setMesoNumWeeks(meso.id, 5);

    for (final week in [3, 4]) {
      expect(
        (await db.getDayOverride(meso.id, week, 0))!.exerciseIdsCsv,
        '$first,$second',
      );
    }
  });

  test('added weeks use a lasting replacement under a one-week swap', () async {
    final [first, second] = (await db.getDayOverride(
      meso.id,
      2,
      0,
    ))!.exerciseIdsCsv.split(',');
    final once = (await db.createExerciseSlot(meso.id, slot.exerciseId)).id;
    final lasting = (await db.createExerciseSlot(meso.id, slot.exerciseId)).id;
    await db.upsertWeekTarget(
      mesoId: meso.id,
      weekIdx: 2,
      slotId: first,
      reps: [9],
      rir: [1],
    );
    await db.setDayOverride(
      meso.id,
      2,
      0,
      [once, second],
      swappedOut: first,
      swappedIn: once,
    );
    await db.replaceSlotForward(
      mesoId: meso.id,
      fromWeekIdx: 1,
      numWeeks: 3,
      dayIdx: 0,
      oldSlotId: first,
      newSlotId: lasting,
    );

    await db.setMesoNumWeeks(meso.id, 4);

    expect(
      [
        for (var week = 1; week < 4; week++)
          (await db.getDayOverride(meso.id, week, 0))!.exerciseIdsCsv,
      ],
      ['$lasting,$second', '$once,$second', '$lasting,$second'],
    );
    expect((await db.getWeekTarget(meso.id, 3, lasting))?.reps, [9]);
  });

  test('a duplicated day keeps its own one-week swaps', () async {
    final [first, second] = (await db.getDayOverride(
      meso.id,
      2,
      0,
    ))!.exerciseIdsCsv.split(',');
    final once = (await db.createExerciseSlot(meso.id, slot.exerciseId)).id;
    final lasting = (await db.createExerciseSlot(meso.id, slot.exerciseId)).id;
    await db.upsertWeekTarget(
      mesoId: meso.id,
      weekIdx: 2,
      slotId: once,
      reps: [7],
      rir: [1],
    );
    await db.setDayOverride(
      meso.id,
      2,
      0,
      [once, second],
      swappedOut: first,
      swappedIn: once,
    );
    await db.duplicateDay(meso.id, 0, 3);
    await db.replaceSlotForward(
      mesoId: meso.id,
      fromWeekIdx: 1,
      numWeeks: 3,
      dayIdx: 0,
      oldSlotId: first,
      newSlotId: lasting,
    );
    await db.setMesoNumWeeks(meso.id, 4);

    Future<List<String>> schedule(int week, int day) async =>
        (await db.getDayOverride(
          meso.id,
          week,
          day,
        ))!.exerciseIdsCsv.split(',');
    expect(await schedule(3, 0), [lasting, second]);
    expect(await schedule(3, 3), [first, second]);
    final copied = (await schedule(2, 3)).first;
    expect(
      (await db.getSlotsByIds([copied])).single.exerciseId,
      slot.exerciseId,
    );
    expect((await db.getWeekTarget(meso.id, 2, copied))?.reps, [7]);
  });

  test('a duplicated day keeps the superset of its one-week swap', () async {
    final [first, second] = (await db.getDayOverride(
      meso.id,
      2,
      0,
    ))!.exerciseIdsCsv.split(',');
    final once = (await db.createExerciseSlot(meso.id, slot.exerciseId)).id;
    await db.setDayOverride(
      meso.id,
      2,
      0,
      [once, second],
      swappedOut: first,
      swappedIn: once,
    );
    await db.setSetting(
      supersetsKey(meso.id, 0),
      jsonEncode([
        [once, second],
      ]),
    );
    await db.duplicateDay(meso.id, 0, 3);
    expect(decodeSupersets(await db.getSetting(supersetsKey(meso.id, 3))), [
      (await db.getDayOverride(meso.id, 2, 3))!.exerciseIdsCsv.split(','),
    ]);
  });

  test('a day outside the week adds no rest days', () {
    final plan = MesoImportData(
      name: 'Block',
      numWeeks: 1,
      days: [
        ImportDay(dayIdx: 0, label: 'Push', exercises: []),
        ImportDay(dayIdx: 100, label: 'Pull', exercises: []),
      ],
    )..fillRestDays();
    expect(plan.days, hasLength(2));
  });

  test('added weeks keep a replacement made during a final deload', () async {
    final [first, second] = (await db.getDayOverride(
      meso.id,
      2,
      0,
    ))!.exerciseIdsCsv.split(',');
    await db.upsertWeekTarget(
      mesoId: meso.id,
      weekIdx: 1,
      slotId: first,
      reps: [9, 9, 9],
      rir: [1, 1, 1],
    );
    await db.toggleDeloadWeek(meso.id, 2);
    Future<String> replace(String oldSlotId) async {
      final added = await db.createExerciseSlot(meso.id, slot.exerciseId);
      await db.replaceSlotForward(
        mesoId: meso.id,
        fromWeekIdx: 2,
        numWeeks: 3,
        dayIdx: 0,
        oldSlotId: oldSlotId,
        newSlotId: added.id,
      );
      return added.id;
    }

    final lasting = await replace(await replace(first));
    await db.duplicateMeso(meso.id, 'Copy');
    await db.setMesoNumWeeks(meso.id, 5);

    for (final week in [3, 4]) {
      expect(
        (await db.getDayOverride(meso.id, week, 0))!.exerciseIdsCsv,
        '$lasting,$second',
      );
      expect((await db.getWeekTarget(meso.id, week, lasting))?.reps, [9, 9, 9]);
    }
    final copy = (await db.select(db.mesocycles).get()).firstWhere(
      (other) => other.id != meso.id,
    );
    await db.setMesoNumWeeks(copy.id, 4);
    Future<String> copied(int week) async =>
        (await db.getDayOverride(copy.id, week, 0))!.exerciseIdsCsv;
    expect(await copied(3), await copied(2));
    await db.deleteMeso(copy.id);
    await db.deleteMeso(meso.id);
    expect(
      (await db.select(db.settings).get()).where(
        (row) => row.key.contains('_slot:'),
      ),
      isEmpty,
    );
  });

  test('added weeks keep targets when a default schedule has none', () async {
    final [first, ...] = (await db.getDayOverride(
      meso.id,
      2,
      0,
    ))!.exerciseIdsCsv.split(',');
    await db.setDayOverride(meso.id, -1, 0, [first]);
    await (db.delete(db.weekTargets)..where((t) => t.weekIdx.equals(-1))).go();
    await db.upsertWeekTarget(
      mesoId: meso.id,
      weekIdx: 1,
      slotId: first,
      reps: [9, 9, 9],
      rir: [1, 1, 1],
    );
    await db.toggleDeloadWeek(meso.id, 2);
    final added = await db.createExerciseSlot(meso.id, slot.exerciseId);
    await db.replaceSlotForward(
      mesoId: meso.id,
      fromWeekIdx: 2,
      numWeeks: 3,
      dayIdx: 0,
      oldSlotId: first,
      newSlotId: added.id,
    );
    await db.setMesoNumWeeks(meso.id, 4);

    expect((await db.getDayOverride(meso.id, -1, 0))!.exerciseIdsCsv, added.id);
    expect((await db.getWeekTarget(meso.id, 3, added.id))?.reps, [9, 9, 9]);
  });

  test('added weeks keep a replacement that the last deload omits', () async {
    await db.setMesoNumWeeks(meso.id, 4);
    final [first, second] = (await db.getDayOverride(
      meso.id,
      2,
      0,
    ))!.exerciseIdsCsv.split(',');
    await db.toggleDeloadWeek(meso.id, 2);
    await db.toggleDeloadWeek(meso.id, 3);
    final added = await db.createExerciseSlot(meso.id, slot.exerciseId);
    await db.replaceSlotForward(
      mesoId: meso.id,
      fromWeekIdx: 2,
      numWeeks: 4,
      dayIdx: 0,
      oldSlotId: first,
      newSlotId: added.id,
    );
    await db.setDayOverride(meso.id, 3, 0, [second]);
    await db.setMesoNumWeeks(meso.id, 5);

    expect(
      (await db.getDayOverride(meso.id, 4, 0))!.exerciseIdsCsv,
      '${added.id},$second',
    );
  });

  test('replacing a one-week swap can leave other weeks alone', () async {
    Future<List<String>> schedule(int week) async =>
        (await db.getDayOverride(meso.id, week, 0))!.exerciseIdsCsv.split(',');
    Future<String> newSlot() async =>
        (await db.createExerciseSlot(meso.id, slot.exerciseId)).id;
    final [first, second] = await schedule(2);
    final once = await newSlot();
    final next = await newSlot();
    await db.setDayOverride(
      meso.id,
      1,
      0,
      [once, second],
      swappedOut: first,
      swappedIn: once,
    );
    await db.replaceSlotForward(
      mesoId: meso.id,
      fromWeekIdx: 0,
      numWeeks: 3,
      dayIdx: 0,
      oldSlotId: once,
      newSlotId: next,
      promoteSwap: false,
    );

    expect(await schedule(1), [next, second]);
    expect(await schedule(2), [first, second]);
    expect(await db.getSetting(swappedSlotKey(meso.id, next)), first);
  });

  test('a progression covers only the weeks of its exercise', () async {
    await db.setMesoNumWeeks(meso.id, 5);
    Future<void> trainOnly(Set<int> weeks) async {
      for (var week = 0; week < 5; week++) {
        await db.setDayOverride(meso.id, week, 0, [
          if (weeks.contains(week)) slot.id,
        ]);
      }
    }

    await trainOnly({2, 3, 4});
    await db.applyExerciseProgression(
      mesoId: meso.id,
      numWeeks: 5,
      slotId: slot.id,
      sets: [(startReps: 6, endReps: 10, startRir: 3, endRir: 1)],
      deloadWeeks: {0, 3},
    );
    final partial = [
      for (final week in [2, 3, 4])
        await db.getWeekTarget(meso.id, week, slot.id),
    ].map((target) => (target!.reps, target.rir)).toList();
    await trainOnly({0, 1, 2});
    await db.applyExerciseProgression(
      mesoId: meso.id,
      numWeeks: 5,
      slotId: slot.id,
      sets: [(startReps: 6, endReps: 10, startRir: 3, endRir: 1)],
      deloadWeeks: {1},
    );
    final whole = [
      for (final week in [0, 1, 2])
        await db.getWeekTarget(meso.id, week, slot.id),
    ].map((target) => (target!.reps, target.rir)).toList();
    expect('$partial', '$whole');
  });

  test('a progression reaches weeks where its exercise is swapped', () async {
    final [first, second] = (await db.getDayOverride(
      meso.id,
      2,
      0,
    ))!.exerciseIdsCsv.split(',');
    final once = await db.createExerciseSlot(meso.id, slot.exerciseId);
    await db.setDayOverride(
      meso.id,
      2,
      0,
      [once.id, second],
      swappedOut: first,
      swappedIn: once.id,
    );
    await db.applyExerciseProgression(
      mesoId: meso.id,
      numWeeks: 3,
      slotId: first,
      sets: [(startReps: 20, endReps: 20, startRir: 1, endRir: 1)],
    );
    await db.setMesoNumWeeks(meso.id, 4);
    expect((await db.getWeekTarget(meso.id, 2, first))?.reps, [20]);
    expect(
      (await db.getDayOverride(meso.id, 3, 0))!.exerciseIdsCsv,
      '$first,$second',
    );
    expect((await db.getWeekTarget(meso.id, 3, first))?.reps, [20]);
  });

  test('a progression follows every day that trains the exercise', () async {
    await db.setDayOverride(meso.id, -1, 3, [slot.id]);
    await db.setDayOverride(meso.id, 1, 0, []);
    await db.setDayOverride(meso.id, 2, 0, []);
    await db.setDayOverride(meso.id, 2, 3, []);
    expect(await db.weeksTraining(meso.id, slot.id), [0, 1]);
    await db.applyExerciseProgression(
      mesoId: meso.id,
      numWeeks: 3,
      slotId: slot.id,
      sets: [(startReps: 8, endReps: 12, startRir: 3, endRir: 0)],
    );
    Future<WeekTarget?> target(int week) =>
        db.getWeekTarget(meso.id, week, slot.id);
    expect((await target(0))?.reps, [12]);
    expect((await target(0))?.rir, [3]);
    expect((await target(1))?.rir, [0]);
    expect((await target(2))?.rir, [0]);
  });

  test('an imported week stores only its own targets', () {
    final plan = MesoImportData(
      name: 'Block',
      numWeeks: 3,
      days: [
        ImportDay(
          dayIdx: 0,
          label: 'Push',
          exercises: [
            for (final (name, skipped) in [('Dips', 1), ('Rows', 2)])
              ImportExercise(
                name: name,
                muscleGroup: 'chest',
                weekTargets: [
                  for (var week = 0; week < 3; week++)
                    ImportWeekTarget(
                      weekIdx: week,
                      reps: [if (week != skipped) 8 + week],
                      rir: [if (week != skipped) 2],
                    ),
                ],
              ),
          ],
        ),
      ],
    ).asPrescribedEachWeek();
    final changed = plan.days.single.changedWeeks;
    expect(changed.keys, unorderedEquals([1, 2]));
    for (final MapEntry(key: week, value: exercises) in changed.entries) {
      expect(exercises.single.weekTargets.single.weekIdx, week);
      expect(exercises.single.weekTargets.single.reps, [8 + week]);
    }
  });

  test('a progression keeps a swapped deload easy', () async {
    await db.toggleDeloadWeek(meso.id, 2);
    await db.setDayOverride(meso.id, 2, 0, []);
    await db.applyExerciseProgression(
      mesoId: meso.id,
      numWeeks: 3,
      slotId: slot.id,
      sets: [(startReps: 8, endReps: 12, startRir: 3, endRir: 0)],
      deloadWeeks: {2},
    );
    expect((await db.getWeekTarget(meso.id, 2, slot.id))?.rir, [4]);
  });

  test('saving a day for every week makes its swaps permanent', () async {
    for (final save in [
      (List<String> slots) =>
          db.setWeekForwardOverride(meso.id, 0, 3, 0, slots),
      (List<String> slots) =>
          db.setSupersets(meso.id, 0, [], newSchedule: slots),
    ]) {
      final original = (await db.getDayOverride(
        meso.id,
        1,
        0,
      ))!.exerciseIdsCsv.split(',').first;
      final once = await db.createExerciseSlot(meso.id, slot.exerciseId);
      await db.setDayOverride(
        meso.id,
        1,
        0,
        [once.id],
        swappedOut: original,
        swappedIn: once.id,
      );
      await save([once.id]);
      expect(await db.getSetting(swappedSlotKey(meso.id, once.id)), isNull);
    }
  });

  test(
    'a copied one-week swap keeps targets of weeks on the default',
    () async {
      final once = await db.createExerciseSlot(meso.id, slot.exerciseId);
      await db.setDayOverride(
        meso.id,
        1,
        0,
        [once.id],
        swappedOut: slot.id,
        swappedIn: once.id,
      );
      await db.setDayOverride(meso.id, -1, 0, [once.id]);
      await (db.delete(
        db.dayOverrides,
      )..where((t) => t.weekIdx.equals(2))).go();
      await db.upsertWeekTarget(
        mesoId: meso.id,
        weekIdx: 2,
        slotId: once.id,
        reps: [7],
        rir: [1],
      );
      await db.duplicateDay(meso.id, 0, 5);
      final copied = (await db.getDayOverride(meso.id, 1, 5))!.exerciseIdsCsv;
      expect(copied, isNot(once.id));
      expect((await db.getWeekTarget(meso.id, 2, copied))?.reps, [7]);
    },
  );

  test('a shared plan adds weeks with the targets it was training', () async {
    await db.setWeekForwardOverride(meso.id, 0, 3, 0, [slot.id]);
    await db.setDayOverride(meso.id, -1, 0, [slot.id]);
    await (db.delete(db.weekTargets)..where((t) => t.weekIdx.equals(-1))).go();
    await db.upsertWeekTarget(
      mesoId: meso.id,
      weekIdx: 1,
      slotId: slot.id,
      reps: [8, 8],
      rir: [1, 1],
    );
    await db.toggleDeloadWeek(meso.id, 2);
    final shared = await db.exportMesoForSharing(meso.id);
    final added = shared.data.days.first.exercisesForWeek(-1).single;
    expect(added.targetForWeek(-1).reps, [8, 8]);
  });

  test('an added week finds targets from before its last week', () async {
    await db.setDayOverride(meso.id, -1, 0, [slot.id]);
    await db.setDayOverride(meso.id, 2, 0, []);
    await (db.delete(
      db.weekTargets,
    )..where((t) => t.weekIdx.isIn([2, -1]))).go();
    await db.upsertWeekTarget(
      mesoId: meso.id,
      weekIdx: 1,
      slotId: slot.id,
      reps: [7, 7],
      rir: [1, 1],
    );
    await db.setMesoNumWeeks(meso.id, 4);
    expect((await db.getWeekTarget(meso.id, 3, slot.id))?.reps, [7, 7]);
  });

  test('a shared plan forgets a swap for one session in added weeks', () async {
    final [first, second] = (await db.getDayOverride(
      meso.id,
      2,
      0,
    ))!.exerciseIdsCsv.split(',');
    await db
        .into(db.exercises)
        .insert(
          ExercisesCompanion.insert(
            id: 'push-up',
            name: 'Push-Up',
            group: 'chest',
          ),
        );
    final once = await db.createExerciseSlot(meso.id, 'push-up');
    await db.setDayOverride(
      meso.id,
      2,
      0,
      [once.id, second],
      swappedOut: first,
      swappedIn: once.id,
    );
    final shared = await db.exportMesoForSharing(meso.id);
    final copy = await db.importMesoFromPlan(shared.data);
    await db.setMesoNumWeeks(copy.id, 4);
    Future<List<String>> names(int week) async {
      final ids = (await db.getDayOverride(
        copy.id,
        week,
        0,
      ))?.exerciseIdsCsv.split(',');
      final schedule =
          ids ??
          (await db.getDayOverride(copy.id, -1, 0))!.exerciseIdsCsv.split(',');
      final slots = {
        for (final slot in await db.getSlotsByIds(schedule)) slot.id: slot,
      };
      return [
        for (final id in schedule)
          (await db.exercisesByIds([slots[id]!.exerciseId])).single.name,
      ];
    }

    expect(await names(2), ['Push-Up', 'Rows']);
    expect(await names(3), ['Dips', 'Rows']);
  });

  test('sharing a swapped week leaves earlier rest weeks alone', () async {
    final once = await db.createExerciseSlot(meso.id, slot.exerciseId);
    await db.setDayOverride(meso.id, 2, 4, [slot.id]);
    await db.setDayOverride(
      meso.id,
      2,
      4,
      [once.id],
      swappedOut: slot.id,
      swappedIn: once.id,
    );
    final shared = await db.exportMesoForSharing(meso.id);
    final day = shared.data.days.singleWhere((day) => day.dayIdx == 4);
    expect(day.exercisesForWeek(0), isEmpty);
    expect(day.exercisesForWeek(1), isEmpty);
    expect(day.exercisesForWeek(-1), hasLength(1));
  });

  test('sharing keeps targets of a replacement made in a deload', () async {
    final [first, second] = (await db.getDayOverride(
      meso.id,
      2,
      0,
    ))!.exerciseIdsCsv.split(',');
    await db.upsertWeekTarget(
      mesoId: meso.id,
      weekIdx: 1,
      slotId: first,
      reps: [7, 7],
      rir: [1, 1],
    );
    await db.toggleDeloadWeek(meso.id, 2);
    final next = await db.createExerciseSlot(meso.id, slot.exerciseId);
    await db.replaceSlotForward(
      mesoId: meso.id,
      fromWeekIdx: 2,
      numWeeks: 3,
      dayIdx: 0,
      oldSlotId: first,
      newSlotId: next.id,
    );
    final shared = await db.exportMesoForSharing(meso.id);
    final added = shared.data.days.first.exercisesForWeek(-1);
    expect(added.first.targetForWeek(-1).reps, [7, 7]);
    await db.setMesoNumWeeks(meso.id, 4);
    expect(
      (await db.getDayOverride(meso.id, 3, 0))!.exerciseIdsCsv,
      '${next.id},$second',
    );
    expect((await db.getWeekTarget(meso.id, 3, next.id))?.reps, [7, 7]);
  });

  test('added weeks look past one-week swaps in a final deload', () async {
    final [first, second] = (await db.getDayOverride(
      meso.id,
      2,
      0,
    ))!.exerciseIdsCsv.split(',');
    await db.toggleDeloadWeek(meso.id, 2);
    Future<String> newSlot() async =>
        (await db.createExerciseSlot(meso.id, slot.exerciseId)).id;
    Future<void> replace(String oldSlotId, String newSlotId) =>
        db.replaceSlotForward(
          mesoId: meso.id,
          fromWeekIdx: 2,
          numWeeks: 3,
          dayIdx: 0,
          oldSlotId: oldSlotId,
          newSlotId: newSlotId,
        );
    Future<String> added() async {
      await db.setMesoNumWeeks(meso.id, 4);
      final csv = (await db.getDayOverride(meso.id, 3, 0))!.exerciseIdsCsv;
      await db.deleteWeek(meso.id, 3);
      return csv;
    }

    final lasting = await newSlot();
    final once = await newSlot();
    final promoted = await newSlot();
    await replace(first, lasting);
    await db.setDayOverride(
      meso.id,
      2,
      0,
      [once, second],
      swappedOut: lasting,
      swappedIn: once,
    );
    expect(await added(), '$lasting,$second');
    await replace(once, promoted);
    expect(await added(), '$promoted,$second');
  });

  test('an exercise used on another day is not taken for a swap', () async {
    final [first, second] = (await db.getDayOverride(
      meso.id,
      0,
      0,
    ))!.exerciseIdsCsv.split(',');
    final rotating = (await db.createExerciseSlot(meso.id, slot.exerciseId)).id;
    final swapped = (await db.createExerciseSlot(meso.id, slot.exerciseId)).id;
    await db.setWeekForwardOverride(meso.id, 1, 3, 0, [rotating, second]);
    await db.setDayOverride(meso.id, 0, 2, [rotating]);
    await db.upsertWeekTarget(
      mesoId: meso.id,
      weekIdx: 0,
      slotId: rotating,
      reps: [8],
      rir: [2],
    );

    await db.replaceSlotForward(
      mesoId: meso.id,
      fromWeekIdx: 0,
      numWeeks: 3,
      dayIdx: 0,
      oldSlotId: first,
      newSlotId: swapped,
    );

    expect(
      (await db.getDayOverride(meso.id, 1, 0))!.exerciseIdsCsv,
      '$rotating,$second',
    );
  });

  test('a new week uses the targets of its default schedule', () async {
    final added = (await db.createExerciseSlot(meso.id, slot.exerciseId)).id;
    await db.setDayOverride(meso.id, -1, 0, [added]);
    await db.upsertWeekTarget(
      mesoId: meso.id,
      weekIdx: -1,
      slotId: added,
      reps: [15, 15],
      rir: [1, 1],
    );
    await db.upsertWeekTarget(
      mesoId: meso.id,
      weekIdx: 2,
      slotId: added,
      reps: [6],
      rir: [2],
    );
    await db.setMesoNumWeeks(meso.id, 4);
    expect((await db.getWeekTarget(meso.id, 3, added))?.reps, [15, 15]);
  });

  test('a new week on a plan with a default schedule gets targets', () async {
    await db.setDayOverride(meso.id, -1, 0, [slot.id]);
    await db.setMesoNumWeeks(meso.id, 4);

    expect(await db.getDayOverride(meso.id, 3, 0), isNull);
    expect((await db.getWeekTarget(meso.id, 3, slot.id))?.reps, [8, 8]);
  });

  Future<void> giveAddedWeeksADefault() async {
    await db.setDayOverride(meso.id, -1, 0, [slot.id]);
    await db.upsertWeekTarget(
      mesoId: meso.id,
      weekIdx: -1,
      slotId: slot.id,
      reps: [15, 15],
      rir: [1, 1],
    );
  }

  Future<List<int>?> addedReps() async {
    await db.setMesoNumWeeks(meso.id, 4);
    return (await db.getWeekTarget(meso.id, 3, slot.id))?.reps;
  }

  Future<void> applyForward(int fromWeekIdx, {int numWeeks = 3}) =>
      db.applyWeekTargetForward(
        mesoId: meso.id,
        fromWeekIdx: fromWeekIdx,
        numWeeks: numWeeks,
        slotId: slot.id,
        reps: [5],
        rir: [2],
      );

  test(
    'an added week keeps a target applied to the rest of the plan',
    () async {
      await giveAddedWeeksADefault();
      await applyForward(1);
      final shared = await db.exportMesoForSharing(meso.id);
      expect(
        shared.data.days.first
            .exercisesForWeek(-1)
            .single
            .targetForWeek(-1)
            .reps,
        [5],
      );
      expect(await addedReps(), [5]);
    },
  );

  test('an added week trains as hard as a progression entered', () async {
    final meso = await db.createMeso('Block');
    final dips = await db.findOrCreateExerciseByName('Dips', 'chest');
    final slot = await db.createExerciseSlot(meso.id, dips.id);
    final last = meso.numWeeks - 1;
    await db.toggleDeloadWeek(meso.id, last);
    await db.setDayOverride(meso.id, last, 0, [slot.id]);
    await db.applyExerciseProgression(
      mesoId: meso.id,
      numWeeks: meso.numWeeks,
      slotId: slot.id,
      sets: [(startReps: 8, startRir: 3, endReps: 8, endRir: 3)],
      deloadWeeks: {last},
    );
    expect((await db.getWeekTarget(meso.id, last, slot.id))!.rir, [4]);
    await db.setMesoNumWeeks(meso.id, meso.numWeeks + 1);
    final added = await db.getWeekTarget(meso.id, last + 1, slot.id);
    expect(added?.reps, [8]);
    expect(added?.rir, [3]);
  });

  test('an added week keeps the end of a progression', () async {
    await giveAddedWeeksADefault();
    await db.applyExerciseProgression(
      mesoId: meso.id,
      numWeeks: 3,
      slotId: slot.id,
      sets: [(startReps: 20, endReps: 20, startRir: 1, endRir: 1)],
    );
    expect(await addedReps(), [20]);
  });

  test('a target for some weeks leaves the default for added weeks', () async {
    await giveAddedWeeksADefault();
    await applyForward(0, numWeeks: 2);
    expect(await addedReps(), [15, 15]);
  });

  test(
    'a target for a final deload leaves the default for added weeks',
    () async {
      await giveAddedWeeksADefault();
      await db.toggleDeloadWeek(meso.id, 2);
      await applyForward(2);
      expect(await addedReps(), [15, 15]);
    },
  );

  test('added weeks keep a deload replacement after an earlier one', () async {
    await db.toggleDeloadWeek(meso.id, 2);
    final [first, second] = (await db.getDayOverride(
      meso.id,
      0,
      0,
    ))!.exerciseIdsCsv.split(',');
    Future<String> replaceFrom(int week) async {
      final added = await db.createExerciseSlot(meso.id, slot.exerciseId);
      await db.replaceSlotForward(
        mesoId: meso.id,
        fromWeekIdx: week,
        numWeeks: 3,
        dayIdx: 0,
        oldSlotId: first,
        newSlotId: added.id,
        promoteSwap: false,
      );
      return added.id;
    }

    final inDeload = await replaceFrom(2);
    final earlier = await replaceFrom(0);
    await db.setMesoNumWeeks(meso.id, 4);

    expect(
      (await db.getDayOverride(meso.id, 1, 0))!.exerciseIdsCsv,
      '$earlier,$second',
    );
    expect(
      (await db.getDayOverride(meso.id, 3, 0))!.exerciseIdsCsv,
      '$inDeload,$second',
    );
    expect((await db.getWeekTarget(meso.id, 3, inDeload))?.reps, [8, 8]);
  });
}
