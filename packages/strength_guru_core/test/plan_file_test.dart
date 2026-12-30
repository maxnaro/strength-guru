import 'dart:convert';

import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:drift/native.dart';
import 'package:strength_guru_core/data/starter_plans.dart';
import 'package:strength_guru_core/db/database.dart';
import 'package:strength_guru_core/db/queries.dart';
import 'package:strength_guru_core/models/meso_import_data.dart';
import 'package:strength_guru_core/seed/seeder.dart';
import 'package:strength_guru_core/services/plan_file.dart';
import 'package:strength_guru_core/sync/protocol.dart';
import 'package:test/test.dart';

Future<AppDatabase> library() async {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await Seeder.seedExerciseLibrary(db);
  return db;
}

ImportExercise exercise(String name, int reps, {int slot = 0, int week = 0}) =>
    ImportExercise(
      name: name,
      muscleGroup: 'chest',
      slot: slot,
      weekTargets: [
        ImportWeekTarget(weekIdx: week, reps: [reps, reps], rir: [2, 1]),
      ],
    );

MesoImportData variedPlan() => MesoImportData(
  name: 'Varied',
  numWeeks: 3,
  deloadWeeks: {2},
  days: [
    ImportDay(
      dayIdx: 0,
      label: 'Push',
      exercises: [exercise('Dips', 5), exercise('Dips', 12, slot: 1)],
      changedWeeks: {
        -1: [exercise('Dips', 6, week: -1)],
        1: [exercise('Pull-ups', 9, week: 1)],
        2: [],
      },
    ),
    ImportDay(dayIdx: 2, label: 'Mobility', exercises: []),
    ImportDay(dayIdx: 4, label: '', exercises: [exercise('Dips', 20, slot: 2)]),
  ],
);

Future<MesoImportData> shared(AppDatabase db, String mesoId) async =>
    (await db.exportMesoForSharing(mesoId)).data;

Map<String, dynamic> validFile() => {
  'format': 'strength-guru-plan',
  'version': 1,
  'plan': {
    'name': 'Block',
    'numWeeks': 2,
    'days': [
      {
        'dayIdx': 0,
        'label': 'Push',
        'exercises': [
          {
            'name': 'Dips',
            'muscleGroup': 'chest',
            'weekTargets': [
              {
                'weekIdx': 0,
                'reps': [8],
                'rir': [2],
              },
            ],
          },
        ],
      },
    ],
  },
};

List<int> bytesOf(Object? json) => utf8.encode(jsonEncode(json));

List<int> broken(void Function(Map<String, dynamic> plan) change) {
  final file = validFile();
  change(file['plan'] as Map<String, dynamic>);
  return bytesOf(file);
}

Map<String, dynamic> firstDay(Map<String, dynamic> plan) =>
    (plan['days'] as List).first as Map<String, dynamic>;

Map<String, dynamic> firstExercise(Map<String, dynamic> plan) =>
    (firstDay(plan)['exercises'] as List).first as Map<String, dynamic>;

Map<String, dynamic> firstTarget(Map<String, dynamic> plan) =>
    (firstExercise(plan)['weekTargets'] as List).first as Map<String, dynamic>;

