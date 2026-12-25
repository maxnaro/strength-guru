import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../db/default_exercises.dart';
import '../db/queries.dart';
import '../providers.dart';

typedef RestSettings = ({
  bool enabled,
  int compoundSeconds,
  int accessorySeconds,
  bool sound,
});

const restTimerKey = 'rest_timer';
const restSoundKey = 'rest_sound';
const restCompoundSecondsKey = 'rest_compound_seconds';
const restAccessorySecondsKey = 'rest_accessory_seconds';

const minRestSeconds = 15;
const maxRestSeconds = 600;
const restStepSeconds = 15;

const _defaultCompoundSeconds = 180;
const _defaultAccessorySeconds = 90;

String exerciseKindKey(String exerciseId) => 'exercise_kind:$exerciseId';

RestSettings readRestSettings(Map<String, String> stored) => (
  enabled: stored[restTimerKey] != 'off',
  compoundSeconds: _readSeconds(
    stored[restCompoundSecondsKey],
    _defaultCompoundSeconds,
  ),
  accessorySeconds: _readSeconds(
    stored[restAccessorySecondsKey],
    _defaultAccessorySeconds,
  ),
  sound: stored[restSoundKey] == 'on',
);

int _readSeconds(String? stored, int fallback) {
  final seconds = int.tryParse(stored ?? '');
  final valid =
      seconds != null &&
      seconds >= minRestSeconds &&
      seconds <= maxRestSeconds &&
      seconds % restStepSeconds == 0;
  return valid ? seconds : fallback;
}

final restSettingsProvider = StreamProvider<RestSettings>((ref) {
  final db = ref.watch(dbProvider);
  const keys = [
    restTimerKey,
    restSoundKey,
    restCompoundSecondsKey,
    restAccessorySecondsKey,
  ];
  return (db.select(
    db.settings,
  )..where((row) => row.key.isIn(keys))).watch().map(
    (rows) => readRestSettings({for (final row in rows) row.key: row.value}),
  );
});

final exerciseKindProvider = StreamProvider.family<ExerciseKind, Exercise>((
  ref,
  exercise,
) {
  final db = ref.watch(dbProvider);
  return (db.select(db.settings)
        ..where((row) => row.key.equals(exerciseKindKey(exercise.id))))
      .watchSingleOrNull()
      .map(
        (row) =>
            ExerciseKind.values.asNameMap()[row?.value] ??
            defaultExerciseKind(exercise.name),
      );
});

Future<void> setExerciseKind(
  AppDatabase db,
  Exercise exercise,
  ExerciseKind kind,
) => db.setSetting(exerciseKindKey(exercise.id), kind.name);

int restSecondsFor(RestSettings settings, ExerciseKind kind) => switch (kind) {
  ExerciseKind.compound => settings.compoundSeconds,
  ExerciseKind.accessory => settings.accessorySeconds,
};

String formatRest(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
