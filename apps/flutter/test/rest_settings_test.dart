import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/db/default_exercises.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/services/rest_settings.dart';

const _defaults = (
  enabled: true,
  compoundSeconds: 180,
  accessorySeconds: 90,
  sound: false,
);

void main() {
  test('nothing stored gives the defaults', () {
    expect(readRestSettings({}), _defaults);
  });

  test('a bad stored rest time falls back to the default', () {
    for (final bad in ['', 'abc', '0', '-15', '601', '615', '20']) {
      final settings = readRestSettings({
        'rest_compound_seconds': bad,
        'rest_accessory_seconds': bad,
      });
      expect(settings.compoundSeconds, 180, reason: bad);
      expect(settings.accessorySeconds, 90, reason: bad);
    }
  });

  test('stored rest settings are read', () {
    expect(
      readRestSettings({
        'rest_timer': 'off',
        'rest_sound': 'on',
        'rest_compound_seconds': '600',
        'rest_accessory_seconds': '15',
      }),
      (enabled: false, compoundSeconds: 600, accessorySeconds: 15, sound: true),
    );
  });

  test('rest times read as minutes and seconds', () {
    expect(formatRest(15), '0:15');
    expect(formatRest(90), '1:30');
    expect(formatRest(600), '10:00');
  });

  test('each exercise kind has its own rest time', () {
    expect(restSecondsFor(_defaults, ExerciseKind.compound), 180);
    expect(restSecondsFor(_defaults, ExerciseKind.accessory), 90);
  });

  group('stored', () {
    late AppDatabase db;
    late ProviderContainer container;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      container = ProviderContainer(
        overrides: [dbProvider.overrideWithValue(db)],
      );
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    const bench = Exercise(
      id: 'bench',
      name: 'Barbell Bench Press',
      group: 'chest',
    );
    const custom = Exercise(id: 'mine', name: 'My Press', group: 'chest');

    Future<ExerciseKind> kindOf(Exercise exercise) {
      final provider = exerciseKindProvider(exercise);
      container.listen(provider, (_, _) {});
      return container.read(provider.future);
    }

    test('rest settings follow the database', () async {
      await db.setSetting('rest_accessory_seconds', '105');
      container.listen(restSettingsProvider, (_, _) {});
      final settings = await container.read(restSettingsProvider.future);
      expect(settings.accessorySeconds, 105);
    });

    test('a built-in exercise uses its tag', () async {
      expect(await kindOf(bench), ExerciseKind.compound);
    });

    test('a renamed or custom exercise is an accessory', () async {
      expect(await kindOf(custom), ExerciseKind.accessory);
      expect(
        await kindOf(bench.copyWith(name: 'Paused Bench')),
        ExerciseKind.accessory,
      );
    });

    test('a stored kind wins over the built-in tag', () async {
      await setExerciseKind(db, bench, ExerciseKind.accessory);
      expect(await db.getSetting('exercise_kind:bench'), 'accessory');
      expect(await kindOf(bench), ExerciseKind.accessory);
    });

    test('an unknown stored kind falls back to the built-in tag', () async {
      await db.setSetting('exercise_kind:bench', 'isolation');
      expect(await kindOf(bench), ExerciseKind.compound);
    });
  });
}
