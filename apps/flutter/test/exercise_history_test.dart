import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/models/exercise_history.dart';

ExerciseHistorySession _session(
  int week,
  double kg, {
  bool deload = false,
  bool active = true,
  int day = 1,
}) {
  final date = DateTime(2026, 10, 5 + week * 7 + day);
  return ExerciseHistorySession(
    SessionLog(
      id: 'session-$week-$day',
      mesocycleId: 'block',
      weekIdx: week,
      dayIdx: day,
    ),
    Mesocycle(
      id: 'block',
      name: 'Block',
      startDate: DateTime(2026, 10, 5),
      isActive: active,
      numWeeks: 5,
      deloadWeeks: deload ? '$week' : '',
    ),
    [
      SetEntry(
        id: 'set-$week-$day',
        sessionId: 'session-$week-$day',
        exerciseId: 'squat',
        setIndex: 0,
        done: true,
        weight: kg,
        reps: 6,
        rir: 2,
        loggedAt: date,
      ),
    ],
  );
}

void main() {
  final now = DateTime(2026, 11, 12);

  test('e1RM uses RIR and excludes a deload while heaviest retains it', () {
    final sessions = [_session(0, 100), _session(1, 120, deload: true)];
    final strength = historySeries(
      sessions,
      HistoryMetric.e1rm,
      HistoryRange.all,
      now,
    );
    final heaviest = historySeries(
      sessions,
      HistoryMetric.heaviest,
      HistoryRange.all,
      now,
    );
    expect(strength.single.value, closeTo(126.67, .01));
    expect(heaviest.last, (
      date: sessions.last.date,
      value: 120.0,
      deload: true,
    ));
  });

  test(
    'sets and volume group by local Monday and respect current plan scope',
    () {
      final sessions = [
        _session(0, 100),
        _session(0, 80, day: 3),
        _session(1, 50, active: false),
      ];
      expect(
        historySeries(
          sessions,
          HistoryMetric.sets,
          HistoryRange.block,
          now,
        ).single.value,
        2,
      );
      final volume = historySeries(
        sessions,
        HistoryMetric.volume,
        HistoryRange.all,
        now,
      );
      expect(volume.first.date, DateTime(2026, 10, 5));
      expect(volume.map((p) => p.value), [1080, 300]);
    },
  );

  test(
    'strength trend reports stalled after three recent weeks below prior best',
    () {
      final sessions = [
        _session(0, 100),
        _session(1, 95),
        _session(2, 90),
        _session(3, 90),
      ];
      final series = historySeries(
        sessions,
        HistoryMetric.e1rm,
        HistoryRange.all,
        now,
      );
      expect(historyStalled(series), isTrue);
      expect(historyChange(series), -10);
      expect(historyStalled(series.take(3).toList()), isFalse);
    },
  );
}
