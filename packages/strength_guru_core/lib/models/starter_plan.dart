import 'meso_import_data.dart';

enum StarterGoal {
  strength,
  hypertrophy,
  mix;

  String get label => switch (this) {
    StarterGoal.strength => 'Strength',
    StarterGoal.hypertrophy => 'Size',
    StarterGoal.mix => 'Mix',
  };
}

class StarterPlan {
  StarterPlan({
    required this.id,
    required this.name,
    required this.summary,
    required this.goal,
    required this.daysPerWeek,
    required this.equipment,
    required this.progression,
    required MesoImportData Function() builder,
  }) : _builder = builder;

  final String id;
  final String name;
  final String summary;
  final StarterGoal goal;
  final int daysPerWeek;
  final List<String> equipment;
  final String progression;
  final MesoImportData Function() _builder;

  MesoImportData build() => _builder();
}
