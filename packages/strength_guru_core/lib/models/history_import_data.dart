import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../theme/groups.dart';

enum HistorySource {
  hevy('Hevy'),
  strong('Strong');

  const HistorySource(this.label);
  final String label;
}

const historyMaxWeight = 2000;
const historyMaxReps = 999;
const historyMaxRir = 10;
const historyMaxWeek = 104;
const historyMaxOrdinal = 10000;

String historyId(List<Object> parts) => const Uuid().v5(
  '6ba7b811-9dad-11d1-80b4-00c04fd430c8',
  'strength-guru/history/${jsonEncode(parts)}',
);

String historyBlockId(HistorySource source, int year) =>
    historyId(['block', source.name, year]);

const _firstYear = 1970, _lastYear = 2100;

final _historyBlockIds = {
  for (final source in HistorySource.values)
    for (var year = _firstYear; year <= _lastYear; year++)
      historyBlockId(source, year),
};

bool isHistoryBlock(String mesoId) => _historyBlockIds.contains(mesoId);

const historyDatesMessage =
    'History blocks keep the dates of the imported workouts, so their weeks '
    'and days cannot be moved, added or removed.';

final _wallTime = RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d$');

bool _isWallTime(String start) =>
    _wallTime.hasMatch(start) &&
    DateTime.parse('${start}Z').toIso8601String().startsWith(start);

DateTime historyDate(String start) =>
    DateTime.parse('${start.substring(0, 10)}T00:00:00Z');

DateTime historyMonday(int year) {
  final newYear = DateTime.utc(year);
  return DateTime.utc(year, 1, 1 - (newYear.weekday - DateTime.monday));
}

int historyWeek(String start) =>
    historyDate(
      start,
    ).difference(historyMonday(historyDate(start).year)).inDays ~/
    7;

class HistoryExercise {
  const HistoryExercise({
    required this.title,
    required this.name,
    this.id,
    this.group = 'other',
  });

  final String title;
  final String name;
  final String? id;
  final String group;

  factory HistoryExercise.fromJson(Map<String, dynamic> json) =>
      HistoryExercise(
        title: json['title'] as String,
        name: json['name'] as String,
        id: json['id'] as String?,
        group: json['group'] as String,
      );

  Map<String, dynamic> toJson() => {
    'title': title,
    'name': name,
    if (id != null) 'id': id,
    'group': group,
  };
}

class HistorySet {
  const HistorySet({
    required this.exercise,
    required this.ordinal,
    required this.reps,
    this.weight,
    this.rir,
    this.sourceWeight,
    this.rpe,
    this.warmup = false,
    this.unit,
    this.writable = true,
  });

  final int exercise;
  final int ordinal;
  final int reps;
  final double? weight;
  final int? rir;

  /// The weight and RPE as exported, which recognise a set on a later import.
  final double? sourceWeight;
  final double? rpe;
  final bool warmup;

  /// The unit the export states for this set, or null when it states none.
  final String? unit;

  /// False for sets that only help to recognise earlier imports.
  final bool writable;

  factory HistorySet.fromJson(List<dynamic> json) => HistorySet(
    exercise: json[0] as int,
    ordinal: json[1] as int,
    weight: (json[2] as num?)?.toDouble(),
    reps: json[3] as int,
    rir: json[4] as int?,
    sourceWeight: (json[5] as num?)?.toDouble(),
    rpe: (json[6] as num?)?.toDouble(),
    warmup: json[7] as bool,
    unit: json[8] as String?,
    writable: json[9] as bool,
  );

  List<dynamic> toJson() => [
    exercise,
    ordinal,
    weight,
    reps,
    rir,
    sourceWeight,
    rpe,
    warmup,
    unit,
    writable,
  ];
}

class HistoryWorkout {
  const HistoryWorkout({
    required this.start,
    required this.at,
    required this.sets,
    this.unsure = const [],
  });

  /// Wall-clock time as written in the export, so identity is time zone free.
  final String start;
  final DateTime at;
  final List<HistorySet> sets;

  /// Exercises with rows that could not be read in this workout.
  final List<int> unsure;

  factory HistoryWorkout.fromJson(Map<String, dynamic> json) => HistoryWorkout(
    start: json['start'] as String,
    at: DateTime.parse(json['at'] as String),
    sets: [
      for (final set in json['sets'] as List)
        HistorySet.fromJson(set as List<dynamic>),
    ],
    unsure: (json['unsure'] as List).cast<int>().toList(),
  );

  Map<String, dynamic> toJson() => {
    'start': start,
    'at': at.toUtc().toIso8601String(),
    'sets': [for (final set in sets) set.toJson()],
    'unsure': unsure,
  };
}

/// A row of the export that was not written, as the export states it.
class HistoryNote {
  const HistoryNote({
    required this.start,
    required this.title,
    required this.reps,
    this.weight,
  });

  final String start;
  final String title;
  final int reps;
  final double? weight;

