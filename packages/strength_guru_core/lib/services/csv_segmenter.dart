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
}

class CsvSegmenter {
  static final _weekHeader = RegExp(r'^\s*Week\s*\d+', caseSensitive: false);
  static final _dayNumber = RegExp(r'^DAY\s*(\d+)', caseSensitive: false);
  static final _dayHeader = RegExp(
    r'^(DAY\s*\d+|REST\s*DAY|UPPER|LOWER|FULL\s*BODY|PUSH|PULL|LEGS)',
    caseSensitive: false,
  );

  static final _exerciseName = RegExp(
    r'^(push|pull)[\s-]?(ups?|downs?|overs?|press|throughs?|aparts?)\b',
    caseSensitive: false,
  );
  static final _setsOrReps = RegExp(r'^\s*"?\d{1,3}(\s*[-–]\s*\d{1,3})?"?\s*$');
  static final _setsByReps = RegExp(r'^\s*"?\d+\s*[x×]\s*\d+');

  static bool _prescribesSets(Iterable<String> cells) =>
      cells.any(_setsByReps.hasMatch) ||
      cells.where(_setsOrReps.hasMatch).length > 1;

  static bool _isDayHeader(String firstCell, Iterable<String> otherCells) {
    final match = _dayHeader.firstMatch(firstCell);
    if (match == null) return false;
    if (match.end == firstCell.length) return true;
    if (_exerciseName.hasMatch(firstCell)) return false;
    return RegExp(r'\d$').hasMatch(match[0]!) ||
        RegExp(r'\bday\b', caseSensitive: false).hasMatch(firstCell) ||
        !_prescribesSets(otherCells);
  }

  static int weekCount(String csv) => csv
      .split('\n')
      .where((line) => _weekHeader.hasMatch(line.split(',').first.trim()))
      .length;

  static List<RawDaySegment> segment(String csv) {
    final lines = csv.split('\n');
    final segments = <RawDaySegment>[];

    int weekIdx = -1;
    int dayIdx = -1;
    String dayLabel = '';
    final currentLines = <String>[];
    bool foundAnyMarker = false;

    void flushSegment() {
      if (dayIdx < 0 &&
          weekIdx >= 0 &&
          currentLines.any((line) => line.contains(RegExp(r'\d')))) {
        dayIdx = 0;
        dayLabel = '';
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

    for (final line in lines) {
      final cells = line.split(',');
      final firstCell = cells.first.trim();

      if (_weekHeader.hasMatch(firstCell)) {
        flushSegment();
        weekIdx++;
        dayIdx = -1;
        foundAnyMarker = true;
        continue;
      }

      if (_isDayHeader(firstCell, cells.skip(1))) {
        if (dayIdx < 0) currentLines.clear();
        flushSegment();
        dayIdx++;
        dayLabel = firstCell;
        foundAnyMarker = true;
        // Include the header line in the segment so the LLM sees the day label
        currentLines.add(line);
        continue;
      }

      if (dayIdx >= 0 || weekIdx >= 0) currentLines.add(line);
    }

    flushSegment();

    if (!foundAnyMarker || segments.isEmpty) {
      return [RawDaySegment(weekIdx: 0, dayIdx: 0, label: '', csvLines: csv)];
    }

    return _alignNumberedDays(segments);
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
    final numbersContinue =
        weeksWithNumbers.length > 1 &&
        numbers.isSorted((a, b) => a - b) &&
        numbers.toSet().length == numbers.length &&
        (numbers.last > 7 || numbers.last - numbers.first < numbers.length);
    if (order.length > 7 || numbersContinue) return segments;
    return [
      for (final (index, segment) in segments.indexed)
        RawDaySegment(
          weekIdx: segment.weekIdx,
          dayIdx: order.indexOf(places[index]),
          label: segment.label,
          csvLines: segment.csvLines,
        ),
    ];
  }
}
