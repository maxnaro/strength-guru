import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:strength_guru_core/models/meso_import_data.dart';
import 'package:strength_guru_core/models/plan_advisory.dart';
import 'package:strength_guru_core/services/llm_service.dart';
import 'package:strength_guru_core/services/volume_validator.dart';
import 'package:http/http.dart' as http;

import '../lib/training_research.dart';

typedef _Scenario = ({
  String name,
  int weeks,
  int days,
  String brief,
  String goal,
  String experience,
  String sport,
  List<String> movements,
  List<int> weekdays,
  List<({String name, String group})> exerciseLibrary,
});

const _scenarios = <_Scenario>[
  (
    name: 'three_day',
    goal: 'mix',
    experience: 'intermediate',
    sport: '',
    movements: ['squat', 'bench', 'deadlift', 'overhead press'],
    weekdays: [],
    exerciseLibrary: [],
    weeks: 5,
    days: 3,
    brief:
        'A practical three-day full-body strength program for an intermediate lifter. '
        'Prioritize squat, bench press, deadlift, and overhead press; allow 60 minutes per session. '
        'Use moderate volume and balanced accessories. Weeks 1–4 build gradually; week 5 is a clear deload.',
  ),
  (
    name: 'four_day',
    goal: 'mix',
    experience: 'intermediate',
    sport: '',
    movements: ['squat', 'bench', 'deadlift', 'overhead press'],
    weekdays: [],
    exerciseLibrary: [],
    weeks: 5,
    days: 4,
    brief:
        'A practical four-day upper/lower strength and hypertrophy program for an intermediate lifter. '
        'Prioritize squat, bench press, deadlift, and overhead press; allow 60 minutes per session. '
        'Use balanced weekly volume. Weeks 1–4 build gradually; week 5 is a clear deload.',
  ),
  (
    name: 'sixteen_week',
    goal: 'mix',
    experience: 'intermediate',
    sport: '',
    movements: ['squat', 'bench', 'deadlift', 'overhead press'],
    weekdays: [],
    exerciseLibrary: [],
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
  final mode = options['mode']!;
  if (!['knowledge', 'production', 'regression'].contains(mode)) {
    throw ArgumentError('mode must be knowledge, production or regression');
  }
  final allScenarios = options['cases']!.isEmpty
      ? _scenarios
      : _loadScenarios(options['cases']!);
  final researchByGoal = <String, String>{};
  final selectedGeneration = options['generation'] ?? 'both';
  if (!['both', 'old', 'new'].contains(selectedGeneration)) {
    throw ArgumentError('generation must be both, old or new');
  }
  final scenarios = selectedScenario == null
      ? allScenarios
      : allScenarios
            .where((scenario) => scenario.name == selectedScenario)
            .toList();
  if (scenarios.isEmpty)
    throw ArgumentError('Unknown scenario: $selectedScenario');
  final artifactPath = options['artifacts']!;
  final artifacts = artifactPath.isEmpty
      ? null
      : File(artifactPath).openWrite();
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
    if (mode == 'regression') {
      await _runRegressions(client, endpoint, options['model']!);
      return;
    }
    for (var round = 1; round <= rounds; round++) {
      for (final scenario in scenarios) {
        final research = mode == 'production'
            ? await _research(
                scenario.goal,
                researchByGoal,
                options['research-cache']!,
              )
            : '';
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
                        model: options['model']!,
                        includeCoachingGuidance: mode == 'production',
                        compactGeneration: compact,
                        onInferenceMetric: metrics.add,
                      )
                      .interpretDescription(
                        scenario.brief,
                        scenario.weeks,
                        apiUrl: endpoint
                            .resolve('/v1/chat/completions')
                            .toString(),
                        experienceLevel: scenario.experience,
                        goal: scenario.goal,
                        sportContext: scenario.sport,
                        research: research,
                        exerciseLibrary: scenario.exerciseLibrary,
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
              checks = _validate(
                data,
                scenario.days,
                scenario.weeks,
                scenario.movements,
                scenario.weekdays,
              );
              if (scenario.exerciseLibrary.isNotEmpty) {
                final catalog = {
                  for (final exercise in scenario.exerciseLibrary)
                    exercise.name: exercise.group,
                };
                final exercises = trainingDays.expand((day) => day.exercises);
                final reused = exercises
                    .where((e) => catalog[e.name] == e.muscleGroup)
                    .length;
                checks.add(
                  'W: reused catalog entries on $reused/$exerciseCount exercises',
                );
              }
              result = checks.every((check) => check.startsWith('W:'))
                  ? 'pass'
                  : 'fail';
              final volume = VolumeValidator.assess(
                data,
                experienceLevel: scenario.experience,
                goal: scenario.goal,
              );
              artifacts?.writeln(
                jsonEncode({
                  'volumeInRange': volume.inRange,
                  'volumeChecked': volume.checked,
                  'scenario': scenario.name,
                  'round': round,
                  'repetition': repetition,
                  'mode': mode,
                  'generation': compact ? 'new' : 'old',
                  'status': result,
                  'plan': data.toJson(),
                  'checks': checks,
                  'advisories': [
                    for (final advisory in data.advisories)
                      {
                        'severity': advisory.severity.name,
                        'scope': advisory.scope,
                        'message': advisory.message,
                        'source': advisory.source,
                      },
                  ],
                }),
              );
            } catch (error) {
              artifacts?.writeln(
                jsonEncode({
                  'scenario': scenario.name,
                  'round': round,
                  'repetition': repetition,
                  'mode': mode,
                  'generation': compact ? 'new' : 'old',
                  'status': 'error',
                }),
              );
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
    await artifacts?.close();
  }
}

Future<void> _runRegressions(
  http.Client client,
  Uri endpoint,
  String model,
) async {
  final url = endpoint.resolve('/v1/chat/completions').toString();
  final metrics = <Map<String, Object?>>[];
  final llm = LlmService(
    client: client,
    model: model,
    strictOutputs: true,
    onInferenceMetric: metrics.add,
  );
  const bench = ImportWeekTarget(weekIdx: 0, reps: [8, 8, 8], rir: [2, 2, 2]);
  final benchPlan = MesoImportData(
    name: 'Benchmark',
    numWeeks: 1,
    days: [
      ImportDay(
        dayIdx: 0,
        label: 'Push',
        exercises: [
          ImportExercise(
            name: 'Bench Press',
            muscleGroup: 'chest',
            weekTargets: [bench],
          ),
        ],
      ),
      ImportDay(dayIdx: 1, label: 'Rest', exercises: []),
    ],
  );
  Future<void> run(String name, Future<List<String>> Function() check) async {
    await _waitForIdle(client, endpoint);
    final timer = Stopwatch()..start();
    metrics.clear();
    var status = 'pass';
    var checks = <String>[];
    try {
      checks = await check().timeout(const Duration(minutes: 5));
      if (checks.isNotEmpty) status = 'fail';
    } catch (error) {
      status = 'error';
      stderr.writeln('$name failed: $error');
    }
    if (status != 'pass') exitCode = 1;
    stdout.writeln(
      '$name,1,new,${(timer.elapsedMilliseconds / 1000).toStringAsFixed(1)},,,'
      '$status,"${checks.join('; ')}","${jsonEncode(metrics).replaceAll('"', '""')}"',
    );
  }

  await run('csv_fidelity', () async {
    final result = await llm.interpretPlan(
      'Week 1,Exercise,Sets,Reps,RPE\nDAY 1,,,,\n,Bench Press,3,8,8\n',
      apiUrl: url,
    );
    final exercises = result.days.expand((day) => day.exercises).toList();
    return [
      if (result.numWeeks != 1 || result.skippedDayLabels.isNotEmpty)
        'CSV week coverage changed',
      if (exercises.length != 1 ||
          exercises.single.name.toLowerCase() != 'bench press' ||
          jsonEncode(
                exercises.single.weekTargets.map((w) => w.toJson()).toList(),
              ) !=
              jsonEncode([bench.toJson()]))
        'CSV exercise or set prescription changed',
    ];
  });
  await run('advisory_fix', () async {
    final result = await llm.fixPlanAdvisories(benchPlan, const [
      PlanAdvisory(
        severity: AdvisorySeverity.warn,
        scope: 'Bench Press',
        message:
            'Increase Bench Press to exactly four sets of 8 at RIR 2 in week 1.',
      ),
    ], apiUrl: url);
    final expected = jsonEncode([
      const ImportWeekTarget(
        weekIdx: 0,
        reps: [8, 8, 8, 8],
        rir: [2, 2, 2, 2],
      ).toJson(),
    ]);
    return [
      if (result.numWeeks != 1 ||
          result.days.length != 2 ||
          jsonEncode(result.days[1].toJson()) !=
              jsonEncode(benchPlan.days[1].toJson()))
        'Fix changed week count or rest day',
      if (result.days.isEmpty ||
          result.days.first.exercises.length != 1 ||
          result.days.first.exercises.single.name.toLowerCase() !=
              'bench press' ||
          jsonEncode(
                result.days.first.exercises.single.weekTargets
                    .map((w) => w.toJson())
                    .toList(),
              ) !=
              expected)
        'Fix did not apply requested set prescription',
    ];
  });
}

List<String> _validate(
  MesoImportData data,
  int requestedDays,
  int requestedWeeks,
  List<String> movements,
  List<int> weekdays,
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
  if (weekdays.isNotEmpty &&
      !trainingDays.map((day) => day.dayIdx).toSet().containsAll(weekdays)) {
    failures.add('training days do not match requested weekdays');
  }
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
  for (final movement in movements) {
    final found = movement == 'overhead press'
        ? allNames.contains('overhead press') ||
              allNames.contains('military press') ||
              allNames.contains('shoulder press')
        : allNames.contains(movement);
    if (!found) {
      final findings = weekdays.isEmpty ? warnings : failures;
      findings.add('missing requested lift: $movement');
    }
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
    'mode': 'production',
    'model': 'strength-guru',
    'cases': '',
    'artifacts': '',
    'research-cache': '',
  };
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (!arg.startsWith('--') || i + 1 == args.length) {
      throw ArgumentError('Expected a benchmark option and its value.');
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

List<_Scenario> _loadScenarios(String path) => [
  for (final line in File(path).readAsLinesSync())
    if (line.trim().isNotEmpty) _readScenario(jsonDecode(line) as Map),
];

_Scenario _readScenario(Map row) {
  final scenario = row['scenario'] as Map;
  return (
    name: row['id'] as String,
    weeks: scenario['numWeeks'] as int,
    days: scenario['trainingDays'] as int,
    brief: scenario['description'] as String,
    goal: scenario['goal'] as String,
    experience: scenario['experienceLevel'] as String,
    sport: scenario['sportContext'] as String,
    movements: List<String>.from(scenario['requiredMovements'] as List),
    weekdays: List<int>.from(scenario['weekdays'] as List? ?? const []),
    exerciseLibrary: [
      for (final entry in scenario['exerciseLibrary'] as List? ?? const [])
        (name: entry['name'] as String, group: entry['group'] as String),
    ],
  );
}

Future<String> _research(
  String goal,
  Map<String, String> cache,
  String path,
) async {
  final file = path.isEmpty ? null : File(path);
  if (cache.isEmpty && file != null && file.existsSync()) {
    final saved = jsonDecode(await file.readAsString()) as Map;
    cache.addAll(Map<String, String>.from(saved));
  }
  if (cache.containsKey(goal)) return cache[goal]!;
  final result = await fetchTrainingResearch(goal);
  cache[goal] = result;
  await file?.writeAsString(jsonEncode(cache));
  return result;
}