  factory HistoryNote.fromJson(Map<String, dynamic> json) => HistoryNote(
    start: json['start'] as String,
    title: json['title'] as String,
    reps: json['reps'] as int,
    weight: (json['weight'] as num?)?.toDouble(),
  );

  Map<String, dynamic> toJson() => {
    'start': start,
    'title': title,
    'reps': reps,
    'weight': weight,
  };
}

class HistoryImportResult {
  const HistoryImportResult({
    this.added = 0,
    this.differing = const [],
    this.held = const [],
  });

  final int added;

  /// Sets that differ from what was imported and were left alone.
  final List<HistoryNote> differing;

  /// Sets not imported because they may be changed versions of imported ones.
  final List<HistoryNote> held;

  HistoryImportResult operator +(HistoryImportResult other) =>
      HistoryImportResult(
        added: added + other.added,
        differing: [...differing, ...other.differing],
        held: [...held, ...other.held],
      );

  factory HistoryImportResult.fromJson(Map<String, dynamic> json) {
    List<HistoryNote> notes(String key) => [
      for (final note in json[key] as List)
        HistoryNote.fromJson(Map<String, dynamic>.from(note as Map)),
    ];
    return HistoryImportResult(
      added: json['added'] as int,
      differing: notes('differing'),
      held: notes('held'),
    );
  }

  Map<String, dynamic> toJson() => {
    'added': added,
    'differing': [for (final note in differing) note.toJson()],
    'held': [for (final note in held) note.toJson()],
  };
}

class HistoryImportData {
  const HistoryImportData({
    required this.source,
    required this.year,
    required this.startDate,
    required this.exercises,
    required this.workouts,
  });

  final HistorySource source;
  final int year;

  /// Local noon of the first Monday, so the date survives time zone changes.
  final DateTime startDate;
  final List<HistoryExercise> exercises;
  final List<HistoryWorkout> workouts;

  factory HistoryImportData.fromJson(Map<String, dynamic> json) {
    try {
      return HistoryImportData(
        source: HistorySource.values.byName(json['source'] as String),
        year: json['year'] as int,
        startDate: DateTime.parse(json['startDate'] as String),
        exercises: [
          for (final exercise in json['exercises'] as List)
            HistoryExercise.fromJson(
              Map<String, dynamic>.from(exercise as Map),
            ),
        ],
        workouts: [
          for (final workout in json['workouts'] as List)
            HistoryWorkout.fromJson(Map<String, dynamic>.from(workout as Map)),
        ],
      );
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('The history import is malformed.');
    }
  }

  Map<String, dynamic> toJson() => {
    'source': source.name,
    'year': year,
    'startDate': startDate.toUtc().toIso8601String(),
    'exercises': [for (final exercise in exercises) exercise.toJson()],
    'workouts': [for (final workout in workouts) workout.toJson()],
  };

  void validate() {
    void check(bool valid, String message) {
      if (!valid) throw FormatException(message);
    }

    check(year >= _firstYear && year <= _lastYear, 'Invalid year.');
    check(
      startDate.difference(historyMonday(year)).abs() <=
          const Duration(hours: 36),
      'Invalid start date.',
    );
    final groups = {
      for (final group in MuscleGroup.values)
        if (group != MuscleGroup.rest) group.name,
    };
    for (final exercise in exercises) {
      check(
        exercise.title.trim().isNotEmpty &&
            (exercise.id != null ||
                exercise.name.trim().isNotEmpty &&
                    exercise.name.length <= 200 &&
                    groups.contains(exercise.group)),
        'Invalid exercise.',
      );
    }
    for (final workout in workouts) {
      check(_isWallTime(workout.start), 'Invalid workout time.');
      check(
        historyDate(workout.start).year == year &&
            historyWeek(workout.start) <= historyMaxWeek,
        'Invalid workout date.',
      );
      final offset = workout.at.difference(DateTime.parse('${workout.start}Z'));
      check(
        offset >= const Duration(hours: -14) &&
            offset <= const Duration(hours: 24),
        'The set time is not on the workout day.',
      );
      check(workout.sets.isNotEmpty, 'A workout has no sets.');
      check(
        workout.unsure.every(
          (index) => index >= 0 && index < exercises.length,
        ),
        'Invalid exercise reference.',
      );
      for (final set in workout.sets) {
        final rir = set.rir;
        final rpe = set.rpe;
        bool inRange(double? value, num max) =>
            value == null || value.isFinite && value >= 0 && value <= max;
        check(
          set.exercise >= 0 &&
              set.exercise < exercises.length &&
              set.ordinal >= 0 &&
              set.ordinal <= historyMaxOrdinal &&
              inRange(set.weight, historyMaxWeight) &&
              inRange(set.sourceWeight, double.maxFinite) &&
              inRange(rpe, 10) &&
              const [null, 'kg', 'lb'].contains(set.unit) &&
              set.reps >= 1 &&
              set.reps <= historyMaxReps &&
              (rir == null || rir >= 0 && rir <= historyMaxRir),
          'Invalid set values.',
        );
      }
    }
  }
}
