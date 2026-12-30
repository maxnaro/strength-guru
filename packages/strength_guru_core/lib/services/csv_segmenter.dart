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
}

class CsvSegmenter {
  static final _weekHeader = RegExp(r'^\s*Week\s*(\d+)', caseSensitive: false);
  static final _dayNumber = RegExp(r'^DAY\s*(\d+)', caseSensitive: false);
  static final _dayHeader = RegExp(
    r'^(DAY\s*\d+|REST\s*DAY|UPPER|LOWER|FULL\s*BODY|PUSH|PULL|LEGS)',
    caseSensitive: false,
  );

  static final _exerciseName = RegExp(
    r'^(push|pull)[\s-]?(ups?|downs?|overs?|press|throughs?|aparts?)\b',
    caseSensitive: false,
  );

  /// A header below merged cells, where notes about other weeks also appear.
  static final _marker = RegExp(
    r'^(WEEK|DAY)\s*\d+\s*(\(.*\)|'
    r'[-–:]\s*(REST|UPPER|LOWER|FULL\s*BODY|PUSH|PULL|LEGS?)\b.*)?$',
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
  static final _rest = RegExp(
    r'^(rest(\s*day)?|off|recovery)\b',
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

  /// A cell with an amount, but not a date or the length of a plan.
  static final _amount = RegExp(
    r'^\W*(?!\d+\s*(weeks?|days?)\b)(?!\d{4}-\d\d?-\d|\d\d?[/.-]\d\d?[/.-]\d{4})'
    r'(\d|(amrap|max|failure)\b)',
    caseSensitive: false,
  );
  static final _setsInText = RegExp(
    r'\b\d+\s*([x×]\s*(\d|amrap|max)|sets?\b|@)|\b\d{1,3}([/-]\d{1,3}){2,}\b',
    caseSensitive: false,
  );
  static final _summary = RegExp(
    r'^(week\s*\d+\W*)?(sub)?(totals?|average)\b(?!\s*body)',
    caseSensitive: false,
  );
  static final _workoutName = RegExp(
    r'^\W*(?!(volume|notes?|deload|is|was|total|average)\b)([a-z].*)$',
    caseSensitive: false,
  );
  static final _letters = RegExp(r'[a-z]', caseSensitive: false);

  static bool _prescribesSets(Iterable<String> cells) =>
      cells.any(_setsByReps.hasMatch) ||
      cells.where(_setsOrReps.hasMatch).length > 1;

  static bool _isName(String cell) =>
      cell.contains(_letters) && !_amount.hasMatch(cell);

  static bool _mayHoldExercises(String csvLines) =>
      csvLines.split('\n').any((line) {
        if (_summary.hasMatch(line.trim())) return false;
        final cells = line.split(',');
        return cells.any(_setsInText.hasMatch) ||
            cells.any(_isName) && cells.any(_amount.hasMatch);
      });

  static bool _isDayHeader(String firstCell, Iterable<String> otherCells) {
    final match = _dayHeader.firstMatch(firstCell);
    if (match == null) return false;
    if (match.end == firstCell.length) return true;
    if (_exerciseName.hasMatch(firstCell)) return false;
    return RegExp(r'\d$').hasMatch(match[0]!) ||
        RegExp(r'\bday\b', caseSensitive: false).hasMatch(firstCell) ||
        !_prescribesSets(otherCells);
  }

  static String? _dayInWeekRow(String afterWeek, List<String> otherCells) => [
    afterWeek.replaceFirst(RegExp(r'^\W+'), ''),
    ...otherCells.take(1),
  ].map((cell) => cell.trim()).firstWhereOrNull(_dayInWeek.hasMatch);

  /// Skips the blank cells that a merged week or day leaves in the rows below.
  static List<String> _withoutMergedCells(List<String> cells) {
    final filled = cells.skipWhile((cell) => cell.trim().isEmpty).toList();
    bool marks(String cell) => _marker.hasMatch(cell.trim());
    return filled.where(marks).length == 1 && marks(filled.first)
        ? filled
        : cells;
  }

  static List<RawDaySegment> segment(String csv) => split(csv).days;

  /// The sessions of [csv] and the number of weeks it names.
  static ({List<RawDaySegment> days, int weeks}) split(String csv) {
    final segments = <RawDaySegment>[];
    final currentLines = <String>[];
    var (weekIdx, dayIdx, dayLabel) = (-1, -1, '');
    int? weekNumber;
    var lastDayNumber = 0;
    var hasNamelessTargets = false;
    var hasExerciseRows = false;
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
          !_mayHoldExercises(currentLines.join('\n'));
      if (isNote) {
        dayIdx--;
      } else if (dayIdx >= 0 && currentLines.isNotEmpty) {
        segments.add(
          RawDaySegment(
            weekIdx: weekIdx < 0 ? 0 : weekIdx,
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
      if (weekIdx < 0) {
        segments.removeWhere((title) => !_mayHoldExercises(title.csvLines));
      }
      weekIdx++;
      (weekNumber, dayIdx, dayLabel, lastDayNumber) = (number, -1, '', 0);
    }

    /// A lower day number after the same week number starts another block.
    void startDay(String label, {bool repeatsWeek = false}) {
      final number = int.tryParse(_dayNumber.firstMatch(label)?[1] ?? '');
      if (number != null) {
        if (repeatsWeek && number <= lastDayNumber) startWeek(weekNumber!);
        lastDayNumber = number;
      }
      if (dayIdx < 0) currentLines.clear();
      flushSegment();
      dayIdx++;
      dayLabel = label;
    }

    var weekRepeated = false;
    for (final line in csv.split('\n')) {
      final cells = _withoutMergedCells(line.split(','));
      final firstCell = cells.first.trim();
      final otherCells = cells.sublist(1);

      if (_weekHeader.firstMatch(firstCell) case final week?) {
        final number = int.parse(week[1]!);
        weekRepeated = number == weekNumber;
        if (!weekRepeated) startWeek(number);
        final afterWeek = firstCell.substring(week.end);
        final day = _dayInWeekRow(afterWeek, otherCells);
        if (day != null) {
          if (dayIdx < 0 || day != dayLabel) {
            startDay(day, repeatsWeek: weekRepeated);
            isDayFromWeekRow = true;
          }
          currentLines.add(line);
        } else if (otherCells.any(_isName)) {
          currentLines.add(line);
          hasExerciseRows |= _mayHoldExercises(line);
        } else if (_prescribesSets(otherCells)) {
          hasNamelessTargets = true;
        } else if (weekRepeated &&
            (dayLabel.isEmpty || isDayFromWeekRow) &&
            _mayHoldExercises(currentLines.join('\n'))) {
          final workout = _workoutName.firstMatch(afterWeek)?[2];
          if (workout != null || !afterWeek.contains(RegExp(r'\w'))) {
            flushSegment();
            startDay(workout ?? '');
            isDayFromWeekRow = true;
          }
        }
        continue;
      }

      if (_isDayHeader(firstCell, otherCells)) {
        if (isDayFromWeekRow &&
            !_rest.hasMatch(dayLabel) &&
            !_mayHoldExercises(currentLines.join('\n'))) {
          currentLines.clear();
          dayIdx--;
        }
        startDay(firstCell, repeatsWeek: weekRepeated);
        weekRepeated = false;
      }
      if (dayIdx >= 0 || weekIdx >= 0) currentLines.add(line);
      hasExerciseRows |= weekIdx >= 0 && _mayHoldExercises(line);
    }
    flushSegment();

    final isExerciseTable =
        hasNamelessTargets &&
        !hasExerciseRows &&
        segments.every((day) => day.label.isEmpty);
    if (segments.isEmpty || isExerciseTable) {
      return (
        days: [RawDaySegment(weekIdx: 0, dayIdx: 0, label: '', csvLines: csv)],
        weeks: 0,
      );
    }
    return (days: _alignDays(segments), weeks: weekIdx + 1);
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
