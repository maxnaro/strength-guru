import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../providers.dart';
import '../theme/sg_list.dart';
import '../theme/tokens.dart';
import 'set_row_done.dart';

class HistoryDaySets extends ConsumerWidget {
  const HistoryDaySets({super.key, required this.entries, this.header});

  static const title = 'Imported sets';

  final List<SetEntry> entries;
  final Widget? header;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = pal(context);
    final names = {
      for (final exercise in ref.watch(allExercisesProvider).value ?? [])
        exercise.id: exercise.name,
    };
    final byExercise = groupBy(entries, (SetEntry e) => e.exerciseId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: MediaQuery.textScalerOf(context).scale(16) / 2,
      children: [
        header ?? Text(title, style: SGText.display(20, color: p.text)),
        for (final MapEntry(key: id, value: sets) in byExercise.entries)
          SGPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  names[id] ?? 'Exercise',
                  style: SGText.display(16, color: p.text),
                ),
                for (final (index, entry)
                    in sets.sortedBy<num>((e) => e.setIndex).indexed)
                  SetRowDone(setIndex: index, entry: entry, targetRir: 0),
              ],
            ),
          ),
      ],
    );
  }
}
