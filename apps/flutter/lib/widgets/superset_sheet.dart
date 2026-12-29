import 'package:flutter/material.dart';

import '../providers.dart';
import '../theme/groups.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_list.dart';
import '../theme/tokens.dart';

class SupersetSheet extends StatelessWidget {
  const SupersetSheet({
    super.key,
    required this.exerciseName,
    required this.items,
    required this.choices,
    required this.onChoose,
  });

  final String exerciseName;
  final List<ExerciseSlotWithExercise> items;
  final List<ExerciseSlotWithExercise> choices;
  final ValueChanged<String> onChoose;

  String? _position(ExerciseSlotWithExercise item) {
    final repeats = items.where((other) => other.exerciseId == item.exerciseId);
    return repeats.length < 2
        ? null
        : 'Exercise ${items.indexOf(item) + 1} in this workout';
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: MediaQuery.textScalerOf(context).scale(8),
      children: [
        Semantics(
          header: true,
          child: Text(
            'Superset $exerciseName with',
            style: SGText.display(20, color: p.text),
          ),
        ),
        Text(
          'For this workout only. Your plan stays the same.',
          style: SGText.body(14, color: p.textDim),
        ),
        for (final item in choices)
          SGListItem(
            leading: SGGroupDot(MuscleGroupX.fromString(item.group), size: 6),
            title: item.name,
            subtitle: _position(item),
            onTap: () {
              Navigator.pop(context);
              onChoose(item.slot.id);
            },
          ),
      ],
    );
  }
}
