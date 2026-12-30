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
  static final _numberedDay = RegExp(r'^\W*(DAY\s*\d+)', caseSensitive: false);
  static final _rest = RegExp(
    r'^(rest(\s*day)?|off|recovery)\b',
    caseSensitive: false,
  );
  static final _setsOrReps = RegExp(
    r'^\s*"?(\d{1,3}(\s*[-–]\s*\d{1,3})?\+?\s*(reps?|s|secs?|seconds?|mins?|minutes?|m)?|amrap)"?\s*$',
    caseSensitive: false,
  );
  static final _setsByReps = RegExp(r'\b\d+\s*[x×]\s*\d+');

  static bool _prescribesSets(Iterable<String> cells) =>
      cells.any(_setsByReps.hasMatch) ||
      cells.where(_setsOrReps.hasMatch).length > 1;

  static bool prescribesExercises(String csvLines) =>
      csvLines.split('\n').any((line) => _prescribesSets(line.split(',')));

  static bool _isDayHeader(String firstCell, Iterable<String> otherCells) {
    final match = _dayHeader.firstMatch(firstCell);
    if (match == null) return false;
    if (match.end == firstCell.length) return true;
    if (_exerciseName.hasMatch(firstCell)) return false;
    return RegExp(r'\d$').hasMatch(match[0]!) ||
        RegExp(r'\bday\b', caseSensitive: false).hasMatch(firstCell) ||
        !_prescribesSets(otherCells);
  }

  /// The day named in a week row, as in "Week 1 Day 2" or "Week 1,Upper,Row".
  static String? _dayInWeekRow(String afterWeek, List<String> otherCells) {
    final numbered = _numberedDay.firstMatch(afterWeek)?[1];
    if (numbered != null || otherCells.isEmpty) return numbered;
    final cell = otherCells.first.trim();
    if (_numberedDay.hasMatch(cell)) return cell;
    final named =
        _dayHeader.stringMatch(cell) == cell &&
        _prescribesSets(otherCells.skip(1));
    return named ? cell : null;
  }

  static List<RawDaySegment> segment(String csv) => split(csv).days;

  /// The sessions of [csv] and the number of weeks it names.
  static ({List<RawDaySegment> days, int weeks}) split(String csv) {
    final segments = <RawDaySegment>[];
    final currentLines = <String>[];
    var (weekIdx, dayIdx, dayLabel) = (-1, -1, '');
    int? weekNumber;

    void flushSegment() {
      if (dayIdx < 0 &&
          weekIdx >= 0 &&
          prescribesExercises(currentLines.join('\n'))) {
        (dayIdx, dayLabel) = (0, '');
      }
      if (dayIdx >= 0 && currentLines.isNotEmpty) {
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
    }

    void startWeek(int number) {
      flushSegment();
      if (weekIdx < 0) {
        segments.removeWhere((title) => !prescribesExercises(title.csvLines));
      }
      weekIdx++;
      (weekNumber, dayIdx) = (number, -1);
    }

    void startDay(String label) {
      if (dayIdx < 0) currentLines.clear();
      flushSegment();
      dayIdx++;
      dayLabel = label;
    }

    for (final line in csv.split('\n')) {
      final cells = line.split(',');
      final firstCell = cells.first.trim();
      final otherCells = cells.sublist(1);

      if (_weekHeader.firstMatch(firstCell) case final week?) {
        final number = int.parse(week[1]!);
        if (number != weekNumber) startWeek(number);
        final day = _dayInWeekRow(firstCell.substring(week.end), otherCells);
        if (day != null && (dayIdx < 0 || day != dayLabel)) startDay(day);
        if (day != null || _prescribesSets(otherCells)) currentLines.add(line);
        continue;
      }

      if (_isDayHeader(firstCell, otherCells)) startDay(firstCell);
      if (dayIdx >= 0 || weekIdx >= 0) currentLines.add(line);
    }
    flushSegment();

    if (segments.isEmpty) {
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
