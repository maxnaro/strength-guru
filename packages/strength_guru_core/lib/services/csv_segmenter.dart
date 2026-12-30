import 'dart:math';

import 'package:collection/collection.dart';

class RawDaySegment {
  final int weekIdx;
  final int dayIdx;
  final String label;
  final String csvLines;

  const RawDaySegment({
    required this.weekIdx,
    required this.dayIdx,
    required this.label,
    required this.csvLines,
  });

  RawDaySegment _at(int dayIdx) => RawDaySegment(
    weekIdx: weekIdx,
    dayIdx: dayIdx,
    label: label,
    csvLines: csvLines,
  );

  RawDaySegment _inWeek(int weekIdx) => RawDaySegment(
    weekIdx: weekIdx,
    dayIdx: dayIdx,
    label: label,
    csvLines: csvLines,
  );
}

/// The sessions of a CSV plan. [unclearWeeks] have a note but no sessions.
typedef CsvPlan = ({
  List<RawDaySegment> days,
  int weeks,
  bool isTemplate,
  List<String> unclearWeeks,
});

typedef _Week = ({int number, int line, String row});

class CsvSegmenter {
  static final _weekHeader = RegExp(r'^\s*Week\s*(\d+)', caseSensitive: false);
  static final _leadingBlanks = RegExp(r'^[\s,]+');
  static final _dayNumber = RegExp(r'^DAY\s*(\d+)', caseSensitive: false);
  static final _dayHeader = RegExp(
    r'^(DAY\s*\d+|REST\s*DAY|UPPER|LOWER|FULL\s*BODY|PUSH|PULL|LEGS)',
    caseSensitive: false,
  );

  static final _exerciseName = RegExp(
    r'^(push|pull)[\s-]?(ups?|downs?|overs?|press|throughs?|aparts?)\b',
    caseSensitive: false,
  );

