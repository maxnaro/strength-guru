import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:strength_guru_core/models/meso_import_data.dart';
import 'package:strength_guru_core/services/llm_service.dart';
import 'package:http/http.dart' as http;

const _scenarios = <({String name, int weeks, int days, String brief})>[
  (
    name: 'three_day',
    weeks: 5,
    days: 3,
    brief:
        'A practical three-day full-body strength program for an intermediate lifter. '
        'Prioritize squat, bench press, deadlift, and overhead press; allow 60 minutes per session. '
        'Use moderate volume and balanced accessories. Weeks 1–4 build gradually; week 5 is a clear deload.',
  ),
  (
    name: 'four_day',
    weeks: 5,
    days: 4,
    brief:
        'A practical four-day upper/lower strength and hypertrophy program for an intermediate lifter. '
        'Prioritize squat, bench press, deadlift, and overhead press; allow 60 minutes per session. '
        'Use balanced weekly volume. Weeks 1–4 build gradually; week 5 is a clear deload.',
  ),
  (
    name: 'sixteen_week',
    weeks: 16,
    days: 4,
    brief:
        'A sixteen-week four-day upper/lower strength and hypertrophy plan for an intermediate lifter. '
        'Prioritize squat, bench press, deadlift, and overhead press; allow 60 minutes per session. '
        'Use gradual, recoverable progression, vary rep emphasis across phases, balance weekly volume, '
        'and deload in weeks 5, 10 and 15.',
  ),
];

Future<void> main(List<String> args) async {
  final options = _parseArgs(args);
  final endpoint = Uri.parse(options['url']!);
  final iterations = int.parse(options['iterations']!);
  final rounds = int.parse(options['rounds']!);
  final selectedScenario = options['scenario'];
  final selectedGeneration = options['generation'] ?? 'both';
  if (!['both', 'old', 'new'].contains(selectedGeneration)) {
    throw ArgumentError('generation must be both, old or new');
  }
  final scenarios = selectedScenario == null
      ? _scenarios
      : _scenarios
            .where((scenario) => scenario.name == selectedScenario)
            .toList();
  if (scenarios.isEmpty)
    throw ArgumentError('Unknown scenario: $selectedScenario');
  final client = http.Client();
  final metrics = <Map<String, Object?>>[];
  try {
    final health = await client
        .get(endpoint.resolve('/health'))
        .timeout(const Duration(seconds: 4));
    if (health.statusCode != 200) {
      throw StateError('Inference health returned ${health.statusCode}.');
    }
    stdout.writeln(
      'scenario,round,generation,seconds,trainingDays,exercises,status,checks,metrics',
    );
    for (var round = 1; round <= rounds; round++) {
      for (final scenario in scenarios) {
        for (final compact
            in selectedGeneration == 'old'
                ? [false]
                : selectedGeneration == 'new'
                ? [true]
                : [false, true]) {
          for (var repetition = 1; repetition <= iterations; repetition++) {
            await _waitForIdle(client, endpoint);
            metrics.clear();
            final watch = Stopwatch()..start();
            var result = 'error';
            var dayCount = 0;
            var exerciseCount = 0;
            var checks = <String>[];
            final generationClient = http.Client();
            try {
              final data =
                  await LlmService(
                        client: generationClient,
                        compactGeneration: compact,
                        onInferenceMetric: metrics.add,
                      )
                      .interpretDescription(
                        scenario.brief,
                        scenario.weeks,
                        apiUrl: endpoint
                            .resolve('/v1/chat/completions')
                            .toString(),
                        experienceLevel: 'intermediate',
                        goal: 'mix',
                        trainingDays: scenario.days,
                      )
                      .timeout(const Duration(minutes: 5));
              final trainingDays = data.days
                  .where((day) => day.exercises.isNotEmpty)
                  .toList();
              dayCount = trainingDays.length;
              exerciseCount = trainingDays.fold<int>(
                0,
                (count, day) => count + day.exercises.length,
              );
              checks = _validate(data, scenario.days, scenario.weeks);
              result = checks.every((check) => check.startsWith('W:'))
                  ? 'pass'
                  : 'fail';
            } catch (error) {
              stderr.writeln(
                '${scenario.name} ${compact ? 'new' : 'old'} '
                'round=$round repetition=$repetition failed: $error',
              );
            } finally {
              generationClient.close();
            }
            watch.stop();
            final metricText = jsonEncode(metrics);
            stdout.writeln(
              '${scenario.name},$round,${compact ? 'new' : 'old'},'
              '${(watch.elapsedMilliseconds / 1000).toStringAsFixed(1)},'
              '$dayCount,$exerciseCount,$result,"${checks.join('; ').replaceAll('"', '""')}",'
              '"${metricText.replaceAll('"', '""')}"',
            );
            await Future<void>.delayed(const Duration(seconds: 8));
          }
        }
      }
    }
  } finally {
    client.close();
  }
}

