import 'dart:convert';

import 'package:drift/native.dart';
import 'package:strength_guru_core/db/database.dart';
import 'package:strength_guru_core/db/queries.dart';
import 'package:strength_guru_core/models/meso_import_data.dart';
import 'package:strength_guru_core/services/plan_file.dart';
import 'package:strength_guru_core/services/supersets.dart';
import 'package:strength_guru_core/sync/protocol.dart';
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
      exercises: [_exercise('Dips'), _exercise('Rows'), _exercise('Curls')],
      supersets: const [
        [(name: 'Dips', slot: 0), (name: 'Rows', slot: 0)],
      ],
    ),
  ],
);

void main() {
  group('grouping', () {
    test('members are brought beside the first one and labelled', () {
      const groups = [
        ['c', 'a'],
        ['d', 'e'],
      ];
      final order = arrangeSupersets(
        ['a', 'b', 'c', 'd', 'e'],
        (id) => id,
        groups,
      );
      expect(order, ['b', 'c', 'a', 'd', 'e']);
      expect(labelSupersets(order, groups), {
        'c': 'A1',
        'a': 'A2',
        'd': 'B1',
        'e': 'B2',
      });
    });

    test('exercises missing from the day do not count as members', () {
      const groups = [
        ['a', 'swapped in', 'b'],
        ['c', 'gone'],
      ];
      expect(arrangeSupersets(['a', 'b', 'c'], (id) => id, groups), [
        'a',
        'b',
        'c',
      ]);
      expect(labelSupersets(['a', 'b', 'c'], groups), {'a': 'A1', 'b': 'A2'});
    });

    test('repeats stay in place while the first joins its group', () {
      expect(
        arrangeSupersets(
          ['a', 'b', 'a', 'c'],
          (id) => id,
          const [
            ['c', 'a'],
          ],
        ),
        ['b', 'a', 'c', 'a'],
      );
      expect(arrangeSupersets(['a', 'b', 'a', 'c'], (id) => id, const []), [
        'a',
        'b',
        'a',
        'c',
      ]);
    });

    test('joining extends a group and takes the exercise from its old one', () {
      expect(joinSuperset(const [], 'a', 'b'), [
        ['a', 'b'],
      ]);
      expect(
        joinSuperset(
          const [
            ['a', 'b'],
            ['c', 'd'],
          ],
          'b',
          'c',
        ),
        [
          ['a', 'b', 'c'],
        ],
      );
    });

    test('undoing a group made today brings back the planned one', () {
      const planned = [
        ['a', 'b'],
      ];
      final joined = joinSuperset(planned, 'a', 'c');
      expect(undoSuperset(joined, planned, 'c'), planned);
      expect(undoSuperset(planned, planned, 'a'), isEmpty);
    });

    test('undoing a borrowed exercise restores its planned group', () {
      const planned = [
        ['a', 'b', 'c'],
      ];
      final borrowed = joinSuperset(planned, 'd', 'b');
      expect(borrowed, [
        ['a', 'c'],
        ['d', 'b'],
      ]);
      expect(undoSuperset(borrowed, planned, 'd'), planned);
      expect(undoSuperset(borrowed, planned, 'a'), [
        ['d', 'b'],
      ]);
      final both = joinSuperset(borrowed, 'e', 'c');
      expect(undoSuperset(both, planned, 'd'), [
        ['e', 'c'],
        ['a', 'b'],
      ]);
    });

    test('undoing one half of a split group keeps the other', () {
      const planned = [
        ['a', 'b', 'c', 'd'],
      ];
      const split = [
        ['a', 'b'],
        ['c', 'd'],
      ];
      expect(undoSuperset(split, planned, 'a'), [
        ['c', 'd'],
      ]);
      expect(undoSuperset([split.first], planned, 'a'), isEmpty);
    });

    test(
      'undoing the borrower after undoing the remnant clears all groups',
      () {
        const planned = [
          ['a', 'b', 'c'],
        ];
        final borrowed = joinSuperset(planned, 'd', 'b');
        final afterRemnant = undoSuperset(borrowed, planned, 'a');
        expect(afterRemnant, [
          ['d', 'b'],
        ]);
        expect(undoSuperset(afterRemnant, planned, 'd'), isEmpty);
      },
    );

    test('damaged stored groups are ignored', () {
      for (final stored in [null, '', '{', '{}', '[1]', '[["a",2]]']) {
        expect(decodeSupersets(stored), isEmpty, reason: '$stored');
      }
    });
  });

  group('stored groups', () {
    late AppDatabase db;
    late Mesocycle meso;
    late List<String> slots;

    Future<List<List<String>>> planned(int day, [String? mesoId]) async =>
        decodeSupersets(
          await db.getSetting(supersetsKey(mesoId ?? meso.id, day)),
        );
    Future<String?> workout(int week, int day) =>
        db.getSetting(workoutSupersetsKey(meso.id, week, day));
    Future<List<String>> scheduled(String mesoId, int day) async =>
        (await db.getDayOverride(mesoId, 0, day))!.exerciseIdsCsv.split(',');

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      meso = await db.importMesoFromPlan(_plan());
      slots = await scheduled(meso.id, 0);
    });

    test('an imported plan keeps its groups', () async {
      expect(await planned(0), [slots.sublist(0, 2)]);
    });

    test('a workout group leaves the plan alone and can be removed', () async {
      Future<void> send(Object? groups) => executeCommand(
        db,
        'setWorkoutSupersets',
        {'mesoId': meso.id, 'weekIdx': 1, 'dayIdx': 0, 'groups': groups},
      );
      await send([
        [slots[0], slots[2]],
      ]);
      expect(jsonDecode((await workout(1, 0))!), [
        [slots[0], slots[2]],
      ]);
      expect(await planned(0), [slots.sublist(0, 2)]);
      await send(null);
      expect(await workout(1, 0), isNull);
    });

    test('groups that are too small or share an exercise are refused', () {
      for (final groups in [
        [
          ['a'],
        ],
        [
          ['a', 'a'],
        ],
        [
          ['a', 'b'],
          ['b', 'c'],
        ],
        [
          ['a', 2],
        ],
        'a',
      ]) {
        expect(
          () => executeCommand(db, 'setWorkoutSupersets', {
            'mesoId': meso.id,
            'weekIdx': 0,
            'dayIdx': 0,
            'groups': groups,
          }),
          throwsA(isA<ProtocolException>()),
          reason: '$groups',
        );
      }
    });

    test('a swapped exercise takes the place of the old one', () async {
      await db.setWorkoutSupersets(meso.id, 1, 0, [
        [slots[0], slots[2]],
      ]);
      await db.swapInSupersets(meso.id, 0, slots[0], 'new');
      expect(await planned(0), [
        [slots[0], 'new', slots[1]],
      ]);
      expect(decodeSupersets(await workout(1, 0)), [
        [slots[0], 'new', slots[2]],
      ]);
    });

    test('a full day keeps its groups after a swap', () async {
      final ids = [for (var i = 0; i < maxSupersetExercises; i++) '$i'];
      await db.setSupersets(meso.id, 0, [ids]);
      await db.swapInSupersets(meso.id, 0, '0', 'new');
      expect((await planned(0)).single, hasLength(ids.length + 1));
    });

    group('plan changes', () {
      late String a, b, c, d, e;

      Future<void> plan(Supersets groups) =>
          db.setSupersets(meso.id, 0, groups);
      Future<void> schedule(int week, List<String> ids) =>
          db.setDayOverride(meso.id, week, 0, ids);
      Future<void> scheduleAll(List<String> ids) async {
        for (final week in [-1, 0, 1, 2]) {
          await schedule(week, ids);
        }
      }

      setUp(() async {
        [a, b, c] = slots;
        final added = [
          for (final row
              in await db
                  .select(db.exercises)
                  .get()
                  .then((rows) => rows.take(2)))
            (await db.createExerciseSlot(meso.id, row.id)).id,
        ];
        [d, e] = added;
        await scheduleAll([a, b, c, d, e]);
      });

      test('reach a workout with its own groups', () async {
        await db.setWorkoutSupersets(meso.id, 1, 0, const []);
        await plan([
          [a, b],
          [c, d],
        ]);
        expect(decodeSupersets(await workout(1, 0)), [
          [c, d],
        ]);
        await plan([
          [a, b],
        ]);
        expect(await workout(1, 0), '[]');
        await plan(const []);
        expect(await workout(1, 0), isNull);

        await db.setWorkoutSupersets(meso.id, 1, 0, [
          [a, c],
        ]);
        await plan([
          [a, b],
          [d, e],
        ]);
        expect(decodeSupersets(await workout(1, 0)), [
          [a, c],
          [d, e],
        ]);
      });

      test('recognise a planned pair after a swap in another week', () async {
        await schedule(0, [e, b, c, d]);
        await db.swapInSupersets(meso.id, 0, a, e);
        await schedule(1, [a, b, c, d]);
        await db.setWorkoutSupersets(meso.id, 1, 0, [
          [a, b],
          [c, d],
        ]);
        await plan(const []);
        expect(decodeSupersets(await workout(1, 0)), [
          [c, d],
        ]);
      });

      test('replace a workout group whose exercise was removed', () async {
        await plan(const []);
        await db.setWorkoutSupersets(meso.id, 1, 0, [
          [a, c],
        ]);
        await db.setSupersets(
          meso.id,
          0,
          [
            [a, b],
          ],
          newSchedule: [a, b],
        );
        expect(await workout(1, 0), isNull);
      });

      test('a swap for later weeks keeps the pair in each workout', () async {
        Future<void> swapForward(int week, String x, String y) async {
          await db.swapInSupersets(meso.id, 0, x, y);
          await db.setWeekForwardOverride(meso.id, week, 3, 0, [y, b, c]);
        }

        final other = [
          [c, d],
        ];
        await db.swapInSupersets(meso.id, 0, a, d);
        await schedule(1, [d, b, c, e]);
        await db.setWorkoutSupersets(meso.id, 1, 0, [
          [d, b],
          [c, e],
        ]);
        await db.setWorkoutSupersets(meso.id, 2, 0, const []);
        await db.setWorkoutSupersets(meso.id, 0, 0, other);
        await swapForward(1, a, 'y');
        expect(await workout(1, 0), isNull);
        expect(supersetsAmong(await scheduled(meso.id, 0), other), other);
        expect(decodeSupersets(await workout(0, 0)), other);
        expect(await workout(2, 0), '[]');
        expect(supersetsAmong(['y', b, c], await planned(0)), [
          ['y', b],
        ]);
      });

      test('a swap for later weeks keeps a workout-only pair', () async {
        await plan(const []);
        await db.setWorkoutSupersets(meso.id, 1, 0, [
          [a, c],
        ]);
        await db.swapInSupersets(meso.id, 0, a, 'x');
        await db.setWeekForwardOverride(meso.id, 0, 3, 0, ['x', b, c]);
        expect(decodeSupersets(await workout(1, 0)), [
          ['x', c],
        ]);
      });

      test('return borrowed exercises when the borrower is removed', () async {
        await db.setWorkoutSupersets(meso.id, 1, 0, [
          [c, a],
        ]);
        await db.setWeekForwardOverride(meso.id, 0, 3, 0, [a, b, d, e]);
        expect(await workout(1, 0), isNull);

        final trio = [
          [a, b, d],
        ];
        await scheduleAll([a, b, c, d, e]);
        await plan(trio);
        await db.setWorkoutSupersets(meso.id, 1, 0, [
          [a, d],
          [c, b],
        ]);
        await db.setWeekForwardOverride(meso.id, 0, 3, 0, [e, d, c, b, a]);
        expect(
          decodeSupersets(await workout(1, 0)),
          unorderedEquals([
            [a, d],
            [c, b],
          ]),
        );
        await db.setWeekForwardOverride(meso.id, 0, 3, 0, [a, b, d, e]);
        expect(await workout(1, 0), isNull);
      });

      test('keep the rest of a borrowed group undone', () async {
        final trio = [
          [a, b, c],
        ];
        await plan(trio);
        await db.setWorkoutSupersets(meso.id, 1, 0, [
          [d, b],
        ]);
        await plan(trio);
        expect(decodeSupersets(await workout(1, 0)), [
          [d, b],
        ]);
      });

      test('keep a pair undone when its swap is reverted', () async {
        await db.swapInSupersets(meso.id, 0, a, d);
        await schedule(1, [d, b, c]);
        await db.setWorkoutSupersets(meso.id, 1, 0, const []);
        await db.setSupersets(
          meso.id,
          0,
          [
            [a, b],
          ],
          newSchedule: [a, b, c],
        );
        expect(await workout(1, 0), '[]');
      });

      test('save together with the new schedule', () async {
        await schedule(1, [c]);
        await db.setSupersets(
          meso.id,
          0,
          [
            [b, a],
          ],
          newSchedule: [c, b, a],
        );
        for (final week in [-1, 0, 1, 2]) {
          final day = await db.getDayOverride(meso.id, week, 0);
          expect(day!.exerciseIdsCsv, [c, b, a].join(','), reason: '$week');
        }
      });

      test('keep the plan when an overwrite brings back a swap', () async {
        await db.swapInSupersets(meso.id, 0, a, e);
        await schedule(1, [e, b, c, d]);
        await db.setWorkoutSupersets(meso.id, 1, 0, [
          [e, b],
          [c, d],
        ]);
        await db.setSupersets(
          meso.id,
          0,
          [
            [a, b],
          ],
          newSchedule: [a, b, c, d],
        );
        expect(decodeSupersets(await workout(1, 0)), [
          [c, d],
          [a, b],
        ]);
      });
    });

    test('a swap that was already applied changes nothing', () async {
      final group = [slots.sublist(0, 2)];
      await db.swapInSupersets(meso.id, 0, slots[0], slots[1]);
      await db.swapInSupersets(meso.id, 0, slots[0], slots[0]);
      expect(await planned(0), group);
    });

    test('groups follow copied, swapped and cleared days', () async {
      final group = [slots.sublist(0, 2)];
      await db.setWorkoutSupersets(meso.id, 1, 0, const []);
      await db.duplicateDay(meso.id, 0, 3);
      expect(await planned(3), group);
      await db.clearDay(meso.id, 3);
      expect(await planned(3), isEmpty);
      await db.swapDays(meso.id, 0, 4);
      expect(await planned(0), isEmpty);
      expect(await workout(1, 0), isNull);
      expect(await planned(4), group);
      expect(await workout(1, 4), '[]');
    });

    test('damaged workout superset keys are skipped', () async {
      await db.setSetting('workout_supersets:${meso.id}:invalid:0', '[]');
      await db.setWorkoutSupersets(meso.id, 1, 0, const []);
      await db.setSupersets(meso.id, 0, const []);
      await db.clearDay(meso.id, 0);
      expect(await workout(1, 0), isNull);
    });

    test('deleting a week moves later workout groups', () async {
      final group = [
        [slots[0], slots[2]],
      ];
      await db.setWorkoutSupersets(meso.id, 1, 0, const []);
      await db.setWorkoutSupersets(meso.id, 2, 0, group);
      await db.deleteWeek(meso.id, 1);
      expect(decodeSupersets(await workout(1, 0)), group);
      expect(await workout(2, 0), isNull);
    });

    test('a duplicated block has its own groups', () async {
      await db.duplicateMeso(meso.id, 'Copy');
      final copy = (await db.getActiveMesocycle())!;
      final copied = await scheduled(copy.id, 0);
      expect(await planned(0, copy.id), [copied.sublist(0, 2)]);
      await db.setWorkoutSupersets(meso.id, 1, 0, const []);
      await db.deleteMeso(meso.id);
      expect(await db.getSetting(supersetsKey(meso.id, 0)), isNull);
      expect(await workout(1, 0), isNull);
      expect(await planned(0, copy.id), isNotEmpty);
    });

    test('wiping training data removes groups and notes', () async {
      await db.setSetting(exerciseNoteKey('dips'), 'Seat 4');
      await db.wipeAllData();
      expect(await db.select(db.settings).get(), isEmpty);
    });
  });

  group('shared plan files', () {
    Map<String, dynamic> contents(List<int> file) =>
        jsonDecode(utf8.decode(file)) as Map<String, dynamic>;

    test('groups survive sharing', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final meso = await db.importMesoFromPlan(_plan());
      final shared = (await db.exportMesoForSharing(meso.id)).data;
      final file = encodePlanFile(shared);
      expect(contents(file)['version'], 2);
      final decoded = decodePlanFile(file);
      expect(decoded.days.single.supersets, _plan().days.single.supersets);
      final copy = await db.importMesoFromPlan(decoded);
      expect(
        (await db.exportMesoForSharing(copy.id)).data.toJson(),
        shared.toJson(),
      );
    });

    test('a plan without groups still opens in older versions', () {
      final plan = _plan();
      plan.days[0] = ImportDay(
        dayIdx: 0,
        label: '',
        exercises: plan.days.single.exercises,
      );
      final file = contents(encodePlanFile(plan));
      expect(file['version'], 1);
      expect(jsonEncode(file), isNot(contains('supersets')));
    });

    test('broken groups are refused', () {
      for (final supersets in [
        'a',
        [
          [
            {'name': 'Dips'},
          ],
        ],
        [
          [
            {'name': 'Dips'},
            {'name': 'Dips'},
          ],
        ],
        [
          [
            {'name': 'Dips'},
            {'name': 'Unknown'},
          ],
        ],
      ]) {
        final file = contents(encodePlanFile(_plan()));
        ((file['plan'] as Map)['days'] as List).single['supersets'] = supersets;
        expect(
          () => decodePlanFile(utf8.encode(jsonEncode(file))),
          throwsA(isA<PlanFileException>()),
          reason: '$supersets',
        );
      }
    });
  });
}
