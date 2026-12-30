import 'package:collection/collection.dart';
import 'plan_advisory.dart';

class MesoImportData {
  String name;
  int numWeeks;
  final List<ImportDay> days;
  final List<String> skippedDayLabels;
  final List<PlanAdvisory> advisories;
  final Set<int> deloadWeeks;

  MesoImportData({
    required this.name,
    required this.numWeeks,
    required this.days,
    this.skippedDayLabels = const [],
    List<PlanAdvisory>? advisories,
    Set<int>? deloadWeeks,
  }) : advisories = advisories ?? [],
       deloadWeeks = {...?deloadWeeks};

  static Set<int> weeksWithin(Iterable<Object?> weeks, int numWeeks) =>
      weeks.whereType<int>().where((w) => w >= 0 && w < numWeeks).toSet();

  factory MesoImportData.fromJson(Map<String, dynamic> json) {
    final numWeeks = (json['numWeeks'] as int?) ?? 4;
    return MesoImportData(
      name: (json['name'] as String?)?.trim().isEmpty == true
          ? 'Imported Block'
          : ((json['name'] as String?) ?? 'Imported Block'),
      numWeeks: numWeeks,
      deloadWeeks: weeksWithin(
        json['deloadWeeks'] as List<dynamic>? ?? const [],
        numWeeks,
      ),
      skippedDayLabels: (json['skippedDayLabels'] as List<dynamic>? ?? [])
          .cast<String>(),
      days: (json['days'] as List<dynamic>? ?? [])
          .map((d) => ImportDay.fromJson(d as Map<String, dynamic>))
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'numWeeks': numWeeks,
    if (deloadWeeks.isNotEmpty) 'deloadWeeks': deloadWeeks.toList()..sort(),
    'days': days.map((d) => d.toJson()).toList(),
  };

  void numberDaysInOrder() {
    for (final (index, day) in days.indexed) {
      day.dayIdx = index;
    }
  }

  void fillRestDays() {
    if (days.isEmpty) return;
    final indices = days.map((d) => d.dayIdx).toSet();
    if (indices.length != days.length || indices.any((i) => i < 0)) return;
    final last = indices.reduce((a, b) => a > b ? a : b);
    if (last > 6) return;
    for (var i = 0; i < last; i++) {
      if (!indices.contains(i)) {
        days.add(ImportDay(dayIdx: i, label: 'Rest', exercises: []));
      }
    }
    days.sort((a, b) => a.dayIdx.compareTo(b.dayIdx));
  }

  bool get hasWeekPositions => days.any((day) => day.hasWeekPositions);

  /// The day [day] came from: the one sharing most exercises, as a revision
  /// can move whole sessions, otherwise the same weekday.
  ImportDay? sessionBefore(ImportDay day, String Function(String) nameOf) {
    Set<String> names(ImportDay day) => {
      for (final exercise in day.exercises)
        nameOf(exercise.name).trim().toLowerCase(),
    };
    final revised = names(day);
    int shared(ImportDay prior) => names(prior).intersection(revised).length;
    final sameDay = days.firstWhereOrNull(
      (prior) => prior.dayIdx == day.dayIdx,
    );
    final closest = maxBy(days, shared);
    if (closest == null) return null;
    return sameDay != null && shared(sameDay) == shared(closest)
        ? sameDay
        : closest;
  }

  /// Keeps the order that exercises had in each week, except on days that are
  /// [reordered] or list the same exercises in another order.
  void keepWeekPositionsOf(
    MesoImportData original,
    String Function(String) nameOf, {
    Set<int> reordered = const {},
  }) {
    if (!original.hasWeekPositions) return;
    for (final day in days) {
      final before = original.sessionBefore(day, nameOf);
      if (before == null || reordered.contains(day.dayIdx)) continue;
      final priors = day.exercisesBefore(before, nameOf);
      final order = [
        for (final exercise in day.exercises)
          if (priors[exercise] case final prior?)
            before.exercises.indexOf(prior),
      ];
      if (!order.isSorted((a, b) => a.compareTo(b))) continue;
      priors.forEach((exercise, prior) => exercise._keepPositionsOf(prior));
      day._placeAddedExercises(priors.keys.toSet());
    }
  }

  MesoImportData asPrescribedEachWeek() => MesoImportData(
    name: name,
    numWeeks: numWeeks,
    deloadWeeks: deloadWeeks,
    skippedDayLabels: skippedDayLabels,
    days: [for (final day in days) day._asPrescribedEachWeek(numWeeks)],
  );

  /// This plan with every exercise's target written out for each week.
  MesoImportData withTargetsForEachWeek() => MesoImportData(
    name: name,
    numWeeks: numWeeks,
    deloadWeeks: deloadWeeks,
    skippedDayLabels: skippedDayLabels,
    days: [
      for (final day in days)
        ImportDay(
          dayIdx: day.dayIdx,
          label: day.label,
          supersets: day.supersets,
          changedWeeks: day.changedWeeks,
          exercises: [
            for (final exercise in day.exercises)
              exercise._withTargetsForEachWeek(numWeeks),
          ],
        ),
    ],
  );

  void separateRepeatedExercises() {
    final usedSlots = <String, Set<int>>{};
    for (final day in days) {
      for (final ex in day.everyExercise) {
        usedSlots.putIfAbsent(ex.name, () => {}).add(ex.slot);
      }
    }

    int nextFreeSlot(String name) {
      final used = usedSlots.putIfAbsent(name, () => {});
      var slot = 0;
      while (used.contains(slot)) {
        slot++;
      }
      used.add(slot);
      return slot;
    }

    final allocated =
        <ImportSlot, List<({int slot, ImportExercise exercise})>>{};
    for (final day in days) {
      if (day.changedWeeks.isNotEmpty) continue;
      final inDay = <ImportSlot>{};
      final renamed = <ImportSlot, int>{};

      for (final ex in day.exercises) {
        final key = (name: ex.name, slot: ex.slot);
        final candidates = allocated.putIfAbsent(key, () => []);
        final reusable = _reusableSlot(candidates, ex, inDay, numWeeks);
        final int chosen;
        if (reusable != null) {
          chosen = reusable;
        } else if (candidates.isEmpty && !inDay.contains(key)) {
          chosen = ex.slot;
          candidates.add((slot: chosen, exercise: ex));
        } else {
          chosen = nextFreeSlot(ex.name);
          candidates.add((slot: chosen, exercise: ex));
        }
        if (chosen != ex.slot) {
          renamed[key] = chosen;
          ex.slot = chosen;
        }
        inDay.add((name: ex.name, slot: chosen));
      }

      if (renamed.isNotEmpty) {
        for (final group in day.supersets) {
          for (var i = 0; i < group.length; i++) {
            final newSlot = renamed[group[i]];
            if (newSlot != null) {
              group[i] = (name: group[i].name, slot: newSlot);
            }
          }
        }
      }
    }
  }
}

int? _reusableSlot(
  List<({int slot, ImportExercise exercise})> candidates,
  ImportExercise exercise,
  Set<ImportSlot> inDay,
  int numWeeks,
) {
  for (final candidate in candidates) {
    if (!inDay.contains((name: exercise.name, slot: candidate.slot)) &&
        _sameWeekTargets(candidate.exercise, exercise, numWeeks)) {
      return candidate.slot;
    }
  }
  return null;
}

bool _sameWeekTargets(ImportExercise a, ImportExercise b, int numWeeks) {
  const sameValues = ListEquality<int>();
  for (var week = 0; week < numWeeks; week++) {
    final targetA = a.targetForWeek(week);
    final targetB = b.targetForWeek(week);
    if (!sameValues.equals(targetA.reps, targetB.reps) ||
        !sameValues.equals(targetA.rir, targetB.rir)) {
      return false;
    }
  }
  return true;
}

typedef ImportSlot = ({String name, int slot});

Map<String, Object> importSlotToJson(ImportSlot member) => {
  'name': member.name,
  if (member.slot != 0) 'slot': member.slot,
};

class ImportDay {
  int dayIdx;
  String label;
  final List<ImportExercise> exercises;
  final Map<int, List<ImportExercise>> changedWeeks;
  final List<List<ImportSlot>> supersets;

