import '../db/database.dart';
import '../models/athlete_profile.dart';

typedef ExerciseAlternative = ({Exercise exercise, String reason});

List<ExerciseAlternative> rankExerciseAlternatives({
  required Exercise current,
  required Iterable<Exercise> exercises,
  required AthleteProfile profile,
  Map<String, DateTime?> history = const {},
  Set<String> plannedIds = const {},
}) {
  final currentName = _normalize(current.name);
  final movement = _movement(current.group, currentName);
  final equipment = _equipment(currentName);
  final available = _availableEquipment(profile.equipment);
  final preferred = _terms(profile.preferredExercises);
  final excluded = _terms(profile.excludedExercises);
  final limitations = _terms(profile.movementLimitations)
      .map(
        (term) => term
            .replaceFirst(RegExp(r'^(avoid|no) '), '')
            .replaceFirst(RegExp(r'pressing$'), 'press'),
      )
      .where((term) => term.isNotEmpty);
  final ranked =
      <({ExerciseAlternative alternative, int score, DateTime? lastDone})>[];

  for (final exercise in exercises) {
    if (exercise.id == current.id ||
        exercise.group != current.group ||
        plannedIds.contains(exercise.id)) {
      continue;
    }
    final name = _normalize(exercise.name);
    final candidateMovement = _movement(exercise.group, name);
    if (name == currentName ||
        _matchesAny(name, excluded) ||
        _matchesAny(name, limitations) ||
        (candidateMovement != null &&
            _matchesAny(_normalize(candidateMovement), limitations))) {
      continue;
    }

    final requiredEquipment = _equipment(name);
    if (available != null &&
        (requiredEquipment == null ||
            (requiredEquipment != 'bodyweight' &&
                !available.contains(requiredEquipment)))) {
      continue;
    }

    final sameMovement = movement != null && candidateMovement == movement;
    final isPreferred = _matchesAny(name, preferred);
    final familiar = history.containsKey(exercise.id);
    final sameEquipment = equipment != null && requiredEquipment == equipment;
    ranked.add((
      alternative: (
        exercise: exercise,
        reason: [
          (sameMovement ? movement : null) ?? 'Same muscle group',
          if (isPreferred) 'Preferred exercise',
          if (available != null && requiredEquipment != 'bodyweight')
            'Available equipment',
          if (familiar) 'Previously logged',
        ].join(' · '),
      ),
      score:
          (sameMovement ? 8 : 0) +
          (isPreferred ? 4 : 0) +
          (familiar ? 2 : 0) +
          (sameEquipment ? 1 : 0),
      lastDone: history[exercise.id],
    ));
  }

  ranked.sort((a, b) {
    final score = b.score.compareTo(a.score);
    if (score != 0) return score;
    final recency = (b.lastDone?.millisecondsSinceEpoch ?? 0).compareTo(
      a.lastDone?.millisecondsSinceEpoch ?? 0,
    );
    if (recency != 0) return recency;
    final name = a.alternative.exercise.name.compareTo(
      b.alternative.exercise.name,
    );
    return name != 0
        ? name
        : a.alternative.exercise.id.compareTo(b.alternative.exercise.id);
  });

  return ranked.take(3).map((entry) => entry.alternative).toList();
}

