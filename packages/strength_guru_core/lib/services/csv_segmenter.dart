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

  RawDaySegment _inFirstWeek() => RawDaySegment(
    weekIdx: 0,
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

  static final _date = RegExp(
    r'\b(\d{4}-\d\d?-\d\d?|\d\d?[/.-]\d\d?[/.-]\d{4}'
    r'|((0?\d|1[0-2])/\d\d?|\d\d?/(0?\d|1[0-2]))/(2[4-9]|3\d))\b',
  );

  /// A cell that starts with an amount, other than the length of a plan or an
  /// exercise such as "45 Degree Leg Press".
  static final _amount = RegExp(
    r'^\W*(?!\d+\s*(weeks?|days?)\b)'
    r'(?!\d+[\s°-]*(degrees?|deg|arm|leg|point|board|way|inch|count)\s+[a-z])'
    r'(\d|(amrap|max|failure)\b|(hold|bw|bodyweight)\W*$)',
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

  static bool _isName(String cell) =>
      cell.contains(_letters) && !_amount.hasMatch(cell);

  static bool _mayHoldExercises(String csvLines) =>
      csvLines.split('\n').any((line) {
        if (_summary.hasMatch(line.trim())) return false;
        final cells = line.replaceAll(_date, '').split(',');
        return cells.any(_setsInText.hasMatch) ||
            cells.any(_isName) && cells.any(_amount.hasMatch);
      });

  static bool _isDayHeader(String firstCell, Iterable<String> otherCells) {
    final match = _dayHeader.firstMatch(firstCell);
    if (match == null) return false;
    if (match.end == firstCell.length || _dayInWeek.hasMatch(firstCell)) {
      return true;
    }
    if (_exerciseName.hasMatch(firstCell)) return false;
    return RegExp(r'\d$').hasMatch(match[0]!) ||
        RegExp(r'\bday\b', caseSensitive: false).hasMatch(firstCell) ||
        !_prescribesSets(otherCells);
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

  static List<RawDaySegment> segment(String csv) => split(csv).days;

  /// Counts the weeks up to the last session and the empty ones planned after
  /// it. Lower numbers there belong to a list of notes.
  static int _countWeeks(List<int> weekNumbers, int lastTrained) {
    final trained = weekNumbers.take(lastTrained + 1);
    var (count, highest) = (trained.length, trained.lastOrNull ?? 0);
    for (final number in weekNumbers.skip(count)) {
      if (number > highest) (count, highest) = (count + 1, number);
    }
    return count;
  }

  /// Whether the first weeks are only rows with a note, one below the other, of
  /// which none before the last is a rest week.
  static bool _isWeekList(List<String> rows) {
    final weeks = rows.map(_weekHeader.firstMatch).nonNulls.toList();
    if (weeks.length != rows.length) return false;
    final numbers = [for (final week in weeks) int.parse(week[1]!)];
    final notes = [
      for (final (index, row) in rows.indexed)
        row.substring(weeks[index].end).replaceFirst(RegExp(r'^\W+'), ''),
    ];
    return numbers.isSorted((a, b) => a - b) &&
        numbers.toSet().length == numbers.length &&
        !notes.any(_isBlank) &&
        !notes
            .take(notes.length - 1)
            .any((note) => _rest.hasMatch(note) || _restInRow.hasMatch(note));
  }

  static bool _isTemplate(
    List<String> lines,
    List<RawDaySegment> segments,
    int weeks,
  ) {
    if (weeks < 2 || segments.any((day) => day.weekIdx != weeks - 1)) {
      return false;
    }
    final rows = lines
        .map((line) => line.replaceFirst(RegExp(r'^[\s,]+'), ''))
        .skipWhile((line) => !_weekHeader.hasMatch(line))
        .take(weeks)
        .toList();
    return _isWeekList(rows) && !segments.first.csvLines.contains(rows.last);
  }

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
  static ({List<RawDaySegment> days, int weeks, bool isTemplate}) split(
    String csv,
  ) {
    final segments = <RawDaySegment>[];
    final currentLines = <String>[];
    var (weekIdx, dayIdx, dayLabel) = (-1, -1, '');
    final weekNumbers = <int>[];
    var lastDayNumber = 0;
    final dayHeaders = <(int, String)>[];
    final targetWeeks = <int>[];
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
      weekNumbers.add(number);
      (dayIdx, dayLabel, lastDayNumber) = (-1, '', 0);
    }

    /// A lower day number after the same week number starts another block.
    void startDay(String label, {bool repeatsWeek = false}) {
      final number = int.tryParse(_dayNumber.firstMatch(label)?[1] ?? '');
      if (number != null) {
        if (repeatsWeek && number <= lastDayNumber) startWeek(weekNumbers.last);
        lastDayNumber = number;
      }
      if (dayIdx < 0) currentLines.clear();
      flushSegment();
      dayIdx++;
      dayLabel = label;
    }

    var weekRepeated = false;
    var hasExercisePerRow = false;
    final lines = csv.split('\n');
    final firstCells = [for (final line in lines) line.split(',').first.trim()];
    final weeksLead = firstCells.any(_weekHeader.hasMatch);
    final daysLead = firstCells.any(_dayNumber.hasMatch);
    for (final (index, line) in lines.indexed) {
      final cells = _withoutMergedCells(
        line.replaceAll(_date, '').split(','),
        weeksLead: weeksLead,
        daysLead: daysLead,
      );
      final firstCell = cells.first.trim();
      final otherCells = cells.sublist(1);

      if (_weekHeader.firstMatch(firstCell) case final week?) {
        final number = int.parse(week[1]!);
        weekRepeated = number == weekNumbers.lastOrNull;
        if (!weekRepeated) startWeek(number);
        final afterWeek = firstCell.substring(week.end);
        final day = _dayInWeekRow(afterWeek, otherCells);
        if (day != null) {
          if (dayIdx < 0 || day.toLowerCase() != dayLabel.toLowerCase()) {
            startDay(day, repeatsWeek: weekRepeated);
            isDayFromWeekRow = true;
          }
          currentLines.add(line);
        } else if (_prescribesSets(otherCells) && !otherCells.any(_isName)) {
          if (targetWeeks.isEmpty) targetsFollowDay = dayHeaders.isNotEmpty;
          targetWeeks.add(number);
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
      if (!repeatsDay && _isDayHeader(firstCell, otherCells)) {
        dayHeaders.add((index, firstCell));
        if (isDayFromWeekRow && _isOnlyHeader(currentLines)) {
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
        segments.every((day) => day.label.isEmpty && day.weekIdx > 0);
    if (segments.isEmpty || isExerciseTable) {
      return (
        days: [RawDaySegment(weekIdx: 0, dayIdx: 0, label: '', csvLines: csv)],
        weeks: 0,
        isTemplate: false,
      );
    }
    final targetsRestart = !targetWeeks.isSorted((a, b) => a < b ? -1 : 1);
    if (targetsFollowDay &&
        targetsRestart &&
        !segments.any((day) => _mayHoldExercises(day.csvLines))) {
      return (days: _tableDays(lines, dayHeaders), weeks: 0, isTemplate: false);
    }
    final weeks = _countWeeks(weekNumbers, segments.last.weekIdx);
    final isTemplate = _isTemplate(lines, segments, weeks);
    return (
      days: _alignDays([
        for (final day in segments) isTemplate ? day._inFirstWeek() : day,
      ]),
      weeks: weeks,
      isTemplate: isTemplate,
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
