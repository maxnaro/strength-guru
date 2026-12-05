import 'dart:async';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:test/test.dart';

import 'package:strength_guru_core/db/database.dart';
import 'package:strength_guru_core/db/queries.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db
        .into(db.mesocycles)
        .insert(
          MesocyclesCompanion.insert(
            id: 'm1',
            name: 'Test',
            startDate: DateTime.utc(2025, 1, 1),
            numWeeks: const Value(2),
          ),
        );
    await db.batch((batch) {
      batch.insertAll(db.exercises, [
        ExercisesCompanion.insert(id: 'chest', name: 'Bench', group: 'chest'),
        ExercisesCompanion.insert(id: 'back', name: 'Row', group: 'back'),
      ]);
      batch.insert(
        db.mesocycles,
        MesocyclesCompanion.insert(
          id: 'm2',
          name: 'Second mesocycle',
          startDate: DateTime.utc(2025, 2, 1),
        ),
      );
      batch.insertAll(db.exerciseSlots, [
        ExerciseSlotsCompanion.insert(
          id: 'sChest',
          mesocycleId: 'm1',
          exerciseId: 'chest',
        ),
        ExerciseSlotsCompanion.insert(
          id: 'sBack',
          mesocycleId: 'm1',
          exerciseId: 'back',
        ),
        ExerciseSlotsCompanion.insert(
          id: 'otherBack',
          mesocycleId: 'm2',
          exerciseId: 'back',
        ),
      ]);
      batch.insertAll(db.dayOverrides, [
        DayOverridesCompanion.insert(
          mesocycleId: 'm1',
          weekIdx: -1,
          dayIdx: 0,
          exerciseIdsCsv: 'sChest',
        ),
        DayOverridesCompanion.insert(
          mesocycleId: 'm1',
          weekIdx: 0,
          dayIdx: 0,
          exerciseIdsCsv: '',
        ),
        DayOverridesCompanion.insert(
          mesocycleId: 'm1',
          weekIdx: 1,
          dayIdx: 0,
          exerciseIdsCsv: 'sBack',
        ),
        DayOverridesCompanion.insert(
          mesocycleId: 'm1',
          weekIdx: -1,
          dayIdx: 1,
          exerciseIdsCsv: 'sChest',
        ),
        DayOverridesCompanion.insert(
          mesocycleId: 'm1',
          weekIdx: 0,
          dayIdx: 1,
          exerciseIdsCsv: 'missing',
        ),
        DayOverridesCompanion.insert(
          mesocycleId: 'm1',
          weekIdx: 1,
          dayIdx: 3,
          exerciseIdsCsv: 'otherBack,,missing,sChest,sBack,',
        ),
      ]);
    });
  });

  tearDown(() => db.close());

  test(
    'calendar groups resolve recurring defaults, empty overrides, and missing exercises',
    () async {
      final result = await db.watchCalendarDayGroups('m1', 2).first;
      expect(result[(0, 0)], isEmpty); // explicit empty override wins
      expect(result[(1, 0)], ['back']); // week override wins over default
      expect(result[(0, 1)], isEmpty); // missing exercise is not a workout
      expect(result[(1, 2)], isEmpty); // no override means rest
    },
  );

  test(
    'calendar preserves group order across mesocycles and skips absent slots',
    () async {
      final result = await db.watchCalendarDayGroups('m1', 2).first;
      expect(result[(1, 3)], ['back', 'chest', 'back']);
    },
  );

  test('calendar source watcher reacts to override edits', () async {
    final iterator = StreamIterator(db.watchCalendarDayGroups('m1', 2));
    expect(await iterator.moveNext(), isTrue);
    expect(iterator.current[(1, 1)], ['chest']); // recurring fallback
    await db.setDayOverride('m1', 0, 2, ['sBack']);
    expect(await iterator.moveNext(), isTrue);
    expect(iterator.current[(0, 2)], ['back']);
    await (db.update(db.exercises)..where((e) => e.id.equals('back'))).write(
      const ExercisesCompanion(group: Value('legs')),
    );
    expect(await iterator.moveNext(), isTrue);
    expect(iterator.current[(0, 2)], ['legs']);
    await iterator.cancel();
  });
}
