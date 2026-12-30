import 'dart:convert';
import 'dart:typed_data';

import '../models/meso_import_data.dart';
import 'supersets.dart';

const planFileMaxBytes = 256 * 1024;
const _format = 'strength-guru-plan';
const _version = 2;
const _versionWithoutSupersets = 1;
const _maxWeeks = 52;
const _maxExercises = 30;
const _maxSets = 30;
const _maxNameLength = 120;
const _maxGroupLength = 40;
const _maxSlot = 999;

final _controlCharacters = RegExp(
  r'[\x00-\x1F\x7F-\x9F\u200E\u200F\u2028-\u202E\u2066-\u2069\uFEFF]',
);

class PlanFileException implements Exception {
  const PlanFileException(this.message);

  final String message;

  @override
  String toString() => message;
}

Uint8List encodePlanFile(MesoImportData data) {
  final bytes = utf8.encode(
    jsonEncode({
      'format': _format,
      'version': data.days.any((day) => day.supersets.isNotEmpty)
          ? _version
          : _versionWithoutSupersets,
      'plan': _encodePlan(data),
    }),
  );
  decodePlanFile(bytes);
  return bytes;
}

Map<String, Object> _encodePlan(MesoImportData data) => {
  'name': data.name,
  'numWeeks': data.numWeeks,
  'deloadWeeks': data.deloadWeeks.toList()..sort(),
  'days': [
    for (final day in data.days)
      {
        'dayIdx': day.dayIdx,
        'label': day.label,
        'exercises': day.exercises.map(_encodeExercise).toList(),
        if (day.changedWeeks.isNotEmpty)
          'changedWeeks': [
            for (final MapEntry(:key, :value) in day.changedWeeks.entries)
              {
                'weekIdx': key,
                'exercises': value.map(_encodeExercise).toList(),
              },
          ],
        if (day.supersets.isNotEmpty) 'supersets': day.supersetsToJson(),
      },
  ],
};

Map<String, Object> _encodeExercise(ImportExercise exercise) => {
  'name': exercise.name,
  'muscleGroup': exercise.muscleGroup,
  if (exercise.slot != 0) 'slot': exercise.slot,
  if (exercise.standsInFor case final original?)
    'standsInFor': importSlotToJson(original),
  'weekTargets': [
    for (final target in exercise.weekTargets)
      {'weekIdx': target.weekIdx, 'reps': target.reps, 'rir': target.rir},
  ],
};

MesoImportData decodePlanFile(List<int> bytes) {
  _require(
    bytes.length <= planFileMaxBytes,
    'The file is larger than 256 KiB, so it was not read.',
  );
  final file = _object(_parse(bytes), 'The file');
  _require(file['format'] == _format, 'This is not a Strength Guru plan file.');
  final version = _integer(file['version'], 1, 1 << 30, 'The format version');
  _require(
    version <= _version,
    'This plan was made with a newer version of Strength Guru. '
    'Update the app to import it.',
  );
  return _decodePlan(_object(file['plan'], 'The plan'));
}

Object? _parse(List<int> bytes) {
  try {
    return jsonDecode(utf8.decode(bytes));
  } on FormatException {
    throw const PlanFileException('The file is damaged or is not JSON.');
  } on StackOverflowError {
    throw const PlanFileException('The file is damaged or is not JSON.');
  }
}

MesoImportData _decodePlan(Map<String, dynamic> plan) {
  final numWeeks = _integer(
    plan['numWeeks'],
    1,
    _maxWeeks,
    'The number of weeks',
  );
  final days = [
    for (final day in _list(plan['days'], 7, 'The list of days'))
      _decodeDay(_object(day, 'A day'), numWeeks),
  ];
  _requireUnique(days.map((day) => day.dayIdx), 'A day is listed twice.');
  _require(
    days.any((day) => day.everyExercise.isNotEmpty),
    'The plan has no exercises.',
  );
  return MesoImportData(
    name: _text(plan['name'], _maxNameLength, 'The plan name'),
    numWeeks: numWeeks,
    deloadWeeks: {
      for (final week in _list(
        plan['deloadWeeks'] ?? const [],
        _maxWeeks,
        'The list of deload weeks',
      ))
        _integer(week, 0, numWeeks - 1, 'A deload week'),
    },
    days: days,
  );
}