void main() {
  test(
    'a shared copy keeps week changes, slots, rest days and deloads',
    () async {
      final sender = await library();
      final original = await sender.importMesoFromPlan(variedPlan());
      final data = await shared(sender, original.id);
      final file = encodePlanFile(data);

      final recipient = await library();
      final copy = await recipient.importMesoFromPlan(decodePlanFile(file));
      expect(copy.deloadWeeks, '2');
      expect((await shared(recipient, copy.id)).toJson(), data.toJson());

      final monday = data.days.first;
      expect(monday.exercises.map((e) => e.slot), [0, 1]);
      expect(monday.exercisesForWeek(1).single.name, 'Pull-ups');
      expect(monday.exercisesForWeek(2), isEmpty);
      expect(monday.exercisesForWeek(-1).single.targetForWeek(-1).reps, [6, 6]);
      expect(data.days[1].label, 'Mobility');
      expect(data.days.last.exercises.single.targetForWeek(0).reps, [20, 20]);
      final slots = await recipient.getWeekTargets(copy.id, 0);
      expect(
        slots.values.map((t) => t.reps.first),
        unorderedEquals([5, 12, 20]),
      );
    },
  );

  test('week changes and slots survive the sync command', () async {
    final db = await library();
    final direct = await db.importMesoFromPlan(variedPlan());
    final sent = await executeCommand(db, 'importMesoFromPlan', {
      'data': jsonDecode(jsonEncode(variedPlan().toJson())),
    });
    expect(
      (await shared(db, sent['id'] as String)).toJson(),
      (await shared(db, direct.id)).toJson(),
    );
  });

  Future<void> expectSwapToExtendInCopy({
    required int swappedWeek,
    required List<String> extended,
  }) async {
    final db = await library();
    final original = await db.importMesoFromPlan(
      MesoImportData(
        name: 'Block',
        numWeeks: 4,
        days: [
          ImportDay(dayIdx: 0, label: 'Push', exercises: [exercise('Dips', 8)]),
        ],
      ),
    );
    Future<String> slotIn(String mesoId, int week) async =>
        (await db.getDayOverride(mesoId, week, 0))!.exerciseIdsCsv;
    Future<String> newSlot(String mesoId, String name) async {
      final added = await db.findOrCreateExerciseByName(name, 'chest');
      return (await db.createExerciseSlot(mesoId, added.id)).id;
    }

    final dips = await slotIn(original.id, 0);
    final pushUp = await newSlot(original.id, 'Push-up');
    await db.setDayOverride(
      original.id,
      swappedWeek,
      0,
      [pushUp],
      swappedOut: dips,
      swappedIn: pushUp,
    );
    final copy = await db.importMesoFromPlan(
      decodePlanFile(
        encodePlanFile(await shared(db, original.id)),
      ).asPrescribedEachWeek(),
    );

    for (final mesoId in [original.id, copy.id]) {
      await db.replaceSlotForward(
        mesoId: mesoId,
        fromWeekIdx: swappedWeek,
        numWeeks: 4,
        dayIdx: 0,
        oldSlotId: await slotIn(mesoId, swappedWeek),
        newSlotId: await newSlot(mesoId, 'Bench'),
      );
      final day = (await shared(db, mesoId)).days.single;
      expect([
        for (var week = 0; week < 4; week++)
          day.exercisesForWeek(week).single.name,
      ], extended);
    }
  }

  test('a swap for one session can be extended in a shared copy', () async {
    await expectSwapToExtendInCopy(
      swappedWeek: 1,
      extended: ['Dips', 'Bench', 'Bench', 'Bench'],
    );
  });

  test('a swap in the first week can be extended in a shared copy', () async {
    await expectSwapToExtendInCopy(
      swappedWeek: 0,
      extended: ['Bench', 'Bench', 'Bench', 'Bench'],
    );
  });

  test('a swap record without its exercise in the plan is ignored', () async {
    final data = decodePlanFile(
      broken((plan) => firstExercise(plan)['standsInFor'] = {'name': 'Bench'}),
    );
    final db = await library();
    await db.importMesoFromPlan(data);
    expect(
      (await db.select(db.settings).get()).where(
        (row) => row.key.startsWith('swapped_slot:'),
      ),
      isEmpty,
    );
  });

  test('every starter plan survives a round trip', () async {
    final db = await library();
    for (final plan in starterPlans) {
      final meso = await db.importMesoFromPlan(plan.build());
      final data = await shared(db, meso.id);
      final copy = await db.importMesoFromPlan(
        decodePlanFile(encodePlanFile(data)),
      );
      expect((await shared(db, copy.id)).toJson(), data.toJson());
    }
  });

  test('a week added without a schedule stays empty in the copy', () async {
    final db = await library();
    final meso = await db.importMesoFromPlan(variedPlan());
    await db.setMesoNumWeeks(meso.id, 4);
    final emptied = (await shared(db, meso.id)).days.last.dayIdx;
    await db.setDayOverride(meso.id, 3, emptied, []);
    final data = await shared(db, meso.id);
    expect(data.days.last.exercisesForWeek(3), isEmpty);
    expect(data.days.first.exercisesForWeek(3).single.name, 'Dips');
    decodePlanFile(encodePlanFile(data));
  });

  test('a copy keeps zero-set weeks and spells out missing targets', () async {
    final db = await library();
    final meso = await db.importMesoFromPlan(variedPlan());
    final targets = await db.getWeekTargets(meso.id, 0);
    final [first, second, ...] = targets.keys.toList();
    await db.upsertWeekTarget(
      mesoId: meso.id,
      weekIdx: 0,
      slotId: first,
      reps: [],
      rir: [],
    );
    await (db.delete(
      db.weekTargets,
    )..where((t) => t.slotId.equals(second) & t.weekIdx.equals(0))).go();
    final copy = await db.importMesoFromPlan(
      decodePlanFile(encodePlanFile(await shared(db, meso.id))),
    );
    final copied = await db.getWeekTargets(copy.id, 0);
    expect(copied, hasLength(targets.length));
    expect(
      copied.values.map((t) => t.reps.join(',')),
      containsAll(['', '10,10,10']),
    );
  });

  test('the file holds no history, settings, dates or identifiers', () async {
    final db = await library();
    final meso = await db.importMesoFromPlan(variedPlan());
    final startedAt = DateTime.utc(1999, 3, 7, 4, 5, 6);
    await (db.update(db.mesocycles)..where((t) => t.id.equals(meso.id))).write(
      MesocyclesCompanion(startDate: Value(startedAt)),
    );
    final session = await db.getOrCreateSessionLog(
      meso.id,
      0,
      0,
      startedAt: startedAt,
    );
    final slot = (await db.getWeekTargets(meso.id, 0)).keys.first;
    final dips = (await db.allExercises()).firstWhere((e) => e.name == 'Dips');
    await db.upsertSetEntry(
      sessionId: session.id,
      exerciseId: dips.id,
      slotId: slot,
      setIndex: 0,
      weight: 137.25,
      reps: 731,
      rir: 9,
      done: true,
      loggedAt: startedAt,
    );
    await db.setSetting('private_note', 'sore left elbow');

    final text = utf8.decode(encodePlanFile(await shared(db, meso.id)));
    for (final secret in [
      meso.id,
      session.id,
      slot,
      dips.id,
      '1999',
      '137.25',
      '731',
      'sore left elbow',
      'private_note',
      'startDate',
      'weight',
      'done',
    ]) {
      expect(text, isNot(contains(secret)), reason: secret);
    }
    expect((jsonDecode(text) as Map).keys, ['format', 'version', 'plan']);
  });

  test('editing a copy leaves the original unchanged', () async {
    final db = await library();
    final original = await db.importMesoFromPlan(variedPlan());
    final before = (await shared(db, original.id)).toJson();
    final copy = await db.importMesoFromPlan(
      decodePlanFile(encodePlanFile(await shared(db, original.id))),
    );
    for (final slot in (await db.getWeekTargets(copy.id, 0)).keys) {
      await db.upsertWeekTarget(
        mesoId: copy.id,
        weekIdx: 0,
        slotId: slot,
        reps: [1],
        rir: [0],
      );
    }
    await db.renameMeso(copy.id, 'Changed');
    await db.clearDay(copy.id, 0);
    expect((await shared(db, original.id)).toJson(), before);
  });

  test('two library exercises with one name are reported', () async {
    final db = await library();
    final meso = await db.importMesoFromPlan(variedPlan());
    await db
        .into(db.exercises)
        .insert(
          ExercisesCompanion.insert(id: 'other', name: 'Dips', group: 'chest'),
        );
    final slot = await db.createExerciseSlot(meso.id, 'other');
    await db.setDayOverride(meso.id, 0, 4, [slot.id]);
    final export = await db.exportMesoForSharing(meso.id);
    expect(export.notes.single, contains('Dips'));
    await db.importMesoFromPlan(export.data);
  });

  test('old plan data without slots or week changes still imports', () async {
    final data = MesoImportData.fromJson(
      validFile()['plan'] as Map<String, dynamic>,
    );
    expect(data.days.single.changedWeeks, isEmpty);
    expect(data.days.single.exercises.single.slot, 0);
    final json = data.toJson();
    expect((json['days'] as List).single, isNot(contains('changedWeeks')));
  });

  test('unknown fields are ignored and control characters removed', () {
    final data = decodePlanFile(
      broken((plan) {
        plan['name'] = ' My\u0000 block\n\u202E ';
        plan['startDate'] = '2020-01-01';
        firstDay(plan)['notes'] = 'secret';
      }),
    );
    expect(data.name, 'My block');
    expect(jsonEncode(data.toJson()), isNot(contains('secret')));
  });

  test('a block that cannot be shared is refused when encoding', () {
    final plan = variedPlan()..name = 'n' * 200;
    expect(() => encodePlanFile(plan), throwsA(isA<PlanFileException>()));
  });

  final invalid = <String, List<int>>{
    'oversized': List.filled(planFileMaxBytes + 1, 32),
    'not UTF-8': [0xff, 0xfe, 0x00],
    'not JSON': utf8.encode('{"format":'),
    'deeply nested': utf8.encode('[' * 100000),
    'not an object': bytesOf([1, 2]),
    'another format': bytesOf({...validFile(), 'format': 'other'}),
    'missing version': bytesOf({...validFile()}..remove('version')),
    'newer version': bytesOf({...validFile(), 'version': 3}),
    'missing plan': bytesOf({...validFile()}..remove('plan')),
    'no name': broken((p) => p['name'] = '  '),
    'long name': broken((p) => p['name'] = 'x' * 121),
    'zero weeks': broken((p) => p['numWeeks'] = 0),
    'too many weeks': broken((p) => p['numWeeks'] = 53),
    'fractional weeks': broken((p) => p['numWeeks'] = 2.5),
    'deload out of range': broken((p) => p['deloadWeeks'] = [2]),
    'no days': broken((p) => p['days'] = []),
    'bad day': broken((p) => firstDay(p)['dayIdx'] = 7),
    'repeated day': broken((p) => p['days'] = [firstDay(p), firstDay(p)]),
    'long label': broken((p) => firstDay(p)['label'] = 'x' * 121),
    'day not an object': broken((p) => p['days'] = ['monday']),
    'no exercises': broken((p) => firstDay(p)['exercises'] = []),
    'too many exercises': broken(
      (p) => firstDay(p)['exercises'] = List.filled(31, firstExercise(p)),
    ),
    'unnamed exercise': broken((p) => firstExercise(p)['name'] = '\u0001'),
    'bad group': broken((p) => firstExercise(p)['muscleGroup'] = 4),
    'bad swap record': broken((p) => firstExercise(p)['standsInFor'] = 'Dips'),
    'bad slot': broken((p) => firstExercise(p)['slot'] = -1),
    'no targets': broken((p) => firstExercise(p)['weekTargets'] = []),
    'repeated target week': broken(
      (p) => firstExercise(p)['weekTargets'] = [firstTarget(p), firstTarget(p)],
    ),
    'target week out of range': broken((p) => firstTarget(p)['weekIdx'] = 2),
    'zero reps': broken((p) => firstTarget(p)['reps'] = [0]),
    'huge reps': broken((p) => firstTarget(p)['reps'] = [1000]),
    'high RIR': broken((p) => firstTarget(p)['rir'] = [11]),
    'unequal lengths': broken((p) => firstTarget(p)['rir'] = [2, 2]),
    'too many sets': broken((p) {
      firstTarget(p)['reps'] = List.filled(31, 8);
      firstTarget(p)['rir'] = List.filled(31, 2);
    }),
    'repeated changed week': broken(
      (p) => firstDay(p)['changedWeeks'] = [
        {'weekIdx': 1, 'exercises': []},
        {'weekIdx': 1, 'exercises': []},
      ],
    ),
    'changed week out of range': broken(
      (p) => firstDay(p)['changedWeeks'] = [
        {'weekIdx': 5, 'exercises': []},
      ],
    ),
  };

  for (final MapEntry(:key, :value) in invalid.entries) {
    test('rejects a file that is $key', () {
      expect(
        () => decodePlanFile(value),
        throwsA(
          isA<PlanFileException>().having(
            (e) => e.message,
            'message',
            isNotEmpty,
          ),
        ),
      );
    });
  }

  test('explains that a newer file needs an update', () {
    expect(
      () => decodePlanFile(invalid['newer version']!),
      throwsA(
        isA<PlanFileException>().having(
          (e) => e.message,
          'message',
          contains('newer version'),
        ),
      ),
    );
  });
}