List<String> _validate(
  MesoImportData data,
  int requestedDays,
  int requestedWeeks,
) {
  final failures = <String>[];
  final warnings = <String>[];
  final trainingDays = data.days
      .where((day) => day.exercises.isNotEmpty)
      .toList();
  if (data.numWeeks != requestedWeeks)
    failures.add('weeks ${data.numWeeks}/$requestedWeeks');
  if (trainingDays.length != requestedDays)
    failures.add('training days ${trainingDays.length}/$requestedDays');
  if (data.skippedDayLabels.isNotEmpty)
    failures.add('skipped days: ${data.skippedDayLabels.join(', ')}');
  final dayIndices = data.days.map((day) => day.dayIdx).toList();
  if (dayIndices.toSet().length != dayIndices.length)
    failures.add('duplicate weekday index');
  if (dayIndices.any((index) => index < 0 || index > 6))
    failures.add('weekday index outside 0–6');
  if (trainingDays.any((day) => day.label.trim().isEmpty))
    failures.add('blank session name');
  final allNames = trainingDays
      .expand((day) => day.exercises)
      .map((exercise) => exercise.name.toLowerCase())
      .join(' ');
  for (final movement in ['squat', 'bench', 'deadlift', 'overhead press']) {
    final found = movement == 'overhead press'
        ? allNames.contains('overhead press') ||
              allNames.contains('military press') ||
              allNames.contains('shoulder press')
        : allNames.contains(movement);
    if (!found) warnings.add('missing requested lift: $movement');
  }
  var changingExercises = 0;
  var checkedExercises = 0;
  for (final day in trainingDays) {
    final names = day.exercises
        .map((exercise) => exercise.name.trim().toLowerCase())
        .toList();
    if (names.any((name) => name.isEmpty))
      failures.add('blank exercise name on ${day.label}');
    if (names.toSet().length != names.length)
      failures.add('duplicate exercise on ${day.label}');
    for (final exercise in day.exercises) {
      final covered = exercise.weekTargets
          .map((target) => target.weekIdx)
          .toSet();
      final expectedWeeks = List.generate(
        requestedWeeks,
        (week) => week,
      ).toSet();
      if (covered.length != exercise.weekTargets.length)
        failures.add('duplicate week target for ${exercise.name}');
      if (!covered.containsAll(expectedWeeks) ||
          covered.length != expectedWeeks.length)
        failures.add('incomplete week coverage for ${exercise.name}');
      if (covered.any((week) => week < 0 || week >= requestedWeeks))
        failures.add('out-of-range week target for ${exercise.name}');
      checkedExercises++;
      final prescriptions = exercise.weekTargets
          .map((target) => '${target.reps}/${target.rir}')
          .toSet();
      if (covered.length > 1 && prescriptions.length > 1) changingExercises++;
      if (exercise.weekTargets.any(
        (target) =>
            target.reps.isEmpty || target.reps.length != target.rir.length,
      )) {
        failures.add('invalid set target lengths for ${exercise.name}');
      }
    }
  }
  if (checkedExercises > 0)
    warnings.add(
      'W: targets change on $changingExercises/$checkedExercises exercises',
    );
  if (requestedWeeks == 5) {
    _checkDeload(trainingDays, 4, warnings);
  } else if (requestedWeeks == 16) {
    for (final week in [4, 9, 14]) {
      _checkDeload(trainingDays, week, warnings);
    }
  }
  return [...failures, ...warnings].toSet().toList();
}

void _checkDeload(List<ImportDay> days, int week, List<String> warnings) {
  var compliant = 0;
  var covered = 0;
  for (final exercise in days.expand((day) => day.exercises)) {
    final byWeek = {
      for (final target in exercise.weekTargets) target.weekIdx: target,
    };
    final current = byWeek[week];
    final previous = byWeek[week - 1];
    if (current == null || previous == null) continue;
    covered++;
    if (current.reps.length < previous.reps.length ||
        (current.rir.isNotEmpty &&
            previous.rir.isNotEmpty &&
            current.rir.last > previous.rir.last)) {
      compliant++;
    }
  }
  warnings.add(
    'W: deload week ${week + 1}: reduced sets/effort on $compliant/$covered exercises',
  );
}

Future<void> _waitForIdle(http.Client client, Uri endpoint) async {
  final until = DateTime.now().add(const Duration(minutes: 3));
  while (DateTime.now().isBefore(until)) {
    final response = await client
        .get(endpoint.resolve('/slots'))
        .timeout(const Duration(seconds: 5));
    if (response.statusCode != 200) {
      throw StateError(
        'Could not inspect inference slots (${response.statusCode}).',
      );
    }
    final slots = jsonDecode(response.body) as List<dynamic>;
    if (slots.every((slot) => slot['is_processing'] != true)) return;
    await Future<void>.delayed(const Duration(seconds: 5));
  }
  throw StateError(
    'Inference stayed busy; stopping to avoid queueing behind another request.',
  );
}

Map<String, String> _parseArgs(List<String> args) {
  final options = <String, String>{
    'url': 'http://127.0.0.1:18080',
    'iterations': '1',
    'rounds': '3',
    'scenario': 'all',
    'generation': 'both',
  };
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (!arg.startsWith('--') || i + 1 == args.length) {
      throw ArgumentError(
        'Expected --url, --iterations, --rounds, --scenario or --generation with a value.',
      );
    }
    final key = arg.substring(2);
    if (!options.containsKey(key)) throw ArgumentError('Unknown option: $arg');
    options[key] = args[++i];
  }
  final iterations = int.tryParse(options['iterations']!);
  final rounds = int.tryParse(options['rounds']!);
  if (options['scenario'] == 'all') options.remove('scenario');
  if (options['generation'] == 'both') options.remove('generation');
  if (iterations == null || iterations < 1 || rounds == null || rounds < 1) {
    throw ArgumentError('iterations and rounds must be positive integers.');
  }
  return options;
}
