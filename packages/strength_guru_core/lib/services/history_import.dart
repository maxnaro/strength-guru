import 'dart:convert';

import '../models/history_import_data.dart';

enum WeightUnit {
  kg(1),
  lb(0.45359237);

  const WeightUnit(this.kilograms);
  final double kilograms;
}

typedef HistoryError = ({int line, String reason});

class HistoryRow {
  const HistoryRow({
    required this.line,
    required this.start,
    required this.title,
    required this.ordinal,
    required this.reps,
    this.weight,
    this.unit,
    this.rpe,
    this.warmup = false,
  });

  final int line;
  final String start;
  final String title;
  final int ordinal;
  final int reps;
  final double? weight;
  final WeightUnit? unit;
  final double? rpe;
  final bool warmup;

  int? get rir => rpe == null ? null : (10 - rpe!).floor();
}

class ParsedHistory {
  const ParsedHistory({
    required this.source,
    required this.unit,
    required this.rows,
    required this.errors,
    required this.skipped,
    this.unreadable = const {},
    this.unattributed = false,
  });

  final HistorySource source;

  /// The unit stated by the export, or null when the file does not say.
  final WeightUnit? unit;
  final List<HistoryRow> rows;
  final List<HistoryError> errors;

  /// Lines of sets without reps, such as cardio and timed holds.
  final List<int> skipped;

  /// Workout and exercise of each rejected or skipped row.
  final Set<(String, String)> unreadable;

  /// Whether a rejected row could belong to any workout.
  final bool unattributed;

  bool get needsUnit =>
      rows.any((row) => (row.weight ?? 0) > 0 && row.unit == null);

  List<String> get titles => {for (final row in rows) row.title}.toList();
}

String decodeHistoryFile(List<int> bytes) {
  String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    text = latin1.decode(bytes);
  }
  return text.startsWith('\uFEFF') ? text.substring(1) : text;
}

typedef _Record = ({int line, List<String> fields, String? error});

String _delimiter(String text) {
  var commas = 0, semicolons = 0, quoted = false;
  for (var i = 0; i < text.length; i++) {
    final char = text[i];
    if (char == '"') quoted = !quoted;
    if (quoted) continue;
    if (char == '\n' || char == '\r') break;
    if (char == ',') commas++;
    if (char == ';') semicolons++;
  }
  return semicolons > commas ? ';' : ',';
}

/// RFC 4180 records, each tagged with the line on which it starts.
Iterable<_Record> _records(String text, String delimiter) sync* {
  var fields = <String>[];
  final field = StringBuffer();
  var quoted = false;
  var line = 1, start = 1;
  _Record take([String? error]) {
    fields.add(field.toString());
    field.clear();
    final record = (line: start, fields: fields, error: error);
    fields = <String>[];
    return record;
  }

  for (var i = 0; i < text.length; i++) {
    final char = text[i];
    if (char == '\n') line++;
    if (quoted) {
      if (char != '"') {
        field.write(char);
      } else if (i + 1 < text.length && text[i + 1] == '"') {
        field.write('"');
        i++;
      } else {
        quoted = false;
      }
    } else if (char == '"' && field.isEmpty) {
      quoted = true;
    } else if (char == delimiter) {
      fields.add(field.toString());
      field.clear();
    } else if (char == '\n') {
      final record = take();
      start = line;
      if (record.fields.length > 1 || record.fields.first.isNotEmpty) {
        yield record;
      }
    } else if (char != '\r') {
      field.write(char);
    }
  }
  if (quoted) {
    final end = text.endsWith('\n') ? line - 1 : line;
    yield take(
      'A quoted field is never closed, so lines $start to $end were not read.',
    );
  } else if (fields.isNotEmpty || field.isNotEmpty) {
    yield take();
  }
}

const _months = [
  'jan',
  'feb',
  'mar',
  'apr',
  'may',
  'jun',
  'jul',
  'aug',
  'sep',
  'oct',
  'nov',
  'dec',
];

final _hevyTime = RegExp(r'^(\d{1,2}) ([A-Za-z]{3}) (\d{4}), (\d\d?):(\d\d)$');
final _strongTime = RegExp(
  r'^(\d{4})-(\d\d)-(\d\d)[ T](\d\d?):(\d\d)(?::(\d\d))?$',
);

