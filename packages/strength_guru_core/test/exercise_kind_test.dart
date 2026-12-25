import 'package:strength_guru_core/db/default_exercises.dart';
import 'package:strength_guru_core/db/plan.dart';
import 'package:test/test.dart';

void main() {
  test('names decide the default kind', () {
    expect(defaultExerciseKind('Back Squat'), ExerciseKind.compound);
    expect(defaultExerciseKind('  back squat '), ExerciseKind.compound);
    expect(
      defaultExerciseKind('Barbell Shoulder Press'),
      ExerciseKind.compound,
    );
    expect(defaultExerciseKind('Cable Lateral Raises'), ExerciseKind.accessory);
    expect(defaultExerciseKind('My own press'), ExerciseKind.accessory);
  });

  test('an exercise listed twice has one kind', () {
    final kinds = <String, Set<ExerciseKind>>{};
    for (final def in kAllDefaultExercises) {
      (kinds[def.name] ??= {}).add(def.kind);
    }
    for (final def in kExercises) {
      (kinds[def.name] ??= {}).add(def.kind);
    }
    expect(kinds.entries.where((entry) => entry.value.length > 1), isEmpty);
  });
}
