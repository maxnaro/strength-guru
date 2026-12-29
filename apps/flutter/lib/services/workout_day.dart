import 'dart:math' show max;

import 'package:collection/collection.dart';
import 'package:strength_guru_core/services/supersets.dart';

import '../db/database.dart';
import '../models/workout_route.dart';
import '../providers.dart';

typedef WorkoutSet = ({String slotId, int setIndex});
typedef OpenSet = ({int setIndex, String target});
typedef SupersetStep = ({WorkoutSet? next, bool rests, bool grouped});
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

/// Stored times are whole seconds, so a quick second set needs a later one.
DateTime nextLogTime(DateTime? latest, DateTime now) {
  if (latest == null) return now;
  final earliest = latest.add(const Duration(seconds: 1));
  final close = earliest.difference(now) < const Duration(seconds: 5);
  return close && now.isBefore(earliest) ? earliest : now;
}

class WorkoutDay {
  WorkoutDay({
    required List<ExerciseSlotWithExercise> items,
    required this.targets,
    required List<SetEntry> entries,
    required this.extraSets,
    required this.requested,
    this.keepsExercise = false,
    Supersets supersets = const [],
  }) : entriesBySlot = groupBy(
         entries,
         (entry) => entry.slotId ?? entry.exerciseId,
       ),
       supersets = supersetsAmong(items.map((item) => item.slot.id), supersets),
       items = _arrange(items, supersets);

  static List<ExerciseSlotWithExercise> _arrange(
    List<ExerciseSlotWithExercise> items,
    Supersets supersets,
  ) {
    final bySlot = {for (final item in items) item.slot.id: item};
    return [
      for (final id in arrangeSupersets(bySlot.keys.toList(), supersets))
        bySlot[id]!,
    ];
  }

  final List<ExerciseSlotWithExercise> items;
  final Map<String, WeekTarget> targets;
  final Map<String, List<SetEntry>> entriesBySlot;
  final Map<String, int> extraSets;
  final WorkoutSelection? requested;
  final bool keepsExercise;
  final Supersets supersets;

  late final Map<String, String> supersetLabels = labelSupersets(
    items.map((item) => item.slot.id).toList(),
    supersets,
  );

  late final Map<String, int> setCounts = {
    for (final item in items)
      item.slot.id: (entriesBySlot[item.slot.id] ?? const []).fold(
        _plannedSets(item.slot.id),
        (count, entry) => max(count, entry.setIndex + 1),
      ),
  };

  late final WorkoutSet? firstOpenSet = switch ([
    for (final item in items)
      for (var i = 0; i < _plannedSets(item.slot.id); i++)
        if (!_isDone(item.slot.id, i)) (slotId: item.slot.id, setIndex: i),
  ].firstOrNull) {
    final first? => nextInSuperset(first.slotId) ?? first,
    null => null,
  };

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

  List<String> get selectedSuperset => supersetOf(selectedSlotId);

  List<String> supersetOf(String slotId) =>
      supersets.firstWhereOrNull((group) => group.contains(slotId)) ?? const [];

  /// What follows saving the active set, or null outside a superset.
  late final SupersetStep? supersetStep = _stepAfter(activeSet);

  /// The set that continues the round, judged by the last set logged in it.
  WorkoutSet? nextInSuperset(String slotId) {
    final group = supersetOf(slotId);
    if (group.isEmpty) return null;
    final last = _lastLogged(group);
    return _openSets(
      group,
      after: last == null ? group.last : last.slotId,
    ).firstOrNull;
  }

  SupersetStep? _stepAfter(WorkoutSet? saving) {
    if (saving == null) return null;
    final group = supersetOf(saving.slotId);
    if (group.isEmpty) return null;
    final open = _openSets(group, after: saving.slotId, saving: saving);
    final next = open.firstOrNull;
    final last = _lastLogged(group, except: saving);
    return (
      next: next,
      rests:
          next == null ||
          group.indexOf(next.slotId) <= group.indexOf(saving.slotId),
      grouped:
          open.any((set) => set.slotId != saving.slotId) ||
          (last != null &&
              group.indexOf(last.slotId) < group.indexOf(saving.slotId)),
    );
  }

  List<WorkoutSet> _openSets(
    List<String> group, {
    required String after,
    WorkoutSet? saving,
  }) {
    final start = group.indexOf(after) + 1;
    return [
      for (final slotId in [...group.skip(start), ...group.take(start)])
        if (_nextOpenSet(slotId, saving: saving) case final setIndex?)
          (slotId: slotId, setIndex: setIndex),
    ];
  }

  WorkoutSet? _lastLogged(List<String> group, {WorkoutSet? except}) {
    WorkoutSet? last;
    var lastOrder = (0, 0);
    for (final slotId in group) {
      for (final entry in entriesBySlot[slotId] ?? const <SetEntry>[]) {
        final set = (slotId: slotId, setIndex: entry.setIndex);
        if (!entry.done || set == except) continue;
        final order = (
          entry.loggedAt?.millisecondsSinceEpoch ?? 0,
          entry.setIndex,
        );
        final later =
            order.$1 > lastOrder.$1 ||
            (order.$1 == lastOrder.$1 && order.$2 >= lastOrder.$2);
        if (last == null || later) {
          last = set;
          lastOrder = order;
        }
      }
    }
    return last;
  }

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

  int? _nextOpenSet(String slotId, {WorkoutSet? saving}) =>
      Iterable<int>.generate(setCounts[slotId]!).firstWhereOrNull(
        (index) =>
            !_isDone(slotId, index) &&
            (slotId: slotId, setIndex: index) != saving,
      );

  int _targetSets(String slotId) => targets[slotId]?.reps.length ?? 3;

  int _plannedSets(String slotId) =>
      _targetSets(slotId) + (extraSets[slotId] ?? 0);

  bool _isDone(String slotId, int setIndex) =>
      entriesBySlot[slotId]?.any(
        (entry) => entry.setIndex == setIndex && entry.done,
      ) ??
      false;
}
