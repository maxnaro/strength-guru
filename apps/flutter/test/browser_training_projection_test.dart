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
}
