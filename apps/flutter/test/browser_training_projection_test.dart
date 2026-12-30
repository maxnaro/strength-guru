import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/services/browser_training_projection.dart';
import 'package:strength_guru/services/weekly_review.dart';
import 'package:strength_guru/theme/groups.dart';
import 'package:strength_guru_core/sync/storage.dart';

Map<String, dynamic> snapshot({double? weight, int day = 0}) => {
  for (final table in trainingKeys.keys) table: <Map<String, dynamic>>[],
  'mesocycles': [
    {'id': 'meso', 'name': 'Program', 'start_date': 0},
  ],
  'exercises': [
    {'id': 'exercise', 'name': 'Bench press', 'group': 'chest'},
  ],
  'session_logs': <Map<String, dynamic>>[
    if (weight != null)
      {'id': 'session', 'mesocycle_id': 'meso', 'week_idx': 0, 'day_idx': day},
  ],
  'set_entries': <Map<String, dynamic>>[
    if (weight != null)
      {
        'id': 'set',
        'session_id': 'session',
        'exercise_id': 'exercise',
        'set_index': 0,
        'weight': weight,
      },
  ],
};

void main() {
  test(
    'weekly volume counts a replayed offline set once and reflects edits',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final projection = BrowserTrainingProjection(db);
      for (final weight in [80.0, 85.0, 85.0]) {
        final data = snapshot(weight: weight);
        data['set_entries'].single['done'] = 1;
        await projection.apply(data, 'original');
        final meso = await db.select(db.mesocycles).getSingle();
        final review = await loadWeeklyReview(db, meso, 0);
        expect(review.byGroup[MuscleGroup.chest], (planned: 0, completed: 1));
        expect(
          review.completedByGroup[MuscleGroup.chest]!.single.weight,
          weight,
        );
      }
    },
  );

  test(
    'first set refreshes its session; edits refresh set entries only',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final projection = BrowserTrainingProjection(db);

      final initialized = (await projection.apply(snapshot(), 'original'))!;
      expect(initialized.replaced, isTrue);
      expect(initialized.tables, trainingKeys.keys.toSet());

      final created = (await projection.apply(
        snapshot(weight: 80),
        'original',
      ))!;
      expect(created.replaced, isFalse);
      expect(created.tables, {'session_logs', 'set_entries'});
      expect(created.sessions, {(mesoId: 'meso', weekIdx: 0, dayIdx: 0)});

      final edited = (await projection.apply(
        snapshot(weight: 85),
        'original',
      ))!;
      expect(edited.replaced, isFalse);
      expect(edited.tables, {'set_entries'});
      expect(edited.sessions, isEmpty);
      expect((await db.select(db.setEntries).getSingle()).weight, 85);
      expect(await projection.apply(snapshot(weight: 85), 'original'), isNull);

      final replaced = (await projection.apply(
        snapshot(weight: 85),
        'restored',
      ))!;
      expect(replaced.replaced, isTrue);
      expect(replaced.tables, trainingKeys.keys.toSet());
    },
  );

  test('moving or deleting a session refreshes every affected day', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final projection = BrowserTrainingProjection(db);
    await projection.apply(snapshot(weight: 80), 'original');

    final moved = (await projection.apply(
      snapshot(weight: 80, day: 1),
      'original',
    ))!;
    expect(moved.tables, {'session_logs'});
    expect(moved.sessions, {
      (mesoId: 'meso', weekIdx: 0, dayIdx: 0),
      (mesoId: 'meso', weekIdx: 0, dayIdx: 1),
    });

    final deleted = (await projection.apply(snapshot(), 'original'))!;
    expect(deleted.tables, {'session_logs', 'set_entries'});
    expect(deleted.sessions, {(mesoId: 'meso', weekIdx: 0, dayIdx: 1)});
  });

  test('exchanging days keeps sets and allows a following apply', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final projection = BrowserTrainingProjection(db);

    Map<String, dynamic> pair(int firstDay, int secondDay) => {
      for (final table in trainingKeys.keys) table: <Map<String, dynamic>>[],
      'mesocycles': [
        {'id': 'meso', 'name': 'Program', 'start_date': 0},
      ],
      'exercises': [
        {'id': 'exercise', 'name': 'Bench press', 'group': 'chest'},
      ],
      'session_logs': [
        {'id': 'a', 'mesocycle_id': 'meso', 'week_idx': 0, 'day_idx': firstDay},
        {
          'id': 'b',
          'mesocycle_id': 'meso',
          'week_idx': 0,
          'day_idx': secondDay,
        },
      ],
      'set_entries': [
        {
          'id': 'set-a',
          'session_id': 'a',
          'exercise_id': 'exercise',
          'set_index': 0,
          'weight': 80.0,
        },
        {
          'id': 'set-b',
          'session_id': 'b',
          'exercise_id': 'exercise',
          'set_index': 0,
          'weight': 90.0,
        },
      ],
    };

    await projection.apply(pair(0, 1), 'original');
    final swapped = (await projection.apply(pair(1, 0), 'original'))!;
    expect(swapped.tables, {'session_logs'});
    expect(swapped.sessions, {
      (mesoId: 'meso', weekIdx: 0, dayIdx: 0),
      (mesoId: 'meso', weekIdx: 0, dayIdx: 1),
    });
    expect((await db.select(db.setEntries).get()).map((s) => s.id).toSet(), {
      'set-a',
      'set-b',
    });

    final swappedBack = (await projection.apply(pair(0, 1), 'original'))!;
    expect(swappedBack.tables, {'session_logs'});
    expect((await db.select(db.setEntries).get()).map((s) => s.id).toSet(), {
      'set-a',
      'set-b',
    });
  });

  test(
    'shifting weeks down with the later row first keeps sets and allows a following apply',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final projection = BrowserTrainingProjection(db);

      Map<String, dynamic> shifted(List<(String, int)> rows) => {
        for (final table in trainingKeys.keys) table: <Map<String, dynamic>>[],
        'mesocycles': [
          {'id': 'meso', 'name': 'Program', 'start_date': 0},
        ],
        'exercises': [
          {'id': 'exercise', 'name': 'Bench press', 'group': 'chest'},
        ],
        'session_logs': [
          for (final (id, week) in rows)
            {'id': id, 'mesocycle_id': 'meso', 'week_idx': week, 'day_idx': 0},
        ],
        'set_entries': [
          {
            'id': 'set-w1',
            'session_id': 'w1',
            'exercise_id': 'exercise',
            'set_index': 0,
            'weight': 80.0,
          },
          {
            'id': 'set-w2',
            'session_id': 'w2',
            'exercise_id': 'exercise',
            'set_index': 0,
            'weight': 85.0,
          },
        ],
      };

      await projection.apply(shifted([('w1', 1), ('w2', 2)]), 'original');
      final update = (await projection.apply(
        shifted([('w2', 1), ('w1', 0)]),
        'original',
      ))!;
      expect(update.tables, {'session_logs'});
      expect(update.sessions, {
        (mesoId: 'meso', weekIdx: 0, dayIdx: 0),
        (mesoId: 'meso', weekIdx: 1, dayIdx: 0),
        (mesoId: 'meso', weekIdx: 2, dayIdx: 0),
      });
      expect((await db.select(db.setEntries).get()).map((s) => s.id).toSet(), {
        'set-w1',
        'set-w2',
      });

      final restored = (await projection.apply(
        shifted([('w1', 1), ('w2', 2)]),
        'original',
      ))!;
      expect(restored.tables, {'session_logs'});
      expect((await db.select(db.setEntries).get()).map((s) => s.id).toSet(), {
        'set-w1',
        'set-w2',
      });
    },
  );
}