  ImportDay({
    required this.dayIdx,
    required this.label,
    required this.exercises,
    this.changedWeeks = const {},
    this.supersets = const [],
  });

  /// Pairs each exercise with the one it was in [before]: the same name if
  /// there is one, otherwise the exercise it replaced in the same place.
  Map<ImportExercise, ImportExercise> exercisesBefore(
    ImportDay before,
    String Function(String) nameOf,
  ) {
    String comparable(ImportExercise exercise) =>
        nameOf(exercise.name).trim().toLowerCase();
    final unmatched = [...before.exercises];
    final pairs = <ImportExercise, ImportExercise>{};
    for (final exercise in exercises) {
      final prior = unmatched.firstWhereOrNull(
        (prior) => comparable(prior) == comparable(exercise),
      );
      if (prior == null) continue;
      unmatched.remove(prior);
      pairs[exercise] = prior;
    }
    for (final (index, exercise) in exercises.indexed) {
      if (pairs.containsKey(exercise)) continue;
      final prior = before.exercises.elementAtOrNull(index);
      if (unmatched.remove(prior)) pairs[exercise] = prior!;
    }
    return pairs;
  }

  /// Puts exercises that are not among [kept] after the one listed before them
  /// in each week that has its own order.
  void _placeAddedExercises(Set<ImportExercise> kept) {
    if (exercises.every(kept.contains)) return;
    final weeks = {
      for (final exercise in exercises)
        for (final target in exercise.weekTargets)
          if (target.position != null) target.weekIdx,
    };
    for (final week in weeks) {
      final order = trainedIn(week)
          .where(kept.contains)
          .sortedBy<num>(
            (exercise) =>
                exercise.targetForWeek(week).position ?? exercises.length,
          );
      for (final (index, exercise) in exercises.indexed) {
        if (kept.contains(exercise)) continue;
        final before = exercises.take(index).where(order.contains).lastOrNull;
        order.insert(before == null ? 0 : order.indexOf(before) + 1, exercise);
      }
      for (final (position, exercise) in order.indexed) {
        exercise._moveInWeek(week, position);
      }
    }
  }

