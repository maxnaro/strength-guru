import 'dart:convert';

import 'package:characters/characters.dart';
import 'package:collection/collection.dart';

typedef Supersets = List<List<String>>;

const maxSupersetExercises = 500;
const maxExerciseNoteLength = 100;

const _exerciseNotePrefix = 'exercise_note:';

String supersetsKey(String mesoId, int dayIdx) => 'supersets:$mesoId:$dayIdx';

String workoutSupersetsKey(String mesoId, int weekIdx, int dayIdx) =>
    'workout_supersets:$mesoId:$weekIdx:$dayIdx';

String exerciseNoteKey(String exerciseId) => '$_exerciseNotePrefix$exerciseId';

bool fitsExerciseNote(String note) =>
    note.characters.length <= maxExerciseNoteLength;

bool isExerciseNoteKey(String key) => key.startsWith(_exerciseNotePrefix);

Supersets decodeSupersets(String? stored) {
  if (stored == null) return const [];
  try {
    return _parseSupersets(jsonDecode(stored));
  } on FormatException {
    return const [];
  }
}

Supersets readSupersets(Object? json) {
  final groups = _parseSupersets(json);
  if (groups.flattened.length > maxSupersetExercises) {
    throw const FormatException('The groups have too many exercises.');
  }
  return groups;
}

Supersets _parseSupersets(Object? json) {
  if (json is! List) throw const FormatException('Groups must be a list.');
  final groups = [
    for (final group in json)
      if (group is List &&
          group.length > 1 &&
          group.every((id) => id is String))
        group.cast<String>().toList()
      else
        throw const FormatException('A group needs at least two exercises.'),
  ];
  final members = groups.flattened.toList();
  if (members.toSet().length != members.length) {
    throw const FormatException('An exercise can only be in one group.');
  }
  return groups;
}

bool sameSupersets(Supersets a, Supersets b) =>
    const UnorderedIterableEquality<List<String>>(ListEquality()).equals(a, b);

Supersets supersetsAmong(Iterable<String> slotIds, Supersets groups) {
  final present = slotIds.toSet();
  return [
    for (final group in groups)
      if (group.where(present.contains).toList() case final members
          when members.length > 1)
        members,
  ];
}

List<String> arrangeSupersets(List<String> slotIds, Supersets groups) {
  final byFirst = {
    for (final group in supersetsAmong(slotIds, groups)) group.first: group,
  };
  final followers = {for (final group in byFirst.values) ...group.skip(1)};
  return [
    for (final id in slotIds)
      if (!followers.contains(id)) ...byFirst[id] ?? [id],
  ];
}

Map<String, String> labelSupersets(List<String> slotIds, Supersets groups) {
  final ordered = supersetsAmong(
    slotIds,
    groups,
  ).sortedBy<num>((group) => slotIds.indexOf(group.first));
  return {
    for (final (letter, group) in ordered.indexed)
      for (final (position, id) in group.indexed)
        id: '${String.fromCharCode(65 + letter)}${position + 1}',
  };
}

Supersets joinSuperset(Supersets groups, String slotId, String joining) {
  final rest = [
    for (final group in groups)
      if (group.whereNot((id) => id == joining).toList() case final members
          when members.length > 1)
        members,
  ];
  final joined = [...?rest.firstWhereOrNull((group) => group.contains(slotId))];
  return [
    for (final group in rest)
      if (!group.contains(slotId)) group,
    [
      ...joined.isEmpty ? [slotId] : joined,
      joining,
    ],
  ];
}

Supersets undoSuperset(Supersets groups, Supersets planned, String slotId) {
  final removed = groups.firstWhereOrNull((group) => group.contains(slotId));
  if (removed == null) return groups;
  var rest = groups.where((group) => group != removed).toList();
  for (final group in planned.where((group) => group.any(removed.contains))) {
    final elsewhere = rest
        .whereNot((other) => other.every(group.contains))
        .flattened
        .toSet();
    final restored = group.whereNot(elsewhere.contains).toList();
    if (restored.length < 2 ||
        const SetEquality<String>().equals(restored.toSet(), removed.toSet())) {
      continue;
    }
    rest = [
      for (final other in rest)
        if (!other.any(restored.contains)) other,
      restored,
    ];
  }
  return rest;
}

/// Carries a plan change into a workout that has its own groups.
Supersets rebaseSupersets(
  Supersets workout, {
  required Supersets before,
  required Supersets after,
  required List<String> slotIds,
}) {
  bool isIn(Supersets groups, List<String> group) =>
      groups.any((other) => const ListEquality<String>().equals(other, group));
  final own = supersetsAmong(
    slotIds,
    workout.whereNot((group) => isIn(before, group)).toList(),
  );
  final taken = own.flattened.toSet();
  return [
    ...own,
    for (final group in after)
      if ((isIn(workout, group) || !isIn(before, group)) &&
          !group.any(taken.contains))
        group,
  ];
}

Supersets swapSupersetMember(Supersets groups, String oldId, String newId) {
  if (groups.flattened.contains(newId)) return groups;
  return [
    for (final group in groups)
      [
        for (final id in group) ...[id, if (id == oldId) newId],
      ],
  ];
}
