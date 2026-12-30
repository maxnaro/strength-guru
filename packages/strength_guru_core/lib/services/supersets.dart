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

String swappedSlotKey(String mesoId, String slotId) =>
    'swapped_slot:$mesoId:$slotId';

String replacedSlotsKey(String mesoId, String slotId) =>
    'replaced_slot:$mesoId:$slotId';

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

List<T> arrangeSupersets<T>(
  List<T> items,
  String Function(T item) idOf,
  Supersets groups,
) {
  final firstById = <String, T>{};
  for (final item in items) {
    firstById.putIfAbsent(idOf(item), () => item);
  }
  final byFirst = {
    for (final group in supersetsAmong(firstById.keys, groups))
      group.first: group,
  };
  final followers = {for (final group in byFirst.values) ...group.skip(1)};
  final seen = <String>{};
  return [
    for (final item in items)
      if (!seen.add(idOf(item)))
        item
      else if (byFirst[idOf(item)] case final group?)
        for (final id in group) firstById[id]!
      else if (!followers.contains(idOf(item)))
        item,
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
    if (restored.length < 2 || removed.every(group.contains)) continue;
    final others = restored.whereNot(removed.contains).toList();
    if (others.length > 1 &&
        !rest.any(
          (other) => const ListEquality<String>().equals(other, others),
        )) {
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

/// Carries a plan or schedule change into a workout that has its own groups.
///
/// A planned group that was undone in the workout stays undone. One that only
/// lent an exercise to another group comes back when that group is gone.
Supersets rebaseSupersets(
  Supersets workout, {
  required Supersets before,
  required Supersets after,
  required List<String> oldSchedule,
  required List<String> newSchedule,
}) {
  const same = ListEquality<String>();
  bool isIn(Supersets groups, List<String> group) =>
      groups.any((other) => same.equals(other, group));
  bool isShownIn(Supersets groups, List<String> group) =>
      supersetsAmong(oldSchedule, [group]).any((shown) => isIn(groups, shown));

  final current = supersetsAmong(oldSchedule, workout);
  final inherited = supersetsAmong(oldSchedule, before);
  final own = [
    for (final group in current)
      if (!isIn(inherited, group)) group,
  ];
  bool isBorrowedFrom(List<String> planned) {
    final borrowed = own
        .whereNot((group) => group.every(planned.contains))
        .flattened
        .toSet();
    final rest = planned.whereNot(borrowed.contains).toList();
    return rest.length < planned.length && (rest.length < 2 || isIn(own, rest));
  }

  final remnants = [
    for (final planned in inherited.where(isBorrowedFrom))
      ...own.where((group) => group.every(planned.contains)),
  ];
  final undone = [
    for (final planned in before)
      if (supersetsAmong(oldSchedule, [planned]).firstOrNull case final shown?
          when !isIn(current, shown) && !isBorrowedFrom(shown)) ...[
        planned,
        shown,
        ...supersetsAmong(newSchedule, [planned]),
      ],
  ];
  final kept = supersetsAmong(newSchedule, [
    for (final group in workout)
      if (isShownIn(own, group) && !isShownIn(remnants, group)) group,
  ]);
  final taken = kept.flattened.toSet();
  return [
    ...kept,
    for (final group in after)
      if (!isIn(undone, group))
        for (final shown in supersetsAmong(newSchedule, [group]))
          if (!isIn(undone, shown))
            ...supersetsAmong(shown.whereNot(taken.contains), [shown]),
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
