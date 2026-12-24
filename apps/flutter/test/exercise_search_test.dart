import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/services/exercise_search.dart';

void main() {
  const name = 'Barbell Shoulder Press';

  test('every word matches in any order and case', () {
    for (final search in ['press shoulder', '  SHOULDER   bar ', 'ess', '']) {
      expect(matchesExerciseSearch(name, search), isTrue, reason: search);
    }
  });

  test('a word missing from the name rejects it', () {
    expect(matchesExerciseSearch(name, 'press incline'), isFalse);
  });
}
