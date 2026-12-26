import 'package:flutter/foundation.dart';

import '../db/database.dart';
import '../db/default_exercises.dart';
import 'set_target.dart';

class WorkoutActions {
  const WorkoutActions({
    required this.onSelect,
    required this.onDraft,
    required this.onLogSet,
    required this.onAddSet,
    required this.onRemoveSet,
    required this.onCancelEdit,
    required this.onDeleteSet,
    required this.onGuide,
    required this.onSwap,
    required this.onViewProgress,
    required this.onChangeKind,
  });

  final void Function(String slotId, int? setIndex) onSelect;
  final ValueChanged<SetInput> onDraft;
  final Future<void> Function(double? weight, int reps, int rir) onLogSet;
  final VoidCallback onAddSet;
  final VoidCallback onRemoveSet;
  final VoidCallback onCancelEdit;
  final ValueChanged<SetEntry> onDeleteSet;
  final VoidCallback onGuide;
  final VoidCallback onSwap;
  final VoidCallback onViewProgress;
  final ValueChanged<ExerciseKind> onChangeKind;
}
