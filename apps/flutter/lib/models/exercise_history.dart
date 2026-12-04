import 'dart:math';

import '../db/database.dart';
import '../util/rep_calc.dart';

enum HistoryMetric {
  e1rm('Est. 1RM'),
  heaviest('Heaviest'),
  volume('Volume'),
  sets('Sets');

  const HistoryMetric(this.label);
  final String label;
  String get unit => this == HistoryMetric.sets ? '' : ' kg';
}

enum HistoryRange {
  nineWeeks('9 weeks'),
  block('Current plan'),
  threeMonths('3 months'),
  year('1 year'),
  all('All');

  const HistoryRange(this.label);
  final String label;
}

class ExerciseHistorySession {
  ExerciseHistorySession(this.session, this.meso, this.sets);

  final SessionLog session;
  final Mesocycle meso;
  final List<SetEntry> sets;

  DateTime get date => sets
      .map((s) => s.loggedAt!)
      .reduce((left, right) => left.isAfter(right) ? left : right)
      .toLocal();

  bool get deload => meso.deloadWeeks.split(',').contains('${session.weekIdx}');
  double get e1rm => sets.fold(0.0, (best, set) {
    final weight = set.weight ?? 0;
    final reps = set.reps ?? 0;
    if (weight <= 0 || reps <= 0) return best;
    return max(best, estimate1Rm(weight, reps, set.rir ?? 0, RepFormula.epley));
  });
}

typedef HistoryPoint = ({DateTime date, double value, bool deload});

DateTime _monday(DateTime date) =>
    DateTime(date.year, date.month, date.day - date.weekday + 1);

List<HistoryPoint> historySeries(
  Iterable<ExerciseHistorySession> sessions,
  HistoryMetric metric,
  HistoryRange range,
  DateTime now,
) {
  final from = switch (range) {
    HistoryRange.nineWeeks => DateTime(
      now.year,
      now.month,
      now.day - 63,
      now.hour,
      now.minute,
      now.second,
      now.millisecond,
      now.microsecond,
    ),
    HistoryRange.threeMonths => now.copyWith(month: now.month - 3),
    HistoryRange.year => now.copyWith(year: now.year - 1),
    _ => null,
  };
  final selected = sessions.where((s) {
    if (range == HistoryRange.block) return s.meso.isActive;
    return from == null || (!s.date.isBefore(from) && !s.date.isAfter(now));
  }).toList()..sort((a, b) => a.date.compareTo(b.date));
  final points = <HistoryPoint>[];
  final byWeek = <DateTime, HistoryPoint>{};
  var heaviest = 0.0;
  for (final s in selected) {
    switch (metric) {
      case HistoryMetric.e1rm:
        if (s.deload) continue;
        final estimate = s.e1rm;
        if (estimate > 0) {
          points.add((date: s.date, value: estimate, deload: false));
        }
      case HistoryMetric.heaviest:
        final weight = s.sets.fold<double>(
          0,
          (value, set) =>
              (set.reps ?? 0) > 0 ? max(value, set.weight ?? 0) : value,
        );
        if (weight <= 0) continue;
        heaviest = max(heaviest, weight);
        points.add((date: s.date, value: heaviest, deload: s.deload));
      case HistoryMetric.volume:
      case HistoryMetric.sets:
        final date = _monday(s.date);
        final previous = byWeek[date];
        final value = metric == HistoryMetric.sets
            ? s.sets.length.toDouble()
            : s.sets.fold<double>(
                0,
                (sum, set) => sum + (set.weight ?? 0) * (set.reps ?? 0),
              );
        byWeek[date] = (
          date: date,
          value: (previous?.value ?? 0) + value,
          deload: s.deload || (previous?.deload ?? false),
        );
    }
  }
  return byWeek.isEmpty ? points : byWeek.values.toList();
}

int? historyChange(List<HistoryPoint> points) {
  if (points.length < 2 || points.first.value == 0) return null;
  return ((points.last.value - points.first.value) / points.first.value * 100)
      .round();
}

bool historyStalled(List<HistoryPoint> points) {
  final byWeek = <DateTime, double>{};
  for (final point in points) {
    final week = _monday(point.date);
    byWeek[week] = max(byWeek[week] ?? 0, point.value);
  }
  final values = byWeek.values.toList();
  if (values.length < 4) return false;
  final split = values.length - 3;
  return values.skip(split).reduce(max) <= values.take(split).reduce(max);
}
