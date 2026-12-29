import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:strength_guru_core/services/supersets.dart';

import '../db/database.dart';
import '../db/queries.dart';
import '../providers.dart';

class DaySupersets {
  const DaySupersets({this.planned = const [], this.today});

  final Supersets planned;
  final Supersets? today;

  Supersets get groups => today ?? planned;

  Future<void> join(
    AppDatabase db,
    DayKey day,
    String slotId,
    String joining,
  ) => _save(db, day, joinSuperset(groups, slotId, joining));

  Future<void> undo(AppDatabase db, DayKey day, String slotId) =>
      _save(db, day, undoSuperset(groups, planned, slotId));

  Future<void> _save(AppDatabase db, DayKey day, Supersets groups) {
    final followsPlan = const UnorderedIterableEquality<List<String>>(
      ListEquality(),
    ).equals(groups, planned);
    return db.setWorkoutSupersets(
      day.mesoId,
      day.weekIdx,
      day.dayIdx,
      followsPlan ? null : groups,
    );
  }
}

final daySupersetsProvider = StreamProvider.family<DaySupersets, DayKey>((
  ref,
  day,
) {
  final db = ref.watch(dbProvider);
  final planned = supersetsKey(day.mesoId, day.dayIdx);
  final today = workoutSupersetsKey(day.mesoId, day.weekIdx, day.dayIdx);
  return (db.select(
    db.settings,
  )..where((row) => row.key.isIn([planned, today]))).watch().map((rows) {
    final stored = {for (final row in rows) row.key: row.value};
    return DaySupersets(
      planned: decodeSupersets(stored[planned]),
      today: stored.containsKey(today) ? decodeSupersets(stored[today]) : null,
    );
  });
});
