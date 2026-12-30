import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:strength_guru_core/sync/storage.dart';

import '../db/database.dart';

typedef ProjectedSession = ({String mesoId, int weekIdx, int dayIdx});

typedef ProjectionUpdate = ({
  bool replaced,
  Set<String> tables,
  Set<ProjectedSession> sessions,
});

class BrowserTrainingProjection {
  BrowserTrainingProjection(this.db);

  final AppDatabase db;
  Map<String, Map<String, Map<String, dynamic>>> _projectedTables = {};
  String? _projectedEpoch;

  Future<ProjectionUpdate?> apply(
    Map<String, dynamic> tables,
    String? epoch,
  ) async {
    final incoming = {
      for (final entry in trainingKeys.entries)
        entry.key: {
          for (final row
              in (tables[entry.key] as List).cast<Map<String, dynamic>>())
            jsonEncode([for (final column in entry.value) row[column]]): row,
        },
    };
    final removed = <String, List<Map<String, dynamic>>>{};
    final upserted = <String, List<Map<String, dynamic>>>{};
    final parkedSessionIds = <String>[];
    final sessions = <ProjectedSession>{};
    final changed = <String>{};
    for (final table in trainingKeys.keys) {
      final previous =
          _projectedTables[table] ?? const <String, Map<String, dynamic>>{};
      final next = incoming[table]!;
      final deletedRows = [
        for (final row in previous.entries)
          if (!next.containsKey(row.key)) row.value,
      ];
      final changedRows = [
        for (final row in next.entries)
          if (!const MapEquality<String, dynamic>().equals(
            previous[row.key],
            row.value,
          ))
            row,
      ];
      if (deletedRows.isEmpty && changedRows.isEmpty) continue;
      changed.add(table);
      removed[table] = deletedRows;
      upserted[table] = [for (final row in changedRows) row.value];
      if (table == 'session_logs') {
        for (final row in deletedRows) {
          sessions.add(_projectedSession(row));
        }
        for (final row in changedRows) {
          sessions.add(_projectedSession(row.value));
          if (previous[row.key] case final Map<String, dynamic> oldRow) {
            sessions.add(_projectedSession(oldRow));
            parkedSessionIds.add(oldRow['id'] as String);
          }
        }
      }
    }
    if (changed.isNotEmpty) {
      await db.batch((batch) async {
        for (final table in changed.toList().reversed) {
          final keys = trainingKeys[table]!;
          for (final previous in removed[table]!) {
            batch.customStatement(
              'DELETE FROM "$table" WHERE ${keys.map((key) => '"$key" = ?').join(' AND ')}',
              [for (final key in keys) previous[key]],
            );
          }
        }
        for (final id in parkedSessionIds) {
          batch.customStatement(
            'UPDATE session_logs SET day_idx = -1 - rowid WHERE id = ?',
            [id],
          );
        }
        for (final table in changed) {
          await upsertRawRows(db, batch, table, upserted[table]!);
        }
      });
    }
    final replaced = _projectedTables.isEmpty || _projectedEpoch != epoch;
    _projectedTables = incoming;
    _projectedEpoch = epoch;
    if (!replaced && changed.isEmpty) return null;
    return (
      replaced: replaced,
      tables: replaced ? trainingKeys.keys.toSet() : changed,
      sessions: sessions,
    );
  }

  ProjectedSession _projectedSession(Map<String, dynamic> row) => (
    mesoId: row['mesocycle_id'] as String,
    weekIdx: row['week_idx'] as int,
    dayIdx: row['day_idx'] as int,
  );
}
