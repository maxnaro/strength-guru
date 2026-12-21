import 'package:drift/drift.dart';

import '../db/database.dart';
import 'weekly_review.dart';

typedef BlockRecord = ({Mesocycle block, double score});

/// Compare like exercises by stable ID, including archived blocks and ties.
Future<List<BlockRecord>> blockRecords(
  AppDatabase db,
  String exerciseId,
  TrendMetric metric,
) async {
  final rows =
      await (db.select(db.setEntries).join([
            innerJoin(
              db.sessionLogs,
              db.sessionLogs.id.equalsExp(db.setEntries.sessionId),
            ),
            innerJoin(
              db.mesocycles,
              db.mesocycles.id.equalsExp(db.sessionLogs.mesocycleId),
            ),
          ])..where(
            db.setEntries.done.equals(true) &
                db.setEntries.exerciseId.equals(exerciseId),
          ))
          .get();
  final best = <String, BlockRecord>{};
  for (final row in rows) {
    final block = row.readTable(db.mesocycles);
    final score = metric.value(row.readTable(db.setEntries));
    if (score == null || score <= 0) continue;
    if (score > (best[block.id]?.score ?? 0)) {
      best[block.id] = (block: block, score: score);
    }
  }
  return best.values.toList()
    ..sort((a, b) => b.block.startDate.compareTo(a.block.startDate));
}
