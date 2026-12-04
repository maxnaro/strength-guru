import 'dart:math';

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../db/database.dart';
import '../models/exercise_history.dart';
import '../models/workout_route.dart';
import '../providers.dart';

typedef _Exercise = ({
  Exercise exercise,
  List<ExerciseHistorySession> sessions,
});

final _historyProvider = StreamProvider<List<_Exercise>>((ref) {
  final db = ref.watch(dbProvider);
  final query =
      db.select(db.setEntries).join([
          innerJoin(
            db.sessionLogs,
            db.sessionLogs.id.equalsExp(db.setEntries.sessionId),
          ),
          innerJoin(
            db.exercises,
            db.exercises.id.equalsExp(db.setEntries.exerciseId),
          ),
          innerJoin(
            db.mesocycles,
            db.mesocycles.id.equalsExp(db.sessionLogs.mesocycleId),
          ),
        ])
        ..where(
          db.setEntries.done.equals(true) & db.setEntries.loggedAt.isNotNull(),
        )
        ..orderBy([OrderingTerm.desc(db.setEntries.loggedAt)]);
  return query.watch().map((rows) {
    final exercises = <String, _Exercise>{};
    final sessions = <(String, String), ExerciseHistorySession>{};
    for (final row in rows) {
      final exercise = row.readTable(db.exercises);
      final record = exercises.putIfAbsent(
        exercise.id,
        () => (exercise: exercise, sessions: <ExerciseHistorySession>[]),
      );
      final session = row.readTable(db.sessionLogs);
      final result = sessions.putIfAbsent((exercise.id, session.id), () {
        final result = ExerciseHistorySession(
          session,
          row.readTable(db.mesocycles),
          <SetEntry>[],
        );
        record.sessions.add(result);
        return result;
      });
      result.sets.add(row.readTable(db.setEntries));
    }
    return exercises.values.toList();
  });
});

class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({
    super.key,
    required this.route,
    required this.onNavigate,
  });

  final WorkoutRoute route;
  final void Function(Uri) onNavigate;

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  String _search = '';
  HistoryMetric _metric = HistoryMetric.e1rm;
  HistoryRange _range = HistoryRange.nineWeeks;

  @override
  Widget build(BuildContext context) {
    final history = ref.watch(_historyProvider);
    final detail = widget.route.exerciseId;
    return Scaffold(
      appBar: AppBar(
        title: const Text('History'),
        leading: detail == null
            ? null
            : BackButton(
                onPressed: () => widget.onNavigate(Uri(path: '/history')),
              ),
        automaticallyImplyLeading: false,
      ),
      body: history.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('$error')),
        data: (exercises) {
          if (detail == null) return _index(exercises);
          final exercise = exercises
              .where((x) => x.exercise.id == detail)
              .firstOrNull;
          return exercise == null
              ? const Center(child: Text('Exercise history unavailable.'))
              : _detail(exercise);
        },
      ),
    );
  }

  Widget _index(List<_Exercise> exercises) {
    final now = DateTime.now();
    final query = _search.trim().toLowerCase();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 90),
      children: [
        TextFormField(
          initialValue: _search,
          decoration: const InputDecoration(labelText: 'Search exercises'),
          onChanged: (text) => setState(() => _search = text),
        ),
        if (exercises.isEmpty)
          const ListTile(title: Text('Log a set to start your history.')),
        for (final exercise in exercises)
          if (exercise.exercise.name.toLowerCase().contains(query))
            _indexRow(exercise, now),
        if (exercises.isNotEmpty &&
            exercises.every(
              (e) => !e.exercise.name.toLowerCase().contains(query),
            ))
          const ListTile(title: Text('No exercises found.')),
      ],
    );
  }

  Widget _indexRow(_Exercise item, DateTime now) {
    final series = historySeries(
      item.sessions,
      HistoryMetric.e1rm,
      HistoryRange.nineWeeks,
      now,
    );
    final latest =
        series.lastOrNull?.value ??
        historySeries(
          item.sessions,
          HistoryMetric.e1rm,
          HistoryRange.all,
          now,
        ).lastOrNull?.value;
    final change = historyChange(series);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(item.exercise.name),
      subtitle: Text(
        [
          item.exercise.group,
          if (latest != null) '${_number(latest)} kg e1RM',
          if (change != null) _percent(change),
          if (historyStalled(series)) 'Stalled',
        ].join(' · '),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () {
        setState(() {
          _metric = HistoryMetric.e1rm;
          _range = HistoryRange.nineWeeks;
        });
        widget.onNavigate(Uri(pathSegments: ['', 'history', item.exercise.id]));
      },
    );
  }

  Widget _detail(_Exercise item) {
    final points = historySeries(
      item.sessions,
      _metric,
      _range,
      DateTime.now(),
    );
    final newest = points.lastOrNull?.value;
    final change = historyChange(points);
    final date = DateFormat.yMMMd();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 90),
      children: [
        Text(
          item.exercise.name,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        Wrap(
          spacing: 16,
          children: [
            DropdownButton<HistoryMetric>(
              value: _metric,
              onChanged: (metric) => setState(() => _metric = metric!),
              items: [
                for (final metric in HistoryMetric.values)
                  DropdownMenuItem(value: metric, child: Text(metric.label)),
              ],
            ),
            DropdownButton<HistoryRange>(
              value: _range,
              onChanged: (range) => setState(() => _range = range!),
              items: [
                for (final range in HistoryRange.values)
                  DropdownMenuItem(value: range, child: Text(range.label)),
              ],
            ),
          ],
        ),
        if (newest == null)
          const ListTile(title: Text('No entries in this range.'))
        else ...[
          Text(
            'Latest ${_number(newest)}${_metric.unit} · '
            'Best ${_number(points.map((p) => p.value).reduce(max))}${_metric.unit}'
            '${change == null ? '' : ' · ${_percent(change)}'}',
          ),
          Semantics(
            image: true,
            label:
                '${_metric.label} from ${date.format(points.first.date)} to '
                '${date.format(points.last.date)}, ${points.length} data points',
            child: SizedBox(
              height: 160,
              child: CustomPaint(
                painter: _HistoryChart(
                  points,
                  _metric,
                  Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
          ),
        ],
        for (final session in item.sessions)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(date.format(session.date)),
            subtitle: Text(
              '${session.meso.name} · ${session.sets.length} '
              '${session.sets.length == 1 ? 'set' : 'sets'}'
              '${session.deload ? ' · Deload' : ''}\n'
              '${session.sets.map((set) => '${_number(set.weight ?? 0)} kg × ${set.reps ?? 0}').join(' · ')}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => widget.onNavigate(
              WorkoutRoute.session(
                DayKey(
                  session.meso.id,
                  session.session.weekIdx,
                  session.session.dayIdx,
                ),
              ),
            ),
          ),
      ],
    );
  }

  static String _number(double value) => NumberFormat('0.#').format(value);
  static String _percent(int value) => '${value > 0 ? '+' : ''}$value%';
}