ImportDay _decodeDay(Map<String, dynamic> day, int numWeeks) {
  final changedWeeks = [
    for (final week in _list(
      day['changedWeeks'] ?? const [],
      _maxWeeks + 1,
      'The list of changed weeks',
    ))
      _object(week, 'A changed week'),
  ];
  final weekIdxs = [
    for (final week in changedWeeks)
      _integer(week['weekIdx'], -1, numWeeks - 1, 'A changed week'),
  ];
  _requireUnique(weekIdxs, 'A changed week is listed twice.');
  final decoded = ImportDay(
    dayIdx: _integer(day['dayIdx'], 0, 6, 'A weekday'),
    label: _text(
      day['label'] ?? '',
      _maxNameLength,
      'A day label',
      allowEmpty: true,
    ),
    exercises: _decodeExercises(day['exercises'], numWeeks),
    changedWeeks: {
      for (var i = 0; i < changedWeeks.length; i++)
        weekIdxs[i]: _decodeExercises(changedWeeks[i]['exercises'], numWeeks),
    },
    supersets: [
      for (final group in _list(
        day['supersets'] ?? const [],
        maxSupersetExercises,
        'The list of supersets',
      ))
        _decodeSuperset(group),
    ],
  );
  _requireValidSupersets(decoded);
  return decoded;
}

List<ImportSlot> _decodeSuperset(Object? group) => [
  for (final member in _list(group, maxSupersetExercises, 'A superset'))
    _decodeSlot(_object(member, 'A superset exercise')),
];

ImportSlot _decodeSlot(Map<String, dynamic> member) => (
  name: _text(member['name'], _maxNameLength, 'An exercise name'),
  slot: _integer(member['slot'] ?? 0, 0, _maxSlot, 'An exercise slot'),
);

void _requireValidSupersets(ImportDay day) {
  final scheduled = {
    for (final exercise in day.everyExercise)
      (name: exercise.name, slot: exercise.slot),
  };
  final members = day.supersets.expand((group) => group).toList();
  _require(
    day.supersets.every((group) => group.length > 1),
    'A superset needs at least two exercises.',
  );
  _requireUnique(members, 'An exercise is in more than one superset.');
  _require(
    members.length <= maxSupersetExercises && members.every(scheduled.contains),
    'A superset has an exercise that is not in its day.',
  );
}

List<ImportExercise> _decodeExercises(Object? exercises, int numWeeks) => [
  for (final exercise in _list(exercises, _maxExercises, 'A list of exercises'))
    _decodeExercise(_object(exercise, 'An exercise'), numWeeks),
];

ImportExercise _decodeExercise(Map<String, dynamic> exercise, int numWeeks) {
  final targets = [
    for (final target in _list(
      exercise['weekTargets'],
      _maxWeeks + 1,
      'A list of weekly targets',
    ))
      _decodeTarget(_object(target, 'A weekly target'), numWeeks),
  ];
  _require(targets.isNotEmpty, 'An exercise has no weekly targets.');
  _requireUnique(
    targets.map((target) => target.weekIdx),
    'A weekly target is listed twice.',
  );
  return ImportExercise(
    name: _text(exercise['name'], _maxNameLength, 'An exercise name'),
    muscleGroup: _text(
      exercise['muscleGroup'],
      _maxGroupLength,
      'A muscle group',
    ),
    slot: _integer(exercise['slot'] ?? 0, 0, _maxSlot, 'An exercise slot'),
    standsInFor: exercise['standsInFor'] == null
        ? null
        : _decodeSlot(_object(exercise['standsInFor'], 'A swapped exercise')),
    weekTargets: targets,
  );
}

ImportWeekTarget _decodeTarget(Map<String, dynamic> target, int numWeeks) {
  final reps = [
    for (final value in _list(target['reps'], _maxSets, 'A list of reps'))
      _integer(value, 1, 999, 'A rep target'),
  ];
  final rir = [
    for (final value in _list(target['rir'], _maxSets, 'A list of RIR'))
      _integer(value, 0, 10, 'An RIR target'),
  ];
  _require(reps.length == rir.length, 'Reps and RIR have different lengths.');
  return ImportWeekTarget(
    weekIdx: _integer(target['weekIdx'], -1, numWeeks - 1, 'A target week'),
    reps: reps,
    rir: rir,
  );
}

void _require(bool condition, String message) {
  if (!condition) throw PlanFileException(message);
}

void _requireUnique(Iterable<Object> values, String message) =>
    _require(values.toSet().length == values.length, message);

Map<String, dynamic> _object(Object? value, String what) {
  if (value is Map<String, dynamic>) return value;
  throw PlanFileException('$what is missing or has the wrong type.');
}

List<dynamic> _list(Object? value, int maxLength, String what) {
  if (value is! List) {
    throw PlanFileException('$what is missing or has the wrong type.');
  }
  _require(value.length <= maxLength, '$what is too long.');
  return value;
}

int _integer(Object? value, int min, int max, String what) {
  if (value is int && value >= min && value <= max) return value;
  throw PlanFileException('$what must be a whole number from $min to $max.');
}

String _text(
  Object? value,
  int maxLength,
  String what, {
  bool allowEmpty = false,
}) {
  if (value is! String) {
    throw PlanFileException('$what is missing or has the wrong type.');
  }
  final text = value.replaceAll(_controlCharacters, '').trim();
  _require(allowEmpty || text.isNotEmpty, '$what is empty.');
  _require(
    text.runes.length <= maxLength,
    '$what is longer than $maxLength characters.',
  );
  return text;
}