  bool get hasWeekPositions => exercises.any(
    (ex) => ex.weekTargets.any((target) => target.position != null),
  );

  /// The exercises of [week] in the order they are trained.
  List<ImportExercise> trainedIn(int week) => exercisesForWeek(week)
      .where((ex) => ex.targetForWeek(week).reps.isNotEmpty)
      .sortedByCompare(
        (ex) => ex.targetForWeek(week).position ?? exercises.length,
        (a, b) => a.compareTo(b),
      );

  bool hasOwnOrderIn(int week) => !trainedIn(
    week,
  ).map(exercises.indexOf).isSorted((a, b) => a.compareTo(b));

  ImportDay _asPrescribedEachWeek(int numWeeks) {
    return ImportDay(
      dayIdx: dayIdx,
      label: label,
      exercises: exercises,
      supersets: supersets,
      changedWeeks: {
        ...changedWeeks,
        for (var week = 0; week < numWeeks; week++)
          if (!const ListEquality<ImportExercise>().equals(
            trainedIn(week),
            exercisesForWeek(week),
          ))
            week: [
              for (final exercise in trainedIn(week)) exercise._inWeek(week),
            ],
      },
    );
  }

  static List<ImportExercise> _exercisesFrom(Object? json) =>
      (json as List<dynamic>? ?? [])
          .map((e) => ImportExercise.fromJson(e as Map<String, dynamic>))
          .toList();