  static const _weekdays = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];
  static final _weekday = RegExp(
    r'^\s*(mon|tues?|wed(nes)?|thu(rs?)?|fri|sat(ur)?|sun)(day)?\b',
    caseSensitive: false,
  );

  /// Stricter than a day header, as week rows also hold notes such as
  /// "Week 4 - Lower volume".
  static final _dayInWeek = RegExp(
    r'^(DAY\s*\d+.*|((REST|UPPER|LOWER|FULL|PUSH|PULL|LEGS?)(\s*(BODY|DAY))?'
    r'|(MON|TUE|TUES|WED|WEDNES|THU|THUR|THURS|FRI|SAT|SATUR|SUN)(DAY)?)'
    r'(\s+(STRENGTH|POWER|HYPERTROPHY|HEAVY|LIGHT))?(\s+[A-Z\d])?)$',
    caseSensitive: false,
  );
  static final _decimalComma = RegExp(r'(?<![\d,])(\d+),(\d+)(?![\d,])');
  static final _columnTitle = RegExp(
    r'^(exercise|movement|lift|sets?|reps?|rpe|rir|weight|load|rest|notes?)s?$',
    caseSensitive: false,
  );
  static final _remark = RegExp(
    r'^(\s+body)?(\s*[(:]|\s+[-–]\s)',
    caseSensitive: false,
  );
  static final _rest = RegExp(
    r'^(rest(\s*day)?|off|recovery)\b',
    caseSensitive: false,
  );
  static final _restInRow = RegExp(
    r'(^|[,(:–-])\s*(rest(\s*day)?|off|recovery)\s*(\)|,|$)',
    caseSensitive: false,
  );
  static final _setsOrReps = RegExp(
    r'^\s*"?(\d{1,3}(\s*[-–]\s*\d{1,3})?\+?'
    r'\s*(reps?|s|secs?|seconds?|mins?|minutes?|m|each.*|per .*|/\s*[a-z].*)?'
    r'|amrap|max|failure)"?\s*$',
    caseSensitive: false,
  );
  static final _setsByReps = RegExp(
    r'^\s*"?\d+\s*[x×]\s*(\d|amrap|max)',
    caseSensitive: false,
  );

  static const _month =
      r'(jan(uary)?|feb(ruary)?|mar(ch)?|apr(il)?|may|june?|july?|'
      r'aug(ust)?|sept?(ember)?|oct(ober)?|nov(ember)?|dec(ember)?)\b\.?';
  static final _date = RegExp(
    r'\b(\d{4}-\d\d?-\d\d?|\d\d?[/.-]\d\d?[/.-]\d{4}'
    r'|((0?\d|1[0-2])/\d\d?|\d\d?/(0?\d|1[0-2]))/(2[4-9]|3\d)'
    '|$_month'
    r'\s+\d\d?(st|nd|rd|th)?'
    r'|\d\d?(st|nd|rd|th)?\s+'
    '$_month'
    r')(?!\w)',
    caseSensitive: false,
  );
  static final _weekRange = RegExp(
    r'^[\s,]*weeks?\s*(\d+)\s*(?:[-–&+]|to|and)\s*(\d+)\b'
    r'(?!\s*(?:%|x\b|reps?\b|sets?\b|kg\b|lbs?\b))',
    caseSensitive: false,
  );
  static final _repeatsWeek = RegExp(
    r'^\W*(?:deload(?:\s+week)?\W+)?(?:'
    r'(?:same(?:\s+(?:workouts?|sessions?|exercises|days|plan))?\s+as'
    r'|repeat|copy(?:\s+of)?|as(?:\s+in)?)\s+'
    r'(?:(?:weeks?|wk|w)\s*(\d+)(?:\s*(?:[-–]|to|and|&)\s*(\d+))?'
    r'|(?:the\s+)?(?:last|previous)\s+week|above)\b'
    r'|(?:same|repeat|ditto)\W*$)',
    caseSensitive: false,
  );

  /// A cell that starts with an amount, other than the length of a plan or an
  /// exercise such as "45 Degree Leg Press".
  static final _amount = RegExp(
    r'^\W*(?!\d+\s*(weeks?|days?)\b)'
    r'(?!\d+[\s°-]*(degrees?|deg|arm|leg|point|board|way|inch|count)\s+[a-z])'
    r'(\d|(amrap|max|failure)\b|(hold|bw|bodyweight)\W*$)',
    caseSensitive: false,
  );
  static final _effort = RegExp(
    r'^\W*(rpe|rir)\W*\d[\d\W]*$',
    caseSensitive: false,
  );
  static final _setsInText = RegExp(
    r'\b\d+\s*((kg|lbs?)?\s*[x×]\s*(\d|amrap|max)|(sets?|reps?)\b|@)'
    r'|\b\d{1,3}([/-]\d{1,3}){2,}\b|\b\d+(\s+\d+){2,}\b',
    caseSensitive: false,
  );
  static final _summary = RegExp(
    r'^(week\s*\d+\W*)?(sub)?(totals?|average)\b(?!\s*body)',
    caseSensitive: false,
  );
  static final _workoutName = RegExp(
    r'^\W*(?!(volume|notes?|deload|is|was|continued|cont|goals?|felt|average|'
    r'totals?(?!\s*body))\b)([a-z].*)$',
    caseSensitive: false,
  );
  static final _letters = RegExp(r'[a-z]', caseSensitive: false);

  static bool _prescribesSets(Iterable<String> cells) =>
      cells.any(_setsByReps.hasMatch) ||
      cells.where(_setsOrReps.hasMatch).length > 1;

  static bool _isBlank(String line) => !line.contains(RegExp(r'\w'));

  /// Whether a day named in a week row has neither exercises nor rest.
  static bool _isOnlyHeader(List<String> lines) =>
      lines.every(_isBlank) ||
      !_restInRow.hasMatch(lines.first) &&
          !_mayHoldExercises(lines.first) &&
          lines.skip(1).every(_isBlank);

  /// Whether [header] names a workout, rather than its place in the week.
  static bool _isNamedWorkout(String header) =>
      !_dayNumber.hasMatch(header) &&
      !_rest.hasMatch(header) &&
      !_weekday.hasMatch(header);

  static bool _namesWorkBesideHeader(String line) {
    final cells = line
        .replaceAll(_date, '')
        .split(',')
        .map((cell) => cell.trim())
        .toList();
    final header = cells.lastIndexWhere(
      (cell) =>
          _weekHeader.hasMatch(cell) ||
          _dayNumber.hasMatch(cell) ||
          _dayInWeek.hasMatch(cell),
    );
    return cells
        .skip(header + 1)
        .any((cell) => _isName(cell) && !_columnTitle.hasMatch(cell));
  }

  static bool _isName(String cell) =>
      cell.contains(_letters) &&
      !_amount.hasMatch(cell) &&
      !_effort.hasMatch(cell);

  static bool _mayHoldExercises(String csvLines) =>
      csvLines.split('\n').any((line) {
        if (_summary.hasMatch(line.trim())) return false;
        final cells = line.replaceAll(_date, '').split(',');
        return cells.any(_setsInText.hasMatch) ||
            cells.any(_isName) && cells.any(_amount.hasMatch);
      });

  /// Whether [cells] start with an exercise and its amounts, which may follow a
  /// column that numbers the exercises.
  static bool _startsWithExercise(Iterable<String> cells) {
    final named = cells.skipWhile(
      (cell) => _isBlank(cell) || int.tryParse(cell.trim()) != null,
    );
    return named.isNotEmpty &&
        _isName(named.first) &&
        named.skip(1).any(_amount.hasMatch);
  }

  /// Whether a row continues the day of the row above it.
  static bool _continuesDay(String line) {
    final cells = line.split(',');
    return _isBlank(cells.first) && _startsWithExercise(cells.skip(1));
  }

  static bool _isDayHeader(
    String firstCell,
    Iterable<String> otherCells, {
    required bool exercisesFollowDay,
  }) {
    final match = _dayHeader.firstMatch(firstCell);
    if (match == null) return false;
    if (match.end == firstCell.length || _dayInWeek.hasMatch(firstCell)) {
      return true;
    }
    if (_exerciseName.hasMatch(firstCell)) return false;
    return RegExp(r'\d$').hasMatch(match[0]!) ||
        RegExp(r'\bday\b', caseSensitive: false).hasMatch(firstCell) ||
        !_prescribesSets(otherCells) ||
        exercisesFollowDay && _startsWithExercise(otherCells) ||
        _remark.hasMatch(match.input.substring(match.end)) &&
            (otherCells.take(1).any(_isName) ||
                _startsWithExercise(otherCells));
  }

  static String? _dayInWeekRow(String afterWeek, List<String> otherCells) => [
    afterWeek.replaceFirst(RegExp(r'^\W+'), ''),
    ...otherCells.take(1),
  ].map((cell) => cell.trim()).firstWhereOrNull(_dayInWeek.hasMatch);

  /// Empty for a row with nothing but the week, and null for exercises, targets
  /// and remarks.
  static String? _workoutInWeekRow(String afterWeek, List<String> otherCells) {
    final besides = otherCells.where((cell) => cell.trim().isNotEmpty);
    final hasText = afterWeek.contains(RegExp(r'\w'));
    if (!hasText && besides.isEmpty) return '';
    if (!hasText &&
        (besides.length > 1 ||
            _amount.hasMatch(besides.single) ||
            besides.single.trim().split(RegExp(r'\s+')).length > 3)) {
      return null;
    }
    return _workoutName.firstMatch(hasText ? afterWeek : besides.single)?[2];
  }

  /// Skips the blank cells before a header in files that have no such header in
  /// the first column. In other files the cell is a note.
  static List<String> _withoutMergedCells(
    List<String> cells, {
    required bool weeksLead,
    required bool daysLead,
  }) {
    final filled = cells.skipWhile((cell) => cell.trim().isEmpty).toList();
    bool marks(String cell) =>
        !weeksLead && _weekHeader.hasMatch(cell) ||
        !daysLead && _dayNumber.hasMatch(cell.trim());
    return filled.where(marks).length == 1 && marks(filled.first)
        ? filled
        : cells;
  }

  /// Whether a cell that [header] matches follows a cell of another column, as
  /// in a table with one row for each exercise and week or day. A cell after an
  /// exercise and its amounts is a note.
  static bool _followsColumn(List<String> lines, RegExp header) =>
      lines.any((line) {
        final cells = line.replaceAll(_date, '').split(',');
        final index = cells.indexWhere((cell) => header.hasMatch(cell.trim()));
        if (index < 1) return false;
        final before = cells
            .take(index)
            .map((cell) => cell.trim())
            .where(
              (cell) =>
                  !_isBlank(cell) &&
                  !_weekHeader.hasMatch(cell) &&
                  !_dayNumber.hasMatch(cell),
            );
        return before.isNotEmpty &&
            !(before.any(_isName) && before.any(_amount.hasMatch));
      });

  /// The columns of an exercise and the amounts beside it in [line].
  static (int, int)? _exerciseColumns(String line) {
    final cells = line.replaceAll(_date, '').split(',');
    if (_summary.hasMatch(line.trim()) || !_prescribesSets(cells)) return null;
    for (var column = cells.length - 1; column > 0; column--) {
      final name = cells[column - 1].trim();
      if (_amount.hasMatch(cells[column]) &&
          _isName(name) &&
          !_weekHeader.hasMatch(name) &&
          !_dayNumber.hasMatch(name)) {
        return (column - 1, cells.skip(column).where(_amount.hasMatch).length);
      }
    }
    return null;
  }

  /// Removes the headings above the first session. Later days without exercises
  /// are part of the plan.
  static void _removeTitles(List<RawDaySegment> days) {
    if (!days.any((day) => _mayHoldExercises(day.csvLines))) {
      return days.clear();
    }
    final first = days.indexWhere(
      (day) =>
          _mayHoldExercises(day.csvLines) ||
          _rest.hasMatch(day.label) ||
          _dayNumber.hasMatch(day.label),
    );
    days.removeRange(0, first);
  }

  /// Whether [line] names its week or day in a column before the exercise.
  static bool _namesSession(String line) {
    final columns = _exerciseColumns(line);
    return columns != null &&
        line
            .split(',')
            .take(columns.$1)
            .map((cell) => cell.trim())
            .any(
              (cell) => _weekHeader.hasMatch(cell) || _dayHeader.hasMatch(cell),
            );
  }

  /// Whether [days] miss a row that names its session and has an exercise in
  /// the same columns as theirs. When only rest days were recognised, any such
  /// row belongs to a session.
  static bool _missesExercises(List<String> lines, List<RawDaySegment> days) {
    final kept = days.expand((day) => day.csvLines.split('\n')).toSet();
    final columns = kept.map(_exerciseColumns).nonNulls.toSet();
    final onlyRest = days.every((day) => _rest.hasMatch(day.label));
    return lines.any(
      (line) =>
          !kept.contains(line) &&
          (onlyRest || _namesSession(line)) &&
          columns.contains(_exerciseColumns(line)),
    );
  }

  static List<RawDaySegment> segment(String csv) => split(csv).days;

  static bool _isWeekRow(String line) =>
      _weekHeader.hasMatch(line.replaceFirst(_leadingBlanks, ''));

  /// Whether [day] is more than rows that start with a week.
  static bool _isOwnSession(RawDaySegment day) =>
      day.label.isNotEmpty ||
      _mayHoldExercises(
        day.csvLines.split('\n').whereNot(_isWeekRow).join('\n'),
      );

  /// Whether a week row names something before its first amount.
  static bool _namesExercise(String row) {
    final besides = row
        .replaceAll(_date, '')
        .replaceFirst(_leadingBlanks, '')
        .replaceFirst(_weekHeader, '')
        .split(',')
        .firstWhereOrNull((cell) => !_isBlank(cell));
    return besides != null && _isName(besides);
  }

  /// Leaves out week rows that describe the weeks of other sessions.
  static List<RawDaySegment> _withoutWeekNotes(
    List<RawDaySegment> segments,
    List<_Week> weeks,
  ) {
    final own = segments.where(_isOwnSession);
    final trained = own.where((day) => !_rest.hasMatch(day.label));
    final usedNumbers = {
      for (final day in trained)
        if (day.weekIdx >= 0) weeks[day.weekIdx].number,
    };
    final sessions = <RawDaySegment>[];
    var isInNotes = false;
    for (final day in segments) {
      final isOwn = _isOwnSession(day);
      isInNotes =
          !isOwn &&
          (isInNotes || usedNumbers.contains(weeks[day.weekIdx].number));
      if (isOwn ||
          !isInNotes &&
              day.csvLines.split('\n').where(_isWeekRow).any(_namesExercise)) {
        sessions.add(day);
      }
    }
    return sessions.every((day) => _rest.hasMatch(day.label))
        ? segments
        : sessions;
  }

  /// The weeks with a session and the empty ones between and after them. Empty
  /// weeks whose numbers are used again belong to a list of notes.
  static List<int> _plannedWeeks(List<_Week> weeks, Set<int> trained) {
    final planned = <int>[];
    final unclear = <int>[];
    int? highest;
    for (final (index, (:number, line: _, row: _)) in weeks.indexed) {
      final continues =
          unclear.isNotEmpty && number > weeks[unclear.last].number;
      if (trained.contains(index)) {
        if (continues) planned.addAll(unclear);
        unclear.clear();
      } else if (highest == null || number <= highest) {
        if (!continues) unclear.clear();
        unclear.add(index);
        continue;
      }
      planned.add(index);
      highest = number;
    }
    return planned..sort();
  }

  /// Days above the first week apply to every week listed below them.
  static CsvPlan _planWithoutWeeks(
    List<RawDaySegment> days,
    List<_Week> weeks,
  ) {
    final list = weeks
        .whereIndexed((index, week) => week.line == weeks.first.line + index)
        .toList();
    final isTemplate =
        _isWeekList(list) && !list.any((week) => _isRestWeek(week.row));
    final continues =
        list.firstOrNull?.number == 2 &&
        (isTemplate ||
            list.length == 1 &&
                _repeatsWeek.hasMatch(_weekNote(list.single.row)));
    return (
      days: _alignDays([for (final day in days) day._inWeek(0)]),
      weeks: continues
          ? list.last.number
          : isTemplate
          ? list.length
          : weeks.take(1).length,
      isTemplate: isTemplate || continues,
      unclearWeeks: const [],
    );
  }

  /// A week with the note in or directly below its row, unless it rests.
  static String? _unclearNote(_Week week, List<String> lines) {
    final below = lines.elementAtOrNull(week.line + 1) ?? '';
    final row = !_isBlank(_weekNote(week.row))
        ? week.row
        : _isBlank(below) || _isWeekRow(below)
        ? ''
        : 'Week ${week.number}: $below';
    return _isBlank(row) || _isRestWeek(row)
        ? null
        : row.replaceAll(RegExp(r'^[\s,]+|[\s,]+$'), '');
  }

  static CsvPlan _planWithWeeks(
    List<RawDaySegment> segments,
    List<_Week> weeks,
    List<String> lines,
  ) {
    CsvPlan? plan(List<RawDaySegment> sessions, {required bool isTemplate}) {
      final planned = _plannedWeeks(weeks, {
        for (final day in sessions) day.weekIdx,
      });
      if (isTemplate &&
          (sessions.any((day) => day.weekIdx != planned.last) ||
              !_isBelowWeekList(sessions, [
                for (final index in planned) weeks[index],
              ]))) {
        return null;
      }
      return (
        days: _alignDays([
          for (final day in sessions)
            day._inWeek(isTemplate ? 0 : planned.indexOf(day.weekIdx)),
        ]),
        weeks: planned.length,
        isTemplate: isTemplate,
        unclearWeeks: [
          if (!isTemplate)
            for (final index in planned)
              if (!sessions.any((day) => day.weekIdx == index))
                ?_unclearNote(weeks[index], lines),
        ],
      );
    }

    final own = segments.where(_isOwnSession).toList();
    return (own.isEmpty ? null : plan(own, isTemplate: true)) ??
        plan(_withoutWeekNotes(segments, weeks), isTemplate: false)!;
  }

  static String _weekNote(String row) => row
      .replaceFirst(_leadingBlanks, '')
      .replaceFirst(_weekHeader, '')
      .replaceFirst(RegExp(r'^\W+'), '');

  static bool _isRestWeek(String row) =>
      _rest.hasMatch(_weekNote(row)) || _restInRow.hasMatch(_weekNote(row));

  /// Whether [weeks] stand one below the other, each with a note.
  static bool _isWeekList(List<_Week> weeks) =>
      weeks.length > 1 &&
      weeks.last.line - weeks.first.line == weeks.length - 1 &&
      weeks.isSorted((a, b) => a.number < b.number ? -1 : 1) &&
      !weeks.any((week) => _isBlank(_weekNote(week.row)));

  /// Whether the only week with sessions ends a list of weeks above them.
  static bool _isBelowWeekList(
    List<RawDaySegment> sessions,
    List<_Week> planned,
  ) =>
      _isWeekList(planned) &&
      !planned.take(planned.length - 1).any((week) => _isRestWeek(week.row)) &&
      !sessions.first.csvLines.contains(planned.last.row);

  /// Whether [above] only lists the days that the weeks below it train.
  static bool _isSchedule(
    List<RawDaySegment> above,
    List<RawDaySegment> below,
  ) {
    final labels = {for (final day in below) day.label.toLowerCase()};
    return above.every(
      (day) =>
          labels.contains(day.label.toLowerCase()) &&
          day.csvLines.split('\n').whereNot(_isBlank).length == 1,
    );
  }

  /// Whether the text above the first week only introduces the plan.
  static bool _isTitle(RawDaySegment day, Iterable<RawDaySegment> others) =>
      !_dayNumber.hasMatch(day.label) &&
      !_dayInWeek.hasMatch(day.label) &&
      (others.any(_isOwnSession) ||
          day.csvLines.split('\n').whereNot(_isBlank).length == 1);

  /// The days of a table that lists week targets below each exercise, without
  /// a title above the first day.
  static List<RawDaySegment> _tableDays(
    List<String> lines,
    List<(int, String)> dayHeaders,
  ) {
    final days = [
      for (final (index, (start, label)) in dayHeaders.indexed)
        (
          label: label,
          lines: lines.sublist(
            start,
            dayHeaders.elementAtOrNull(index + 1)?.$1 ?? lines.length,
          ),
        ),
    ];
    if (_isOnlyHeader(days.first.lines)) days.removeAt(0);
    return [
      for (final (index, day) in days.indexed)
        RawDaySegment(
          weekIdx: 0,
          dayIdx: index,
          label: day.label,
          csvLines: day.lines.join('\n'),
        ),
    ];
  }

  /// The sessions of [csv] and the number of weeks it names. The sessions of a
  /// template are the same in every week.
  static CsvPlan split(String table) {
    final csv = _withSingleWeeks(_withCommas(table));
    final plan = _split(csv);
    return _missesExercises(csv.split('\n'), plan.days)
        ? _undivided(csv)
        : plan;
  }

  /// [table] with commas between the cells when most rows use semicolons or
  /// tabs. Spreadsheets write those where the comma marks decimals.
  static String _withCommas(String table) {
    final rows = table.split('\n').whereNot(_isBlank).toList();
    int count(String row, String separator) => separator.allMatches(row).length;
    final separator = [';', '\t'].firstWhereOrNull(
      (separator) =>
          rows
                  .where(
                    (row) =>
                        count(row, separator) > 1 &&
                        count(row, separator) > count(row, ','),
                  )
                  .length *
              2 >
          rows.length,
    );
    if (separator == null) return table;
    return table
        .replaceAllMapped(_decimalComma, (match) => '${match[1]}.${match[2]}')
        .replaceAll(',', ' ')
        .replaceAll(separator, ',');
  }

  /// [csv] with one row for each week of a range that repeats earlier weeks. A
  /// range that repeats a block of weeks written once stays one week.
  static String _withSingleWeeks(String csv) {
    final lines = csv.split('\n');
    final ranges = lines.map(_weekRange.firstMatch).nonNulls.toList();
    final singleWeeks = {
      for (final line in lines)
        if (!_weekRange.hasMatch(line) && _isWeekRow(line))
          int.parse(
            _weekHeader.firstMatch(line.replaceFirst(_leadingBlanks, ''))![1]!,
          ),
    };
    final result = <String>[];
    for (var index = 0; index < lines.length; index++) {
      final span = _weekRange.firstMatch(lines[index]);
      final rest = span == null ? '' : lines[index].substring(span.end);
      final noteBelow = _isBlank(rest);
      final note = noteBelow ? lines.elementAtOrNull(index + 1) ?? '' : rest;
      final repeat = span == null ? null : _repeatsWeek.firstMatch(note);
      final next = lines
          .skip(index + (noteBelow ? 2 : 1))
          .firstWhereOrNull((line) => !_isBlank(line));
      final hasSessions =
          next != null &&
          (_dayHeader.hasMatch(next.replaceFirst(_leadingBlanks, '')) ||
              _exerciseColumns(next) != null);
      if (span == null ||
          repeat == null ||
          hasSessions ||
          repeat[1] == null && span[1] == '1') {
        result.add(lines[index]);
        continue;
      }
      final first = int.parse(span[1]!);
      final last = min(int.parse(span[2]!), 52);
      final from = int.tryParse(repeat[1] ?? '') ?? first - 1;
      final to = max(from, int.tryParse(repeat[2] ?? '') ?? from);
      if (noteBelow) index++;
      final block = singleWeeks.contains(from)
          ? null
          : ranges
                .map((range) => (int.parse(range[1]!), int.parse(range[2]!)))
                .firstWhereOrNull(
                  (range) =>
                      range.$1 <= from && from <= range.$2 && range.$1 < first,
                );
      if (block != null) {
        result.add('Week $first: same as week ${block.$1}');
        continue;
      }
      for (var week = first; week <= last; week++) {
        final source = from + (week - first) % (to - from + 1);
        result.add('Week $week: same as week $source');
      }
    }
    return result.join('\n');
  }

  static bool _spansWeek(String row, int number) {
    final range = _weekRange.firstMatch(row);
    return range != null &&
        int.parse(range[1]!) <= number &&
        number <= int.parse(range[2]!);
  }

  /// Gives each week that only says to repeat another the sessions of that one.
  /// Week numbers that start again without sessions belong to a list of notes.
  static void _repeatWeeks(
    List<RawDaySegment> segments,
    List<_Week> weeks,
    List<String> lines,
  ) {
    var blockStart = 0;
    for (final (index, week) in weeks.indexed) {
      final end = weeks.elementAtOrNull(index + 1)?.line ?? lines.length;
      if (index == 0 || week.number <= weeks[index - 1].number) {
        blockStart = index;
      }
      final repeat = [
        ..._weekNote(week.row.replaceAll(_date, '')).split(RegExp('[,(]')),
        ...lines.take(end).skip(week.line + 1).whereNot(_isBlank).take(1),
      ].map(_repeatsWeek.firstMatch).nonNulls.firstOrNull;
      final written = segments.where((day) => day.weekIdx == index);
      final isInNotes = !segments.any(
        (day) => day.weekIdx >= blockStart && day.weekIdx < index,
      );
      if (repeat == null ||
          isInNotes ||
          written.any(
            (day) =>
                day.label.isNotEmpty ||
                day.csvLines
                    .split('\n')
                    .any((l) => _exerciseColumns(l) != null),
          )) {
        continue;
      }
      final number = int.tryParse(repeat[1] ?? '');
      final trained = segments
          .map((day) => day.weekIdx)
          .where((earlier) => earlier >= 0 && earlier < index);
      final source = number == null
          ? trained.maxOrNull
          : trained
                    .where((earlier) => weeks[earlier].number == number)
                    .maxOrNull ??
                trained
                    .where((earlier) => _spansWeek(weeks[earlier].row, number))
                    .maxOrNull;
      if (source == null || number == null && source != index - 1) continue;
      final copies = [
        for (final day in segments)
          if (day.weekIdx == source) day._inWeek(index),
      ];
      segments
        ..removeWhere((day) => day.weekIdx == index)
        ..insertAll(
          segments.where((day) => day.weekIdx < index).length,
          copies,
        );
    }
  }

  static CsvPlan _undivided(String csv) => (
    days: [RawDaySegment(weekIdx: 0, dayIdx: 0, label: '', csvLines: csv)],
    weeks: 0,
    isTemplate: false,
    unclearWeeks: const [],
  );

  static CsvPlan _split(String csv) {
    final segments = <RawDaySegment>[];
    final currentLines = <String>[];
    var (weekIdx, dayIdx, dayLabel) = (-1, -1, '');
    final weeks = <_Week>[];
    final lines = csv.split('\n');
    var lineIdx = 0;
    var lastDayNumber = 0;
    final dayHeaders = <(int, String)>[];
    final targetWeeks = <int>[];
    final targetLines = <int>{};
    var targetsFollowDay = false;
    var isDayFromWeekRow = false;

    void flushSegment() {
      if (dayIdx < 0 &&
          weekIdx >= 0 &&
          _mayHoldExercises(currentLines.join('\n'))) {
        (dayIdx, dayLabel) = (0, '');
      }
      final isNote =
          isDayFromWeekRow &&
          !_dayInWeek.hasMatch(dayLabel) &&
          currentLines.every(_isBlank);
      if (isNote) {
        dayIdx--;
      } else if (dayIdx >= 0 && currentLines.isNotEmpty) {
        segments.add(
          RawDaySegment(
            weekIdx: weekIdx,
            dayIdx: dayIdx,
            label: dayLabel,
            csvLines: currentLines.join('\n'),
          ),
        );
      }
      currentLines.clear();
      isDayFromWeekRow = false;
    }

    void startWeek(int number) {
      flushSegment();
      if (weekIdx < 0) _removeTitles(segments);
      weekIdx++;
      weeks.add((number: number, line: lineIdx, row: lines[lineIdx]));
      (dayIdx, dayLabel, lastDayNumber) = (-1, '', 0);
    }

    /// A lower day number after the same week number starts another block.
    void startDay(String label, {bool repeatsWeek = false}) {
      final number = int.tryParse(_dayNumber.firstMatch(label)?[1] ?? '');
      if (number != null) {
        if (repeatsWeek && number <= lastDayNumber)
          startWeek(weeks.last.number);
        lastDayNumber = number;
      }
      if (dayIdx < 0) currentLines.clear();
      flushSegment();
      dayIdx++;
      dayLabel = label;
    }

    var weekRepeated = false;
    var hasExercisePerRow = false;
    final firstCells = [for (final line in lines) line.split(',').first.trim()];
    final weeksLead =
        firstCells.any(_weekHeader.hasMatch) ||
        _followsColumn(lines, _weekHeader);
    final daysLead =
        firstCells.any(_dayNumber.hasMatch) ||
        _followsColumn(lines, _dayNumber);
    final exercisesFollowDay = lines.any(_continuesDay);
    for (final (index, line) in lines.indexed) {
      lineIdx = index;
      final cells = _withoutMergedCells(
        line.replaceAll(_date, '').split(','),
        weeksLead: weeksLead,
        daysLead: daysLead,
      );
      final firstCell = cells.first.trim();
      final otherCells = cells.sublist(1);

      if (_weekHeader.firstMatch(firstCell) case final week?) {
        final number = int.parse(week[1]!);
        weekRepeated = number == weeks.lastOrNull?.number;
        if (!weekRepeated) startWeek(number);
        final afterWeek = firstCell.substring(week.end);
        final day = _dayInWeekRow(afterWeek, otherCells);
        if (day != null) {
          if (dayIdx < 0 || day.toLowerCase() != dayLabel.toLowerCase()) {
            startDay(day, repeatsWeek: weekRepeated);
            isDayFromWeekRow = true;
          }
          currentLines.add(line);
        } else if (_prescribesSets(otherCells) &&
            (!otherCells.any(_isName) ||
                dayHeaders.isNotEmpty && !_namesExercise(line))) {
          if (targetWeeks.isEmpty) targetsFollowDay = dayHeaders.isNotEmpty;
          targetWeeks.add(number);
          targetLines.add(index);
        } else {
          hasExercisePerRow |=
              otherCells.any(_isName) && otherCells.any(_amount.hasMatch);
          final mayBeExercise =
              hasExercisePerRow && !afterWeek.contains(RegExp(r'\w'));
          final workout = mayBeExercise
              ? null
              : _workoutInWeekRow(afterWeek, otherCells);
          if (workout != null &&
              weekRepeated &&
              (dayLabel.isEmpty || isDayFromWeekRow) &&
              _mayHoldExercises(currentLines.join('\n'))) {
            flushSegment();
            startDay(workout);
            isDayFromWeekRow = true;
          } else if (otherCells.any(_isName)) {
            currentLines.add(line);
          }
        }
        continue;
      }

      final repeatsDay =
          dayIdx >= 0 &&
          firstCell.toLowerCase() == dayLabel.toLowerCase() &&
          !currentLines.every(_isBlank) &&
          _prescribesSets(otherCells);
      if (!repeatsDay &&
          _isDayHeader(
            firstCell,
            otherCells,
            exercisesFollowDay: exercisesFollowDay,
          )) {
        dayHeaders.add((index, firstCell));
        if (isDayFromWeekRow &&
            _isOnlyHeader(currentLines) &&
            (_isNamedWorkout(firstCell) ||
                !currentLines.take(1).any(_namesWorkBesideHeader))) {
          currentLines.clear();
          dayIdx--;
          isDayFromWeekRow = false;
        }
        startDay(firstCell, repeatsWeek: weekRepeated);
        weekRepeated = false;
      }
      if (dayIdx >= 0 || weekIdx >= 0) currentLines.add(line);
    }
    flushSegment();

    final isExerciseTable =
        targetWeeks.isNotEmpty &&
        segments.every(
          (day) =>
              day.label.isEmpty &&
              day.weekIdx > 0 &&
              targetLines.contains(weeks[day.weekIdx].line),
        );
    if (segments.isEmpty || isExerciseTable) {
      return _undivided(csv);
    }
    final targetsRestart = !targetWeeks.isSorted((a, b) => a < b ? -1 : 1);
    if (targetsFollowDay &&
        targetsRestart &&
        (!segments.any((day) => _mayHoldExercises(day.csvLines)) ||
            dayHeaders.last.$1 > targetLines.first &&
                weeks.every((week) => targetLines.contains(week.line)))) {
      return (
        days: _tableDays(lines, dayHeaders),
        weeks: 0,
        isTemplate: false,
        unclearWeeks: const [],
      );
    }
    _repeatWeeks(segments, weeks, lines);
    var (above, below) = (
      segments.where((day) => day.weekIdx < 0).toList(),
      segments.where((day) => day.weekIdx >= 0).toList(),
    );
    if (below.isNotEmpty &&
        above.length == 1 &&
        _isTitle(above.single, below)) {
      above.clear();
    }
    if (_isSchedule(above, below)) above.clear();
    if (above.isEmpty) return _planWithWeeks(below, weeks, lines);
    if (!below.any((day) => _isOwnSession(day) && !_rest.hasMatch(day.label))) {
      return _planWithoutWeeks(above, weeks);
    }
    return _planWithWeeks(
      [
        for (final day in above) day._inWeek(0),
        for (final day in below) day._inWeek(day.weekIdx + 1),
      ],
      [(number: 0, line: -1, row: ''), ...weeks],
      lines,
    );
  }

  static List<RawDaySegment> _alignDays(List<RawDaySegment> segments) {
    final restWeeks = segments
        .groupListsBy((day) => day.weekIdx)
        .entries
        .where((week) => week.value.every((day) => _rest.hasMatch(day.label)))
        .map((week) => week.key)
        .toSet();
    final trained = [
      for (final day in segments)
        if (!restWeeks.contains(day.weekIdx)) day,
    ];
    final aligned = trained.any((day) => _dayNumber.hasMatch(day.label))
        ? _alignNumberedDays(trained)
        : _alignNamedDays(trained);
    return [
      ...aligned,
      for (final day in segments)
        if (restWeeks.contains(day.weekIdx)) day,
    ]..sortBy<num>((day) => day.weekIdx);
  }

  /// Names give days their place when each week lists some of the days of the
  /// fullest week, once and in the same order.
  static List<RawDaySegment> _alignNamedDays(List<RawDaySegment> segments) {
    if (segments.isEmpty) return segments;
    if (segments.every((day) => _weekday.hasMatch(day.label))) {
      final byWeekday = [
        for (final day in segments)
          day._at(
            _weekdays.indexOf(day.label.trim().substring(0, 3).toLowerCase()),
          ),
      ];
      final places = {for (final day in byWeekday) (day.weekIdx, day.dayIdx)};
      if (places.length == byWeekday.length) return byWeekday;
    }
    String name(RawDaySegment day) => day.label.trim().toLowerCase();
    final weeks = segments.groupListsBy((day) => day.weekIdx).values;
    final order = maxBy(weeks, (week) => week.length)!.map(name).toList();
    final followsOrder = weeks.every((week) {
      final places = week.map((day) => order.indexOf(name(day))).toList();
      return !places.contains(-1) &&
          places.isSorted((a, b) => a - b) &&
          places.toSet().length == places.length;
    });
    if (!followsOrder) return segments;
    return [for (final day in segments) day._at(order.indexOf(name(day)))];
  }

  /// Gives each numbered day the same index in every week, also when a week
  /// leaves one out. Other days count from the numbered day before them.
  /// Numbers that continue from week to week do not name a place.
  static List<RawDaySegment> _alignNumberedDays(List<RawDaySegment> segments) {
    final places = <(int, int)>[];
    var (week, number, offset) = (0, 0, 0);
    final weeksWithNumbers = {
      for (final segment in segments)
        if (_dayNumber.hasMatch(segment.label)) segment.weekIdx,
    };
    if (segments.any((day) => !weeksWithNumbers.contains(day.weekIdx))) {
      return segments;
    }
    for (final segment in segments) {
      if (segment.weekIdx != week) {
        (week, number, offset) = (segment.weekIdx, 0, 0);
      }
      final next = int.tryParse(
        _dayNumber.firstMatch(segment.label)?.group(1) ?? '',
      );
      if (next == null) {
        offset++;
      } else if (next > number) {
        (number, offset) = (next, 0);
      } else {
        return segments;
      }
      places.add((number, offset));
    }
    final order = places.toSet().toList()
      ..sort((a, b) => a.$1 == b.$1 ? a.$2 - b.$2 : a.$1 - b.$1);
    final numbers = [
      for (final (number, offset) in places)
        if (offset == 0) number,
    ];
    final firstWeek = [
      for (final (index, (number, offset)) in places.indexed)
        if (offset == 0 && segments[index].weekIdx == segments.first.weekIdx)
          number,
    ];
    final numbersContinue =
        weeksWithNumbers.length > 1 &&
        numbers.isSorted((a, b) => a - b) &&
        numbers.toSet().length == numbers.length &&
        (numbers.last > 7 ||
            numbers.last - numbers.first < numbers.length ||
            firstWeek.length > 1 && firstWeek.last == firstWeek.length);
    if (order.length > 7 || numbersContinue) return segments;
    return [
      for (final (index, segment) in segments.indexed)
        segment._at(order.indexOf(places[index])),
    ];
  }
}