String? _wallTime(HistorySource source, String value) {
  final int year, month, day, hour, minute, second;
  if (source == HistorySource.hevy) {
    final match = _hevyTime.firstMatch(value);
    if (match == null) return null;
    day = int.parse(match[1]!);
    month = _months.indexOf(match[2]!.toLowerCase()) + 1;
    year = int.parse(match[3]!);
    hour = int.parse(match[4]!);
    minute = int.parse(match[5]!);
    second = 0;
  } else {
    final match = _strongTime.firstMatch(value);
    if (match == null) return null;
    year = int.parse(match[1]!);
    month = int.parse(match[2]!);
    day = int.parse(match[3]!);
    hour = int.parse(match[4]!);
    minute = int.parse(match[5]!);
    second = int.parse(match[6] ?? '0');
  }
  final time = DateTime.utc(year, month, day, hour, minute, second);
  if (year < 1970 ||
      year > 2100 ||
      time.month != month ||
      time.day != day ||
      time.hour != hour ||
      time.minute != minute ||
      time.second != second) {
    return null;
  }
  return time.toIso8601String().substring(0, 19);
}

final _number = RegExp(r'^\d+(\.\d+)?$');
final _decimalPoint = RegExp(r'^\d+\.\d+$');
final _decimalComma = RegExp(r'^\d+,\d+$');

double? _decimal(String value, {required bool commaDecimal}) {
  final text = commaDecimal ? value.replaceFirst(',', '.') : value;
  return _number.hasMatch(text) ? double.parse(text) : null;
}

WeightUnit? _unitNamed(String value) => switch (value.trim().toLowerCase()) {
  'kg' || 'kgs' => WeightUnit.kg,
  'lb' || 'lbs' => WeightUnit.lb,
  _ => null,
};

class _Columns {
  _Columns(List<String> header)
    : names = [for (final name in header) name.trim().toLowerCase()];

  final List<String> names;

  int indexOf(List<String> candidates) => names.indexWhere(candidates.contains);
}

/// Parses a Hevy or Strong CSV export. Throws [FormatException] when the file
/// is neither; malformed rows are reported in [ParsedHistory.errors].
ParsedHistory parseHistory(String text) {
  final delimiter = _delimiter(text);
  final records = _records(text, delimiter).toList();
  if (records.isEmpty) throw const FormatException('The file is empty.');
  final columns = _Columns(records.first.fields);
  final hevy = columns.indexOf(['exercise_title']) >= 0;
  final source = hevy ? HistorySource.hevy : HistorySource.strong;
  final dateColumn = columns.indexOf([hevy ? 'start_time' : 'date']);
  final titleColumn = columns.indexOf([
    hevy ? 'exercise_title' : 'exercise name',
  ]);
  final orderColumn = columns.indexOf([hevy ? 'set_type' : 'set order']);
  final repsColumn = columns.indexOf(['reps']);
  final weightColumn = columns.indexOf(
    hevy
        ? ['weight_kg', 'weight_lbs']
        : ['weight', 'weight (kg)', 'weight (lbs)', 'weight (lb)'],
  );
  if ([
    dateColumn,
    titleColumn,
    orderColumn,
    repsColumn,
    weightColumn,
  ].contains(-1)) {
    throw const FormatException(
      'This is not a Hevy or Strong workout export. Check the column headings.',
    );
  }
  final rpeColumn = columns.indexOf(['rpe']);
  final unitColumn = columns.indexOf(['weight unit']);
  final weightName = columns.names[weightColumn];
  final headerUnit = weightName.contains('kg')
      ? WeightUnit.kg
      : weightName.contains('lb')
      ? WeightUnit.lb
      : null;

  final numberColumns = [repsColumn, weightColumn, rpeColumn];
  final usesDecimalCommas =
      delimiter == ';' &&
      records.any(
        (record) => numberColumns.any(
          (column) =>
              column >= 0 &&
              column < record.fields.length &&
              _decimalComma.hasMatch(record.fields[column].trim()),
        ),
      );

  final rows = <HistoryRow>[];
  final errors = <HistoryError>[];
  final skipped = <int>[];
  final ordinals = <(String, String), int>{};
  final unreadable = <(String, String)>{};
  var unattributed = false;
  for (final (:line, :fields, error: broken) in records.skip(1)) {
    (String, String)? row;
    void fail(String reason) {
      errors.add((line: line, reason: reason));
      row == null ? unattributed = true : unreadable.add(row);
    }

    if (broken != null) {
      fail(broken);
      continue;
    }
    if (fields.length != columns.names.length) {
      fail('Expected ${columns.names.length} columns, found ${fields.length}.');
      continue;
    }
    String at(int column) => column < 0 ? '' : fields[column].trim();
    final order = at(orderColumn).toLowerCase();
    if (!hevy && (order == 'rest timer' || order == 'note')) continue;
    final start = _wallTime(source, at(dateColumn));
    if (start == null) {
      fail('Unrecognised date "${at(dateColumn)}".');
      continue;
    }
    final title = at(titleColumn);
    if (title.isEmpty) {
      fail('Missing exercise name.');
      continue;
    }
    row = (start, title);
    final ordinal = ordinals.update(
      (start, title),
      (value) => value + 1,
      ifAbsent: () => 0,
    );
    if (ordinal > historyMaxOrdinal) {
      fail('Too many sets of one exercise in a workout.');
      continue;
    }
    if (usesDecimalCommas) {
      final ambiguous = numberColumns
          .map(at)
          .where(_decimalPoint.hasMatch)
          .firstOrNull;
      if (ambiguous != null) {
        fail(
          'Ambiguous number "$ambiguous" in a file that uses decimal commas.',
        );
        continue;
      }
    }
    if (!hevy && !const {'w', 'd', 'f'}.contains(order)) {
      if (int.tryParse(order) == null) {
        fail('Unrecognised set order "${at(orderColumn)}".');
        continue;
      }
    }
    double? number(int column) =>
        _decimal(at(column), commaDecimal: delimiter == ';');
    final reps = at(repsColumn).isEmpty ? 0.0 : number(repsColumn);
    if (reps == null || reps != reps.truncate() || reps > historyMaxReps) {
      fail('Invalid reps "${at(repsColumn)}".');
      continue;
    }
    final weight = at(weightColumn).isEmpty ? null : number(weightColumn);
    if (weight == null && at(weightColumn).isNotEmpty) {
      fail('Invalid weight "${at(weightColumn)}".');
      continue;
    }
    final rpe = at(rpeColumn).isEmpty ? null : number(rpeColumn);
    if (at(rpeColumn).isNotEmpty && (rpe == null || rpe > 10)) {
      fail('Invalid RPE "${at(rpeColumn)}".');
      continue;
    }
    var unit = headerUnit;
    if (at(unitColumn).isNotEmpty) {
      unit = _unitNamed(at(unitColumn));
      if (unit == null) {
        fail('Unrecognised weight unit "${at(unitColumn)}".');
        continue;
      }
    }
    final warmup = hevy ? order == 'warmup' : order == 'w';
    if (reps == 0 && !warmup) {
      skipped.add(line);
      unreadable.add(row);
      continue;
    }
    rows.add(
      HistoryRow(
        line: line,
        start: start,
        title: title,
        ordinal: ordinal,
        reps: reps.toInt(),
        weight: weight,
        unit: unit,
        rpe: rpe,
        warmup: warmup,
      ),
    );
  }
  final units = {
    for (final row in rows)
      if ((row.weight ?? 0) > 0) row.unit,
  };
  return ParsedHistory(
    source: source,
    unit: units.isEmpty
        ? headerUnit
        : units.length == 1
        ? units.single
        : null,
    rows: rows,
    errors: errors,
    skipped: skipped,
    unreadable: unreadable,
    unattributed: unattributed,
  );
}