  List<ImportExercise> exercisesForWeek(int weekIdx) =>
      changedWeeks[weekIdx] ?? exercises;

  bool get changesAddedWeeks {
    String names(List<ImportExercise> exercises) =>
        exercises.map((exercise) => exercise.name).join('\n');
    return changedWeeks.containsKey(-1) &&
        names(exercisesForWeek(-1)) != names(exercises);
  }

  bool get changesOtherWeeks =>
      changedWeeks.keys.any((week) => week > 0) || changesAddedWeeks;

  Iterable<ImportExercise> get everyExercise =>
      exercises.followedBy(changedWeeks.values.expand((week) => week));

  factory ImportDay.fromJson(Map<String, dynamic> json) {
    return ImportDay(
      dayIdx: (json['dayIdx'] as int?) ?? 0,
      label: (json['label'] as String?) ?? '',
      exercises: _exercisesFrom(json['exercises']),
      changedWeeks: {
        for (final week in json['changedWeeks'] as List<dynamic>? ?? const [])
          (week as Map)['weekIdx'] as int: _exercisesFrom(week['exercises']),
      },
      supersets: [
        for (final group in json['supersets'] as List<dynamic>? ?? const [])
          [
            for (final member in group as List)
              (
                name: (member as Map)['name'] as String,
                slot: (member['slot'] as int?) ?? 0,
              ),
          ],
      ],
    );
  }

  Map<String, dynamic> toJson() => {
    'dayIdx': dayIdx,
    'label': label,
    'exercises': exercises.map((e) => e.toJson()).toList(),
    if (changedWeeks.isNotEmpty)
      'changedWeeks': [
        for (final MapEntry(:key, :value) in changedWeeks.entries)
          {'weekIdx': key, 'exercises': value.map((e) => e.toJson()).toList()},
      ],
    if (supersets.isNotEmpty) 'supersets': supersetsToJson(),
  };

  List<List<Map<String, Object>>> supersetsToJson() => [
    for (final group in supersets)
      [for (final member in group) importSlotToJson(member)],
  ];
}

class ImportExercise {
  String name;
  String muscleGroup;
  int slot;
  final List<ImportWeekTarget> weekTargets;
  bool isExistingInDb;

  /// The planned exercise that this one replaces for one session.
  ImportSlot? standsInFor;

  ImportExercise({
    required this.name,
    required this.muscleGroup,
    required this.weekTargets,
    this.slot = 0,
    this.isExistingInDb = false,
    this.standsInFor,
  });

  factory ImportExercise.fromJson(Map<String, dynamic> json) {
    final rawTargets = json['weekTargets'] as List<dynamic>?;
    final List<ImportWeekTarget> weekTargets;

    if (rawTargets != null && rawTargets.isNotEmpty) {
      weekTargets = rawTargets
          .map((t) => ImportWeekTarget.fromJson(t as Map<String, dynamic>))
          .toList();
    } else {
      final sets = (json['sets'] as int?) ?? 3;
      weekTargets = [
        ImportWeekTarget(
          weekIdx: 0,
          reps: List.filled(sets, (json['reps'] as int?) ?? 8),
          rir: List.filled(sets, (json['rir'] as int?) ?? 2),
        ),
      ];
    }

    return ImportExercise(
      name: (json['name'] as String?) ?? 'Unknown',
      muscleGroup:
          (json['group'] as String?) ??
          (json['muscleGroup'] as String?) ??
          'other',
      slot: (json['slot'] as int?) ?? 0,
      weekTargets: weekTargets,
      standsInFor: switch (json['standsInFor']) {
        {'name': final String name, 'slot': final int slot} => (
          name: name,
          slot: slot,
        ),
        {'name': final String name} => (name: name, slot: 0),
        _ => null,
      },
    );
  }

