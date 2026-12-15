class AthleteProfile {
  const AthleteProfile({
    this.equipment = '',
    this.preferredExercises = '',
    this.excludedExercises = '',
    this.movementLimitations = '',
    this.sessionMinutes,
  });

  factory AthleteProfile.fromJson(Object? json) {
    if (json is! Map) return const AthleteProfile();

    String readText(String key) {
      final value = json[key];
      return value is String ? value.trim() : '';
    }

    final minutes = json['sessionMinutes'];
    return AthleteProfile(
      equipment: readText('equipment'),
      preferredExercises: readText('preferredExercises'),
      excludedExercises: readText('excludedExercises'),
      movementLimitations: readText('movementLimitations'),
      sessionMinutes: minutes is int && minutes > 0 ? minutes : null,
    );
  }

  final String equipment;
  final String preferredExercises;
  final String excludedExercises;
  final String movementLimitations;
  final int? sessionMinutes;

  Map<String, Object?> toJson() => {
    'equipment': equipment,
    'preferredExercises': preferredExercises,
    'excludedExercises': excludedExercises,
    'movementLimitations': movementLimitations,
    'sessionMinutes': sessionMinutes,
  };

  String generationDescription(String description) {
    final minutes = sessionMinutes;
    final details = [
      if (equipment.isNotEmpty) 'Available equipment: $equipment',
      if (preferredExercises.isNotEmpty)
        'Preferred exercises: $preferredExercises',
      if (excludedExercises.isNotEmpty)
        'Do not prescribe these exercises: $excludedExercises',
      if (movementLimitations.isNotEmpty)
        'Movement limitations to respect: $movementLimitations',
      if (minutes != null) 'Maximum session duration: $minutes minutes',
    ];
    if (details.isEmpty) return description;

    return [
      description,
      '',
      'Saved athlete profile. Apply the equipment, exclusions, movement '
          'limitations, and time limit to every session, including plans '
          'based on a prior mesocycle. Use preferences where they fit.',
      ...details,
    ].join('\n');
  }
}