typedef LibraryExercise = ({String? id, String name, String group});

String _matchKey(String name) {
  final words = [
    for (final word in name.toLowerCase().split(RegExp(r'[\s()\[\],/_-]+')))
      if (word.isNotEmpty)
        word.length > 2 && word.endsWith('s') && !word.endsWith('ss')
            ? word.substring(0, word.length - 1)
            : word,
  ]..sort();
  return words.join(' ');
}

/// An exact name match, or one that differs only in case, punctuation, plurals
/// or where the equipment is written, as in "Bench Press (Barbell)".
LibraryExercise? matchExercise(String title, List<LibraryExercise> library) {
  final lower = title.toLowerCase();
  final key = _matchKey(title);
  return library.where((e) => e.name == title).firstOrNull ??
      library.where((e) => e.name.toLowerCase() == lower).firstOrNull ??
      library.where((e) => _matchKey(e.name) == key).firstOrNull;
}

class HistoryPlan {
  const HistoryPlan({
    required this.batches,
    required this.days,
    required this.sets,
    required this.reps,
    required this.volume,
    required this.warmups,
    required this.skipped,
    required this.errors,
    this.first,
    this.last,
  });

  final List<HistoryImportData> batches;
  final int days;
  final int sets;
  final int reps;
  final double volume;
  final int warmups;
  final int skipped;
  final List<HistoryError> errors;
  final DateTime? first;
  final DateTime? last;
}

const historyBatchBytes = 1536 * 1024;

