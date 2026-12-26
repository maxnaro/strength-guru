import 'dart:math' show max;

import 'package:collection/collection.dart';

import '../db/database.dart';
import '../models/workout_route.dart';
import '../providers.dart';

typedef WorkoutSet = ({String slotId, int setIndex});
typedef OpenSet = ({int setIndex, String target});
typedef SetProgress = ({
  String slotId,
  int setIndex,
  String muscleGroup,
  bool done,
});

int targetAt(List<int>? values, int index, int fallback) =>
    values == null || values.isEmpty
    ? fallback
    : index < values.length
    ? values[index]
    : values.last;

class WorkoutDay {
  WorkoutDay({
    required this.items,
    required this.targets,
    required List<SetEntry> entries,
    required this.extraSets,
    required this.requested,
    this.keepsExercise = false,
  }) : entriesBySlot = groupBy(
         entries,
         (entry) => entry.slotId ?? entry.exerciseId,
       );

  final List<ExerciseSlotWithExercise> items;
  final Map<String, WeekTarget> targets;
  final Map<String, List<SetEntry>> entriesBySlot;
  final Map<String, int> extraSets;
  final WorkoutSelection? requested;
  final bool keepsExercise;

  late final Map<String, int> setCounts = {
    for (final item in items)
      item.slot.id: (entriesBySlot[item.slot.id] ?? const []).fold(
        _plannedSets(item.slot.id),
        (count, entry) => max(count, entry.setIndex + 1),
      ),
  };

  late final WorkoutSet? firstOpenSet = [
    for (final item in items)
      for (var i = 0; i < _plannedSets(item.slot.id); i++)
        if (!_isDone(item.slot.id, i)) (slotId: item.slot.id, setIndex: i),
  ].firstOrNull;

  late final WorkoutSelection? _selection = _select(requested);

  late final WorkoutSet? activeSet = switch (_selection) {
    (:final slotId, :final setIndex?) => (slotId: slotId, setIndex: setIndex),
    _ => null,
  };

  late final ExerciseSlotWithExercise selected =
      items.firstWhereOrNull((item) => item.slot.id == _selection?.slotId) ??
      items.first;

  late final List<SetProgress> progress = [
    for (final item in items)
      for (var i = 0; i < setCounts[item.slot.id]!; i++)
        (
          slotId: item.slot.id,
          setIndex: i,
          muscleGroup: item.group,
          done: _isDone(item.slot.id, i),
        ),
  ];

  late final Map<int, SetEntry> savedSets = {
    for (final entry in selectedEntries)
      if (entry.done) entry.setIndex: entry,
  };

  late final List<OpenSet> otherOpenSets = [
    for (var i = 0; i < selectedSetCount; i++)
      if (i != activeSet?.setIndex && !savedSets.containsKey(i))
        (
          setIndex: i,
          target:
              '${targetAt(selectedTarget?.reps, i, 10)} reps, '
              'RIR ${targetAt(selectedTarget?.rir, i, 2)}',
        ),
  ];

  String get selectedSlotId => selected.slot.id;
  WeekTarget? get selectedTarget => targets[selectedSlotId];
  List<SetEntry> get selectedEntries =>
      entriesBySlot[selectedSlotId] ?? const [];
  int get selectedSetCount => setCounts[selectedSlotId]!;

  int get extraSetsAfterAdding =>
      selectedSetCount + 1 - _targetSets(selectedSlotId);

  int get loggedSets => progress.where((set) => set.done).length;

  bool get complete => firstOpenSet == null;

  bool get canRemoveSet =>
      (extraSets[selectedSlotId] ?? 0) > 0 &&
      selectedEntries.every(
        (entry) => entry.setIndex < _plannedSets(selectedSlotId) - 1,
      );

  bool finishesWorkout(int setIndex) => progress.every(
    (set) =>
        set.done || (set.slotId == selectedSlotId && set.setIndex == setIndex),
  );

  WorkoutSelection? _select(WorkoutSelection? requested) {
    if (requested == null) return firstOpenSet;
    final (:slotId, :setIndex) = requested;
    final count = setCounts[slotId];
    if (count == null) return firstOpenSet;
    if (setIndex != null && setIndex < count) return requested;
    if (setIndex != null && !keepsExercise) return firstOpenSet;
    return (slotId: slotId, setIndex: _nextOpenSet(slotId));
  }

  int? _nextOpenSet(String slotId) =>
      Iterable<int>.generate(setCounts[slotId]!)
          .firstWhereOrNull((index) => !_isDone(slotId, index));

  int _targetSets(String slotId) => targets[slotId]?.reps.length ?? 3;

  int _plannedSets(String slotId) =>
      _targetSets(slotId) + (extraSets[slotId] ?? 0);

  bool _isDone(String slotId, int setIndex) =>
      entriesBySlot[slotId]?.any(
        (entry) => entry.setIndex == setIndex && entry.done,
      ) ??
      false;
}
