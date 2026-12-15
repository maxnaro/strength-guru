import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/models/athlete_profile.dart';
import 'package:strength_guru/services/exercise_alternatives.dart';

const bench = Exercise(
  id: 'bench',
  name: 'Barbell Bench Press',
  group: 'chest',
);
const dumbbellBench = Exercise(
  id: 'db-bench',
  name: 'Dumbbell Bench Press',
  group: 'chest',
);
const inclineBench = Exercise(
  id: 'incline',
  name: 'Incline Barbell Bench Press',
  group: 'chest',
);
const pushUps = Exercise(id: 'push-ups', name: 'Push-ups', group: 'chest');
const dip = Exercise(id: 'dip', name: 'Dips (Chest-focused)', group: 'chest');
const cableFly = Exercise(id: 'fly', name: 'Cable Flyes', group: 'chest');
const shoulderPress = Exercise(
  id: 'ohp',
  name: 'Dumbbell Shoulder Press',
  group: 'shoulders',
);

void main() {
  test('prioritizes movement fit, followed by preference and history', () {
    final alternatives = rankExerciseAlternatives(
      current: bench,
      exercises: [bench, inclineBench, dumbbellBench, pushUps, cableFly],
      profile: const AthleteProfile(
        preferredExercises: 'Push-ups, Cable Flyes',
      ),
      history: {dumbbellBench.id: DateTime(2026), cableFly.id: DateTime(2025)},
    );

    expect(alternatives.map((item) => item.exercise), [
      pushUps,
      dumbbellBench,
      inclineBench,
    ]);
    expect(alternatives.first.reason, contains('Preferred exercise'));
    expect(alternatives[1].reason, contains('Previously logged'));
  });

  test('respects equipment, exclusions, movement limits and the session', () {
    final widePushUps = pushUps.copyWith(
      id: 'wide',
      name: 'Wide-grip Push-ups',
    );
    final alternatives = rankExerciseAlternatives(
      current: bench,
      exercises: [
        bench,
        inclineBench,
        dumbbellBench,
        pushUps,
        widePushUps,
        dip,
        cableFly,
        shoulderPress,
      ],
      profile: const AthleteProfile(
        equipment: 'Dumbbells, Bodyweight',
        excludedExercises: 'Wide-grip Push-ups',
        movementLimitations: 'Avoid dips',
      ),
      plannedIds: {pushUps.id},
    );

    expect(alternatives.map((item) => item.exercise), [dumbbellBench]);
    expect(alternatives.single.reason, contains('Available equipment'));
  });

  test('uses completed history to break ties between movement matches', () {
    final recent = pushUps.copyWith(id: 'recent', name: 'Wide-grip Push-ups');
    final alternatives = rankExerciseAlternatives(
      current: bench,
      exercises: [pushUps, recent],
      profile: const AthleteProfile(),
      history: {pushUps.id: DateTime(2025), recent.id: DateTime(2026)},
    );

    expect(alternatives.map((item) => item.exercise), [recent, pushUps]);
  });
}
