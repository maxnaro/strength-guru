import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/providers.dart';

void main() {
  test(
    'suggestions match the exercise and set, excluding the current session',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final container = ProviderContainer(
        overrides: [dbProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);
      await db
          .into(db.mesocycles)
          .insert(
            MesocyclesCompanion.insert(
              id: 'plan',
              name: 'Plan',
              startDate: DateTime.utc(2026),
            ),
          );
      for (final ex in ['press', 'row']) {
        await db
            .into(db.exercises)
            .insert(ExercisesCompanion.insert(id: ex, name: ex, group: 'back'));
        await db
            .into(db.exerciseSlots)
            .insert(
              ExerciseSlotsCompanion.insert(
                id: ex,
                exerciseId: ex,
                mesocycleId: 'plan',
              ),
            );
      }
      final old = await db.getOrCreateSessionLog('plan', 0, 0);
      final last = await db.getOrCreateSessionLog('plan', 1, 0);
      final current = await db.getOrCreateSessionLog('plan', 2, 0);
      var minute = 0;
      Future<void> record(
        SessionLog session,
        int index,
        int reps, {
        String exercise = 'press',
        double? weight,
        bool done = true,
      }) => db.upsertSetEntry(
        sessionId: session.id,
        exerciseId: exercise,
        slotId: exercise,
        setIndex: index,
        weight: weight,
        reps: reps,
        rir: index + 1,
        done: done,
        loggedAt: DateTime.utc(2026, 1, 1, 0, minute++),
      );

      await record(old, 1, 8);
      await record(last, 0, 6, weight: 75);
      await record(last, 1, 11);
      await record(last, 2, 12, done: false);
      await record(last, 1, 15, exercise: 'row');
      await record(current, 1, 9);

      Future<SetEntry?> suggestion(int index) {
        final provider = suggestedSetProvider(
          PrevSetKey('press', index, current.id),
        );
        // Keep the stream active just as a mounted set row would.
        final subscription = container.listen(provider, (_, _) {});
        addTearDown(subscription.close);
        return container.read(provider.future);
      }

      final first = await suggestion(0);
      final second = await suggestion(1);
      expect((first?.weight, first?.reps, first?.rir), (75, 6, 1));
      expect((second?.weight, second?.reps, second?.rir), (null, 11, 2));
      expect(await suggestion(2), isNull);
      expect(
        await db.previousSetEntry(
          exerciseId: 'press',
          setIndex: 1,
          excludingSessionId: current.id,
        ),
        second,
      );
    },
  );
}
