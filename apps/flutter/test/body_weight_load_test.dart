import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/services/body_weight.dart';
import 'package:strength_guru/services/body_weight_load.dart';
import 'package:strength_guru/services/set_guidance.dart';
import 'package:strength_guru_core/db/default_exercises.dart';
import 'package:strength_guru_core/db/plan.dart';

final now = DateTime(2026, 12, 22, 12);
final lastSession = DateTime(2026, 12, 15, 18);

BodyWeightMeasurement measured(
  int day,
  double value, [
  WeightUnit unit = WeightUnit.kg,
]) => BodyWeightMeasurement(
  date: DateTime(2026, 12, day),
  value: value,
  unit: unit,
);

SetEntry previousSet({double? weight, int reps = 8, int rir = 2}) => SetEntry(
  id: 'last',
  sessionId: 'previous',
  exerciseId: 'dips',
  setIndex: 0,
  weight: weight,
  reps: reps,
  rir: rir,
  loggedAt: lastSession,
  done: true,
);

BodyWeightEstimate? estimate(
  List<BodyWeightMeasurement> measurements, {
  double? weight = 20,
  int targetReps = 8,
  int targetRir = 2,
}) => estimateBodyWeightLoad(
  previous: previousSet(weight: weight),
  sessionDate: lastSession,
  measurements: measurements,
  targetReps: targetReps,
  targetRir: targetRir,
  now: now,
);

void main() {
  test('adds body weight before converting a weighted set', () {
    final result = estimate([measured(1, 80)], targetReps: 5);
    expect(result!.load, 27.5);
    expect(result.belowZero, isFalse);
  });

  test('estimates an unweighted set from body weight alone', () {
    expect(estimate([measured(1, 80)], weight: null, targetReps: 5)!.load, 7.5);
    expect(estimate([measured(1, 80)], weight: 0, targetReps: 5)!.load, 7.5);
    expect(estimate([measured(1, 80)], weight: null)!.load, 0);
    expect(estimate([measured(1, 80)], weight: null)!.belowZero, isFalse);
  });

  test('keeps the total load when body weight changes between sessions', () {
    final gained = estimate([measured(1, 80), measured(20, 85)])!;
    expect(gained.load, 15);
    expect(gained.previous.value, 80);
    expect(gained.current.value, 85);
    expect(estimate([measured(1, 80), measured(20, 75)])!.load, 25);
  });

  test('uses the session date and never a later or future measurement', () {
    expect(estimate([measured(15, 80), measured(16, 85)])!.load, 15);
    expect(estimate([measured(16, 85)]), isNull);
    expect(estimate(const []), isNull);
    expect(estimate([measured(1, 80), measured(30, 120)])!.load, 20);
  });

  test('converts pounds to kilograms', () {
    final result = estimate([
      measured(1, 176.37, WeightUnit.lb),
      measured(20, 187.39, WeightUnit.lb),
    ])!;
    expect(result.load, 15);
  });

  test('never suggests a negative load', () {
    final result = estimate([measured(1, 80), measured(20, 110)])!;
    expect(result.load, 0);
    expect(result.belowZero, isTrue);
  });

  test('leaves unusable sets to the existing estimate', () {
    expect(
      estimateBodyWeightLoad(
        previous: previousSet(weight: 20, reps: 0),
        sessionDate: lastSession,
        measurements: [measured(1, 80)],
        targetReps: 8,
        targetRir: 2,
        now: now,
      ),
      isNull,
    );
  });

  test('explains the body weight and measurement dates used', () {
    final used = estimate([measured(1, 80), measured(20, 110)]);
    String? explain({required bool deload}) => setGuidance(
      previous: previousSet(weight: 20),
      targetReps: 8,
      targetRir: 2,
      deload: deload,
      now: now,
      bodyWeight: used,
    );
    final text = explain(deload: false)!;
    expect(text, contains('80 kg measured on 2026-12-01'));
    expect(text, contains('110 kg measured on 2026-12-20'));
    expect(text, contains('bodyweight only'));
    expect(explain(deload: true), isNot(contains('measured on')));
    expect(
      suggestedSetLoad(
        previous: previousSet(weight: 20),
        targetReps: 8,
        targetRir: 2,
        deload: true,
        now: now,
        bodyWeight: used,
      ),
      20,
    );
  });

  test('supports only the listed full-body-weight library movements', () {
    final supported = {
      ...kAllDefaultExercises.map((exercise) => exercise.name),
      ...kExercises.map((exercise) => exercise.name),
    }.where(isFullBodyWeight).toSet();
    expect(supported, fullBodyWeightExercises);
    for (final name in [
      'Bench Dips',
      'Assisted Pull-ups',
      'Assisted Dips',
      'Scapular Pull-ups',
      'Push-ups',
      'Inverted Rows',
      'Lat Pulldowns',
      'My Pull-ups',
    ]) {
      expect(isFullBodyWeight(name), isFalse, reason: name);
    }
  });
}