/// Turns parsed rows into one import per calendar year, split further when a
/// year would not fit in one request. [unit] fills in rows that state none, and
/// replaces the stated unit only when the whole export states the same one.
HistoryPlan planHistory(
  ParsedHistory parsed, {
  required Map<String, HistoryExercise> exercises,
  WeightUnit? unit,
  bool includeWarmups = false,
  int maxBatchBytes = historyBatchBytes,
}) {
  final errors = [...parsed.errors];
  final titles = parsed.titles;
  final indexes = {for (final (index, title) in titles.indexed) title: index};
  final choices = [for (final title in titles) exercises[title]!];
  final workouts = <String, List<HistorySet>>{};
  var sets = 0, reps = 0, warmups = 0;
  var skipped = parsed.skipped.length;
  var volume = 0.0;
  final unreadable = {...parsed.unreadable};
  for (final row in parsed.rows) {
    final writable = !row.warmup || includeWarmups;
    if (!writable) warmups++;
    if (row.reps == 0) {
      if (writable) skipped++;
      unreadable.add((row.start, row.title));
      continue;
    }
    final rowUnit = parsed.unit == null ? row.unit ?? unit : unit ?? row.unit;
    if ((row.weight ?? 0) > 0 && rowUnit == null) {
      throw StateError('Choose kg or lb before planning the import.');
    }
    final weight = row.weight == null
        ? null
        : row.weight! * (rowUnit?.kilograms ?? 1);
    if (weight != null && weight > historyMaxWeight) {
      unreadable.add((row.start, row.title));
      if (!writable) continue;
      errors.add((
        line: row.line,
        reason: 'Weight is above $historyMaxWeight kg.',
      ));
      continue;
    }
    if (writable) {
      sets++;
      reps += row.reps;
      volume += (weight ?? 0) * row.reps;
    }
    (workouts[row.start] ??= []).add(
      HistorySet(
        exercise: indexes[row.title]!,
        ordinal: row.ordinal,
        weight: weight,
        reps: row.reps,
        rir: row.rir,
        sourceWeight: row.weight,
        rpe: row.rpe,
        warmup: row.warmup,
        unit: row.unit?.name,
        writable: writable,
      ),
    );
  }
  workouts.removeWhere((_, sets) => !sets.any((set) => set.writable));
  final starts = workouts.keys.toList()..sort();
  final batches = <HistoryImportData>[];
  final overhead = utf8
      .encode(jsonEncode([for (final choice in choices) choice.toJson()]))
      .length;
  var pending = <HistoryWorkout>[];
  var size = overhead;
  void flush() {
    if (pending.isEmpty) return;
    final year = historyDate(pending.first.start).year;
    final monday = historyMonday(year);
    final used = <int>{
      for (final workout in pending)
        for (final set in workout.sets) set.exercise,
    }.toList();
    final local = {for (final (index, old) in used.indexed) old: index};
    batches.add(
      HistoryImportData(
        source: parsed.source,
        year: year,
        startDate: DateTime(monday.year, monday.month, monday.day, 12),
        exercises: [for (final index in used) choices[index]],
        workouts: [
          for (final workout in pending)
            HistoryWorkout(
              start: workout.start,
              at: workout.at,
              sets: [
                for (final set in workout.sets)
                  HistorySet(
                    exercise: local[set.exercise]!,
                    ordinal: set.ordinal,
                    weight: set.weight,
                    reps: set.reps,
                    rir: set.rir,
                    sourceWeight: set.sourceWeight,
                    rpe: set.rpe,
                    warmup: set.warmup,
                    unit: set.unit,
                    writable: set.writable,
                  ),
              ],
              unsure: [for (final index in workout.unsure) local[index]!],
            ),
        ],
      ),
    );
    pending = [];
    size = overhead;
  }

  for (final start in starts) {
    final workout = HistoryWorkout(
      start: start,
      at: DateTime.parse(start).toUtc(),
      sets: workouts[start]!,
      unsure: [
        for (final index in {for (final set in workouts[start]!) set.exercise})
          if (parsed.unattributed ||
              unreadable.contains((start, titles[index])))
            index,
      ],
    );
    final bytes = utf8.encode(jsonEncode(workout.toJson())).length + 1;
    if (pending.isNotEmpty &&
        (historyDate(pending.first.start).year != historyDate(start).year ||
            size + bytes > maxBatchBytes)) {
      flush();
    }
    pending.add(workout);
    size += bytes;
  }
  flush();
  errors.sort((a, b) => a.line.compareTo(b.line));
  return HistoryPlan(
    batches: batches,
    days: {for (final start in starts) start.substring(0, 10)}.length,
    sets: sets,
    reps: reps,
    volume: volume,
    warmups: warmups,
    skipped: skipped,
    errors: errors,
    first: starts.isEmpty ? null : historyDate(starts.first),
    last: starts.isEmpty ? null : historyDate(starts.last),
  );
}