class _HistoryChart extends CustomPainter {
  const _HistoryChart(this.points, this.metric, this.color);

  final List<HistoryPoint> points;
  final HistoryMetric metric;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 12.0;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2;
    final first = points.first.date.millisecondsSinceEpoch;
    final elapsed = max(1, points.last.date.millisecondsSinceEpoch - first);
    final bars = metric == HistoryMetric.volume || metric == HistoryMetric.sets;
    final smallest = bars ? 0.0 : points.map((p) => p.value).reduce(min);
    final spread = max(1.0, points.map((p) => p.value).reduce(max) - smallest);
    Offset? previous;
    for (final point in points) {
      final pointOffset = Offset(
        points.length == 1
            ? size.width / 2
            : pad +
                  (size.width - 2 * pad) *
                      (point.date.millisecondsSinceEpoch - first) /
                      elapsed,
        size.height -
            pad -
            (size.height - 2 * pad) * (point.value - smallest) / spread,
      );
      paint.color = point.deload ? color.withValues(alpha: 0.45) : color;
      if (bars) {
        final halfWidth = min(12.0, (size.width - 2 * pad) / points.length / 3);
        canvas.drawRect(
          Rect.fromLTRB(
            pointOffset.dx - halfWidth,
            pointOffset.dy,
            pointOffset.dx + halfWidth,
            size.height - pad,
          ),
          paint,
        );
      } else {
        if (previous != null) {
          if (metric == HistoryMetric.heaviest) {
            final corner = Offset(pointOffset.dx, previous.dy);
            canvas.drawLine(previous, corner, paint);
            canvas.drawLine(corner, pointOffset, paint);
          } else {
            canvas.drawLine(previous, pointOffset, paint);
          }
        }
        canvas.drawCircle(pointOffset, 4, paint);
      }
      previous = pointOffset;
    }
  }

  @override
  bool shouldRepaint(_HistoryChart oldDelegate) =>
      points != oldDelegate.points ||
      metric != oldDelegate.metric ||
      color != oldDelegate.color;
}
