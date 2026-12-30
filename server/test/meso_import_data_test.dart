import 'package:test/test.dart';
import 'package:strength_guru_core/models/meso_import_data.dart';

void main() {
  test('server result preserves skipped-day warnings for import review', () {
    final data = MesoImportData.fromJson({
      'name': 'Partial import',
      'numWeeks': 4,
      'days': [],
      'skippedDayLabels': ['Lower B'],
    });
    expect(data.skippedDayLabels, ['Lower B']);
  });
  group('ImportWeekTarget round-trip', () {
    test('toJson → fromJson preserves values', () {
      const original = ImportWeekTarget(
        weekIdx: 1,
        reps: [8, 8, 8],
        rir: [2, 2, 2],
      );
      final json = original.toJson();
      final restored = ImportWeekTarget.fromJson(json);
      expect(restored.weekIdx, original.weekIdx);
      expect(restored.reps, original.reps);
      expect(restored.rir, original.rir);
    });
  });

  group('ImportExercise round-trip', () {
    test('toJson → fromJson preserves values', () {
      final original = ImportExercise(
        name: 'Bench Press',
        muscleGroup: 'chest',
        weekTargets: [
          const ImportWeekTarget(weekIdx: 0, reps: [8, 8], rir: [2, 2]),
          const ImportWeekTarget(weekIdx: 1, reps: [8, 8], rir: [1, 1]),
        ],
      );
      final json = original.toJson();
      final restored = ImportExercise.fromJson(json);
      expect(restored.name, original.name);
      expect(restored.muscleGroup, original.muscleGroup);
      expect(restored.weekTargets.length, 2);
      expect(restored.weekTargets[1].rir, [1, 1]);
    });
  });

  group('ImportDay round-trip', () {
    test('toJson → fromJson preserves values', () {
      final original = ImportDay(
        dayIdx: 0,
        label: 'DAY 1',
        exercises: [
          ImportExercise(
            name: 'Squat',
            muscleGroup: 'legs',
            weekTargets: [
              const ImportWeekTarget(
                weekIdx: 0,
                reps: [5, 5, 5, 5],
                rir: [2, 2, 2, 2],
              ),
            ],
          ),
        ],
      );
      final json = original.toJson();
      final restored = ImportDay.fromJson(json);
      expect(restored.dayIdx, 0);
      expect(restored.label, 'DAY 1');
      expect(restored.exercises.first.name, 'Squat');
    });
  });

  group('MesoImportData round-trip', () {
    test('toJson → fromJson preserves full structure', () {
      final original = MesoImportData(
        name: 'Test Block',
        numWeeks: 3,
        days: [
          ImportDay(
            dayIdx: 0,
            label: 'DAY 1',
            exercises: [
              ImportExercise(
                name: 'Bench Press',
                muscleGroup: 'chest',
                weekTargets: [
                  const ImportWeekTarget(
                    weekIdx: 0,
                    reps: [8, 8, 8],
                    rir: [2, 2, 2],
                  ),
                  const ImportWeekTarget(
                    weekIdx: 1,
                    reps: [8, 8, 8],
                    rir: [1, 1, 1],
                  ),
                  const ImportWeekTarget(
                    weekIdx: 2,
                    reps: [8, 8, 8],
                    rir: [1, 1, 1],
                  ),
                ],
              ),
            ],
          ),
          ImportDay(dayIdx: 1, label: 'REST DAY', exercises: []),
        ],
      );

      final json = original.toJson();
      final restored = MesoImportData.fromJson(json);

      expect(restored.name, 'Test Block');
      expect(restored.numWeeks, 3);
      expect(restored.days.length, 2);
      expect(restored.days[0].exercises.length, 1);
      expect(restored.days[0].exercises[0].weekTargets.length, 3);
      expect(restored.days[0].exercises[0].weekTargets[1].rir, [1, 1, 1]);
      expect(restored.days[1].label, 'REST DAY');
      expect(restored.days[1].exercises, isEmpty);
    });
  });

  test('week positions follow a session moved to another day', () {
    ImportDay day(int dayIdx, List<String> names, {bool reversed = false}) =>
        ImportDay(
          dayIdx: dayIdx,
          label: 'Day',
          exercises: [
            for (final (index, name) in names.indexed)
              ImportExercise(
                name: name,
                muscleGroup: 'chest',
                weekTargets: [
                  ImportWeekTarget(
                    weekIdx: 0,
                    reps: [8],
                    rir: [2],
                    position: reversed ? names.length - index : null,
                  ),
                ],
              ),
          ],
        );
    MesoImportData plan(List<ImportDay> days) =>
        MesoImportData(name: 'Block', numWeeks: 1, days: days);
    final revised = plan([
      day(0, ['Row', 'Curl']),
      day(1, ['Dips', 'Bench']),
    ])..keepWeekPositionsOf(
      plan([
        day(0, ['Dips', 'Bench'], reversed: true),
        day(1, ['Row', 'Curl']),
      ]),
      (name) => name,
    );
    expect(
      [
        for (final day in revised.asPrescribedEachWeek().days)
          [for (final exercise in day.exercisesForWeek(0)) exercise.name],
      ],
      [
        ['Row', 'Curl'],
        ['Bench', 'Dips'],
      ],
    );
  });
}
