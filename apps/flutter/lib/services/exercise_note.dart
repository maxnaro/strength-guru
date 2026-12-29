import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:strength_guru_core/services/supersets.dart';

import '../providers.dart';

final exerciseNoteProvider = StreamProvider.family<String, String>((
  ref,
  exerciseId,
) {
  final db = ref.watch(dbProvider);
  return (db.select(db.settings)
        ..where((row) => row.key.equals(exerciseNoteKey(exerciseId))))
      .watchSingleOrNull()
      .map((row) => row?.value ?? '');
});
