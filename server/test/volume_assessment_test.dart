import 'package:strength_guru_core/models/meso_import_data.dart';
import 'package:strength_guru_core/services/volume_validator.dart';
import 'package:test/test.dart';

void main() {
  final block = MesoImportData.fromJson({
    'numWeeks': 2,
    'days': [
      {
        'exercises': [
          {'group': 'chest', 'sets': 8},
          {'group': 'back', 'sets': 30},
          {'group': 'quads', 'sets': 5},
        ],
      },
    ],
  });

  test('counts weekly groups once and uses the selected experience', () {
    final beginner = VolumeValidator.assess(
      block,
      experienceLevel: 'beginner',
      goal: 'mix',
    );
    expect(beginner.checked, 6);
    expect(beginner.inRange, 4);
    final regular = VolumeValidator.assess(
      block,
      experienceLevel: 'intermediate',
      goal: 'mix',
    );
    expect(regular.checked, 10);
    expect(regular.inRange, 2);
    expect(regular.advisories.any((a) => a.scope == 'balance'), isTrue);
  });

  test('empty plans have no applicable checks', () {
    final empty = VolumeValidator.assess(
      MesoImportData.fromJson({}),
      experienceLevel: 'beginner',
      goal: 'strength',
    );
    expect(empty.checked, 0);
    expect(empty.inRange, 0);
  });
}