String _normalize(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

Iterable<String> _terms(String value) => value
    .split(RegExp(r'[,\n;]'))
    .map(_normalize)
    .where((term) => term.isNotEmpty);

bool _contains(String value, String term) => ' $value '.contains(' $term ');

bool _matchesAny(String value, Iterable<String> terms) =>
    terms.any((term) => _contains(value, term));

final _movementPatterns = {
  'Horizontal press': RegExp(
    r'bench press|floor press|chest press|push ups?|pin press|hex press',
  ),
  'Overhead press': RegExp(
    r'press|push jerks?|handstand push ups?|pike push ups?',
  ),
  'Chest fly': RegExp(r'fly|crossover|pec deck'),
  'Dips': RegExp(r'\bdips?\b'),
  'Vertical pull': RegExp(r'pull ups?|chin ups?|pull ?downs?'),
  'Horizontal pull': RegExp(r'\brows?\b'),
  'Hip hinge': RegExp(r'deadlift|rack pull|swings?|pull through|good morning'),
  'Squat': RegExp(r'squat|leg press'),
  'Lunge': RegExp(r'lunge|split squat|step ups?'),
  'Knee extension': RegExp(r'leg extensions?'),
  'Knee flexion': RegExp(r'curls?|glute ham raise'),
  'Hip extension': RegExp(
    r'hip thrust|glute bridge|frog pump|kickback|donkey kick',
  ),
  'Calf raise': RegExp(r'calf raises?'),
  'Biceps curl': RegExp(r'curls?'),
  'Triceps extension': RegExp(r'extension|push ?down|skull crush|kickback'),
  'Lateral raise': RegExp(r'lateral raises?'),
  'Rear delt fly': RegExp(r'rear delt|reverse pec deck|face pull'),
  'Hip abduction': RegExp(
    r'abduction|clamshell|lateral walks?|monster walks?|fire hydrants?',
  ),
  'Trunk flexion': RegExp(r'crunch|sit ups?|v ups?'),
  'Leg raise': RegExp(r'leg raises?|knee raises?|toes to bar'),
  'Trunk rotation': RegExp(r'twists?|woodchop|landmine rotation'),
  'Plank': RegExp(r'planks?'),
};

String? _movement(String group, String name) {
  final patterns = switch (group) {
    'chest' => ['Horizontal press', 'Chest fly', 'Dips'],
    'shoulders' => ['Lateral raise', 'Rear delt fly', 'Overhead press'],
    'back' => ['Vertical pull', 'Horizontal pull', 'Hip hinge'],
    'quads' => ['Lunge', 'Squat', 'Knee extension'],
    'hamstrings' => ['Hip hinge', 'Knee flexion'],
    'glutes' => ['Hip extension', 'Hip abduction'],
    'abs' => ['Trunk flexion', 'Leg raise', 'Trunk rotation', 'Plank'],
    'calves' => ['Calf raise'],
    'biceps' => ['Biceps curl'],
    'triceps' => ['Dips', 'Triceps extension'],
    _ => const <String>[],
  };
  return patterns
      .where((movement) => _movementPatterns[movement]!.hasMatch(name))
      .firstOrNull;
}

final _equipmentPatterns = {
  'cable': RegExp(r'\bcables?\b|pull ?downs?|push ?downs?'),
  'machine': RegExp(
    r'\bmachines?\b|\bsmith\b|pec deck|leg press|leg extensions?|hack squat|(?:lying|seated|standing) leg curls?',
  ),
  'dumbbell': RegExp(r'dumbbells?|\bdb\b'),
  'kettlebell': RegExp(r'kettlebells?|\bkb\b'),
  'band': RegExp(r'\bband(?:s|ed)?\b'),
  'pull-up bar': RegExp(r'pull up bar|pull ups?|chin ups?|hanging|toes to bar'),
  'rings': RegExp(r'\brings?\b'),
  'trap bar': RegExp(r'trap bar|hex bar'),
  'ez bar': RegExp(r'ez bar'),
  'barbell': RegExp(
    r'barbells?|\bbb\b|deadlifts?|(?:back|front|high bar|low bar|zercher) squat|landmine',
  ),
  'bodyweight': RegExp(
    r'body ?weight|no equipment|push ups?|\bplanks?\b|wall sit|glute bridge|frog pump|dead bugs?|crunches|sit ups?',
  ),
};

String? _equipment(String text) => _equipmentPatterns.entries
    .where((entry) => entry.value.hasMatch(text))
    .map((entry) => entry.key)
    .firstOrNull;

Set<String>? _availableEquipment(String equipment) {
  final terms = _terms(equipment);
  if (terms.isEmpty ||
      terms.contains('gym') ||
      _matchesAny(terms.join(' '), [
        'full gym',
        'all equipment',
        'commercial gym',
      ])) {
    return null;
  }
  final available = <String>{
    for (final term in terms)
      for (final entry in _equipmentPatterns.entries)
        if (entry.value.hasMatch(term)) entry.key,
  };
  return available;
}
