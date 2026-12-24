import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../db/database.dart';
import 'weekly_review.dart';

typedef SessionBest = ({DateTime date, double? estimate, int? reps});

class ExerciseSummary {
  ExerciseSummary(this.exercise, List<SessionBest> sessions)
    : sessions = sessions..sort((a, b) => b.date.compareTo(a.date));

  final Exercise exercise;
  final List<SessionBest> sessions;

  DateTime get lastTrained => sessions.first.date;

  SessionBest? get latestEstimate =>
      sessions.where((session) => session.estimate != null).firstOrNull;

  SessionBest? get latestReps =>
      sessions.where((session) => session.reps != null).firstOrNull;
}

Future<List<ExerciseSummary>> exerciseSummaries(AppDatabase db) async {
  final rows = await (db.select(db.setEntries).join([
    innerJoin(
      db.sessionLogs,
      db.sessionLogs.id.equalsExp(db.setEntries.sessionId),
    ),
    innerJoin(
      db.mesocycles,
      db.mesocycles.id.equalsExp(db.sessionLogs.mesocycleId),
    ),
    innerJoin(
      db.exercises,
      db.exercises.id.equalsExp(db.setEntries.exerciseId),
    ),
  ])..where(db.setEntries.done.equals(true))).get();
  final exercises = <String, Exercise>{};
  final sessions = <String, Map<String, SessionBest>>{};
  for (final row in rows) {
    final set = row.readTable(db.setEntries);
    final session = row.readTable(db.sessionLogs);
    final date =
        (set.loggedAt ?? session.startedAt)?.toLocal() ??
        scheduledDate(
          row.readTable(db.mesocycles).startDate,
          session.weekIdx,
          session.dayIdx,
        );
    exercises[set.exerciseId] = row.readTable(db.exercises);
    (sessions[set.exerciseId] ??= {}).update(
      session.id,
      (best) => _including(best, set, date),
      ifAbsent: () =>
          _including((date: date, estimate: null, reps: null), set, date),
    );
  }
  return [
    for (final MapEntry(key: id, value: bySession) in sessions.entries)
      ExerciseSummary(exercises[id]!, bySession.values.toList()),
  ]..sort((a, b) {
    final recency = b.lastTrained.compareTo(a.lastTrained);
    return recency != 0 ? recency : a.exercise.name.compareTo(b.exercise.name);
  });
}

SessionBest _including(SessionBest best, SetEntry set, DateTime date) => (
  date: date.isAfter(best.date) ? date : best.date,
  estimate: _greater(best.estimate, TrendMetric.estimate.value(set)),
  reps: _greater(best.reps, set.reps),
);

T? _greater<T extends num>(T? a, T? b) =>
    a == null ? b : (b == null ? a : math.max(a, b));