  ImportExercise _inWeek(int week) => _withTargetsIn([week]);

  ImportExercise _withTargetsForEachWeek(int numWeeks) => weekTargets.isEmpty
      ? this
      : _withTargetsIn([for (var week = 0; week < numWeeks; week++) week]);

  ImportExercise _withTargetsIn(List<int> weeks) {
    return ImportExercise(
      name: name,
      muscleGroup: muscleGroup,
      slot: slot,
      isExistingInDb: isExistingInDb,
      standsInFor: standsInFor,
      weekTargets: [
        for (final week in weeks)
          ImportWeekTarget(
            weekIdx: week,
            reps: targetForWeek(week).reps,
            rir: targetForWeek(week).rir,
            position: targetForWeek(week).position,
          ),
      ],
    );
  }

  ImportWeekTarget targetForWeek(int weekIdx) {
    if (weekTargets.isEmpty) {
      return ImportWeekTarget(weekIdx: weekIdx, reps: [], rir: []);
    }
    if (weekTargets.length == 1) return weekTargets.first;
    return weekTargets.firstWhere(
      (t) => t.weekIdx == weekIdx,
      orElse: () => weekTargets.last,
    );
  }

  void _keepPositionsOf(ImportExercise prior) {
    for (final (index, target) in weekTargets.indexed) {
      weekTargets[index] = target.at(
        prior.weekTargets
            .firstWhereOrNull((before) => before.weekIdx == target.weekIdx)
            ?.position,
      );
    }
  }

  void _moveInWeek(int week, int position) {
    final index = weekTargets.indexWhere((target) => target.weekIdx == week);
    if (index >= 0) weekTargets[index] = weekTargets[index].at(position);
  }

  void setWeekTarget(ImportWeekTarget t) {
    final idx = weekTargets.indexWhere((e) => e.weekIdx == t.weekIdx);
    if (idx >= 0) {
      weekTargets[idx] = t.at(t.position ?? weekTargets[idx].position);
    } else {
      weekTargets.add(t);
      weekTargets.sort((a, b) => a.weekIdx.compareTo(b.weekIdx));
    }
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'muscleGroup': muscleGroup,
    if (slot != 0) 'slot': slot,
    if (standsInFor case final original?)
      'standsInFor': importSlotToJson(original),
    'weekTargets': weekTargets.map((t) => t.toJson()).toList(),
  };
}

class ImportWeekTarget {
  final int weekIdx;
  final List<int> reps;
  final List<int> rir;

  /// Place in the day's order for this week, when it differs from the plan's.
  final int? position;

  const ImportWeekTarget({
    required this.weekIdx,
    required this.reps,
    required this.rir,
    this.position,
  });

  ImportWeekTarget at(int? position) => ImportWeekTarget(
    weekIdx: weekIdx,
    reps: reps,
    rir: rir,
    position: position,
  );

  factory ImportWeekTarget.fromJson(Map<String, dynamic> json) {
    if (json.containsKey('sets')) {
      final sets = json['sets'] as int;
      return ImportWeekTarget(
        weekIdx: (json['weekIdx'] as int?) ?? 0,
        reps: List.filled(sets, (json['reps'] as int?) ?? 8),
        rir: List.filled(sets, (json['rir'] as int?) ?? 2),
      );
    }
    return ImportWeekTarget(
      weekIdx: (json['weekIdx'] as num?)?.toInt() ?? 0,
      reps:
          (json['reps'] as List<dynamic>?)
              ?.map((e) => (e as num).toInt())
              .toList() ??
          [8, 8, 8],
      rir:
          (json['rir'] as List<dynamic>?)
              ?.map((e) => (e as num).toInt())
              .toList() ??
          [2, 2, 2],
      position: (json['position'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
    'weekIdx': weekIdx,
    'reps': reps,
    'rir': rir,
    if (position != null) 'position': position,
  };
}
