import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';
import 'package:strength_guru_core/models/meso_import_data.dart';
import 'package:strength_guru_core/services/llm_service.dart';

const _url = 'http://llm.test/v1/chat/completions';

String _outline({int trainingDays = 1}) {
  final labels = ['Upper', 'Lower'];
  final briefs = [
    for (var dayIdx = 0; dayIdx < trainingDays; dayIdx++)
      {
        'dayIdx': dayIdx,
        'label': labels[dayIdx],
        'muscles': ['chest'],
        'setBudget': {'chest': 3},
        'primaryCompounds': ['Bench Press $dayIdx'],
      },
  ];
  return jsonEncode({'name': 'Test plan', 'briefs': briefs});
}

String _session({int weekCount = 2}) => jsonEncode({
  'label': 'Upper',
  'exercises': [
    {
      'name': 'Bench Press',
      'group': 'chest',
      'weekTargets': [
        for (var week = 0; week < weekCount; week++)
          [week, 2, 8 + week, 3, 1, 6 + week, 2],
      ],
    },
  ],
});

http.Response _completion(String content, {String finishReason = 'stop'}) =>
    http.Response(
      jsonEncode({
        'choices': [
          {
            'message': {'content': content},
            'finish_reason': finishReason,
          },
        ],
      }),
      200,
      headers: {'content-type': 'application/json'},
    );

Future<MesoImportData> _generate(
  List<String> responses,
  List<Map<String, dynamic>> requests, {
  int trainingDays = 1,
}) async {
  var index = 0;
  final client = MockClient((request) async {
    requests.add(jsonDecode(request.body) as Map<String, dynamic>);
    return _completion(responses[index++]);
  });
  return LlmService(
    client: client,
    compactGeneration: true,
  ).interpretDescription(
    'Build an upper body plan',
    2,
    apiUrl: _url,
    trainingDays: trainingDays,
  );
}

void main() {
  test('fix splits context overflow and retains structured output', () async {
    final input = MesoImportData(
      name: 'Block',
      numWeeks: 1,
      days: [
        for (final index in [0, 2])
          ImportDay(dayIdx: index, label: 'Rest', exercises: []),
      ],
    );
    final bodies = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      bodies.add(body);
      if (bodies.length == 1) {
        return http.Response(
          '{"error":{"type":"exceed_context_size_error"}}',
          400,
        );
      }
      if (bodies.length == 4) return _completion('{"advisories":[]}');
      final prompt = body['messages'][0]['content'] as String;
      return _completion(
        prompt.split('CURRENT PLAN JSON:\n').last.split('\n').first,
      );
    });
    final result = await LlmService(
      client: client,
      strictOutputs: true,
    ).fixPlanAdvisories(input, [], apiUrl: _url);
    expect(result.toJson(), input.toJson());
    expect(bodies, hasLength(4));
    expect(bodies.every((body) => body.containsKey('response_format')), isTrue);
    for (final body in bodies.skip(1).take(2)) {
      final schema = body['response_format']['schema'];
      expect(schema['properties']['days']['maxItems'], 1);
    }
  });

  ImportExercise planned(String name, List<int> setsByWeek) => ImportExercise(
    name: name,
    muscleGroup: 'chest',
    weekTargets: [
      for (final (week, sets) in setsByWeek.indexed)
        ImportWeekTarget(
          weekIdx: week,
          reps: List.filled(sets, 8),
          rir: List.filled(sets, 2),
        ),
    ],
  );

  test('fix splits a plan whose reply was cut off', () async {
    final input = MesoImportData(
      name: 'Block',
      numWeeks: 1,
      days: [
        for (final day in [0, 2])
          ImportDay(
            dayIdx: day,
            label: 'Push',
            exercises: [
              planned('Dips', [3]),
            ],
          ),
      ],
    );
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      if (requests == 1) return _completion('{"name":', finishReason: 'length');
      if (requests == 4) return _completion('{"advisories":[]}');
      final prompt = jsonDecode(request.body)['messages'][0]['content'];
      return _completion(
        (prompt as String).split('CURRENT PLAN JSON:\n').last.split('\n').first,
      );
    });
    final result = await LlmService(
      client: client,
      strictOutputs: true,
    ).fixPlanAdvisories(input, [], apiUrl: _url);
    expect(result.toJson(), input.toJson());
    expect(requests, 4);
  });

  test('a revision has room to return the whole plan', () async {
    final input = MesoImportData(
      name: 'Block',
      numWeeks: 6,
      days: [
        ImportDay(
          dayIdx: 0,
          label: 'Push',
          exercises: [
            for (var i = 0; i < 30; i++)
              planned('Press $i', [3, 3, 0, 3, 3, 3]),
          ],
        ),
      ],
    );
    final limits = <int>[];
    final client = MockClient((request) async {
      final body = jsonDecode(request.body);
      limits.add(body['max_tokens'] as int);
      if (limits.length > 1) return _completion('{"advisories":[]}');
      return _completion(jsonEncode(input.toJson()));
    });
    final result = await LlmService(client: client, strictOutputs: true)
        .fixPlanAdvisories(
          input,
          [],
          apiUrl: _url,
          revisionRequest: 'Keep it the same',
        );
    expect(result.toJson(), input.toJson());
    expect(limits.first, greaterThan(4096));
  });

  test('a revision keeps an exercise order that varies by week', () async {
    ImportExercise ordered(String name, int first, int second) =>
        ImportExercise(
          name: name,
          muscleGroup: 'chest',
          weekTargets: [
            for (final (week, position) in [first, second].indexed)
              ImportWeekTarget(
                weekIdx: week,
                reps: [8],
                rir: [2],
                position: position,
              ),
          ],
        );
    final input = MesoImportData(
      name: 'Block',
      numWeeks: 2,
      days: [
        ImportDay(
          dayIdx: 0,
          label: 'Push',
          exercises: [ordered('Dips', 0, 1), ordered('Bench Press', 1, 0)],
        ),
      ],
    );
    var requests = 0;
    final client = MockClient((request) async {
      if (requests++ > 0) return _completion('{"advisories":[]}');
      final prompt = jsonDecode(request.body)['messages'][0]['content'];
      expect(prompt, isNot(contains('position')));
      return _completion(
        (prompt as String)
            .split('CURRENT PLAN JSON:\n')
            .last
            .split('\n')
            .first
            .replaceAll('Dips', 'Push-Up'),
      );
    });
    final revised = await LlmService(client: client, strictOutputs: true)
        .fixPlanAdvisories(
          input,
          [],
          apiUrl: _url,
          revisionRequest: 'Replace dips',
        );
    final day = revised.asPrescribedEachWeek().days.single;
    List<String> names(int week) => [
      for (final exercise in day.exercisesForWeek(week)) exercise.name,
    ];
    expect(names(0), ['Push-Up', 'Bench Press']);
    expect(names(1), ['Bench Press', 'Push-Up']);
  });

  test('a revision can change the order an exercise has each week', () async {
    MesoImportData input() => MesoImportData(
      name: 'Block',
      numWeeks: 2,
      days: [
        ImportDay(
          dayIdx: 0,
          label: 'Push',
          exercises: [
            for (final (name, positions) in [
              ('Dips', [0, 1]),
              ('Bench Press', [1, 0]),
            ])
              ImportExercise(
                name: name,
                muscleGroup: 'chest',
                weekTargets: [
                  for (final (week, position) in positions.indexed)
                    ImportWeekTarget(
                      weekIdx: week,
                      reps: [8],
                      rir: [2],
                      position: position,
                    ),
                ],
              ),
          ],
        ),
      ],
    );
    Future<List<List<String>>> revise(
      void Function(Map<String, dynamic> day) change,
    ) async {
      var requests = 0;
      final client = MockClient((request) async {
        if (requests++ > 0) return _completion('{"advisories":[]}');
        final prompt =
            jsonDecode(request.body)['messages'][0]['content'] as String;
        final plan =
            jsonDecode(
                  prompt.split('CURRENT PLAN JSON:\n').last.split('\n').first,
                )
                as Map<String, dynamic>;
        expect(prompt, contains('dayIdx 0, weekIdx 1: Bench Press, Dips'));
        change((plan['days'] as List).single as Map<String, dynamic>);
        return _completion(jsonEncode(plan));
      });
      final revised = await LlmService(client: client, strictOutputs: true)
          .fixPlanAdvisories(
            input(),
            [],
            apiUrl: _url,
            revisionRequest: 'Change the order',
          );
      final day = revised.asPrescribedEachWeek().days.single;
      return [
        for (var week = 0; week < 2; week++)
          [for (final exercise in day.exercisesForWeek(week)) exercise.name],
      ];
    }

    expect(await revise((_) {}), [
      ['Dips', 'Bench Press'],
      ['Bench Press', 'Dips'],
    ]);
    expect(await revise((day) => day['sameOrderEveryWeek'] = true), [
      ['Dips', 'Bench Press'],
      ['Dips', 'Bench Press'],
    ]);
    expect(
      await revise(
        (day) =>
            day['exercises'] = (day['exercises'] as List).reversed.toList(),
      ),
      [
        ['Bench Press', 'Dips'],
        ['Bench Press', 'Dips'],
      ],
    );
  });

  Future<MesoImportData> revise(
    MesoImportData input,
    void Function(List<dynamic> days) change,
  ) {
    final reply = jsonDecode(jsonEncode(input.toJson())) as Map<String, dynamic>;
    reply.remove('deloadWeeks');
    for (final day in reply['days'] as List) {
      if (input.hasWeekPositions) day['sameOrderEveryWeek'] = false;
      for (final exercise in day['exercises'] as List) {
        for (final target in exercise['weekTargets'] as List) {
          (target as Map).remove('position');
        }
      }
    }
    change(reply['days'] as List);
    var requests = 0;
    return LlmService(
      client: MockClient(
        (_) async => _completion(
          requests++ > 0 ? '{"advisories":[]}' : jsonEncode(reply),
        ),
      ),
      strictOutputs: true,
    ).fixPlanAdvisories(
      input,
      [],
      apiUrl: _url,
      revisionRequest: 'Change the plan',
    );
  }

  test('a CSV week that cannot be read is reported as skipped', () async {
    final plan =
        await LlmService(
          client: MockClient(
            (_) async => _completion(
              '{"label":"Day 1","exercises":[{"name":"Bench","muscleGroup":'
              '"chest","sets":"3","reps":"8"}]}',
            ),
          ),
        ).interpretPlan(
          'Week 1\nDay 1\nBench,3,8\nWeek 2: Add 2.5kg\nWeek 3\nDay 1\nBench,3,8',
          apiUrl: _url,
        );
    expect(plan.numWeeks, 3);
    expect(plan.skippedDayLabels, ['Week 2: Add 2.5kg']);
  });

  test('a revision keeps a repeated target or lists every week', () async {
    MesoImportData input() => MesoImportData(
      name: 'Block',
      numWeeks: 4,
      days: [
        ImportDay(
          dayIdx: 0,
          label: 'A',
          exercises: [
            planned('Bench', [3]),
          ],
        ),
      ],
    );
    final prompts = <String>[];
    Future<MesoImportData> reviseWeeks(
      List<int> weeks, {
      String name = 'Bench',
      String? request = 'Only one set in week 4',
    }) {
      return LlmService(
        client: MockClient((request) async {
          if (!request.body.contains('CURRENT PLAN JSON')) {
            return _completion('{"advisories":[]}');
          }
          prompts.add(request.body);
          return _completion(
            jsonEncode({
              'name': 'Block',
              'numWeeks': 4,
              'days': [
                {
                  'dayIdx': 0,
                  'label': 'A',
                  'exercises': [
                    {
                      'name': name,
                      'muscleGroup': 'chest',
                      'weekTargets': [
                        for (final week in weeks)
                          {
                            'weekIdx': week,
                            'reps': week == 3 ? [8] : [8, 8, 8],
                            'rir': week == 3 ? [2] : [2, 2, 2],
                          },
                      ],
                    },
                  ],
                },
              ],
            }),
          );
        }),
        strictOutputs: true,
      ).fixPlanAdvisories(
        input(),
        [],
        apiUrl: _url,
        revisionRequest: request,
      );
    }

    List<List<int>> repsOf(MesoImportData plan) => [
      for (var week = 0; week < 4; week++)
        plan.days.single.exercises.single.targetForWeek(week).reps,
    ];

    expect(repsOf(await reviseWeeks([0, 1, 2, 3])), [
      [8, 8, 8],
      [8, 8, 8],
      [8, 8, 8],
      [8],
    ]);
    expect(prompts.first, contains('applies to every week'));
    expect(prompts.first, isNot(contains('weekIdx\\\\":1')));
    for (final (name, request) in [
      ('Bench', 'Only one set in week 4'),
      ('Flyes', 'Only one set in week 4'),
      ('Bench', null),
      ('Flyes', null),
    ]) {
      expect(
        repsOf(await reviseWeeks([0], name: name, request: request)),
        List.filled(4, [8, 8, 8]),
      );
      expect(prompts.last, contains('applies to every week'));
      for (final weeks in [
        [0, 3],
        [3],
      ]) {
        await expectLater(
          reviseWeeks(weeks, name: name, request: request),
          throwsA(isA<LlmException>()),
        );
      }
    }
  });

  test('a revision leaves room to list every week of repeated targets', () async {
    final limits = <int>[];
    final input = MesoImportData(
      name: 'Block',
      numWeeks: 8,
      days: [
        for (var day = 0; day < 5; day++)
          ImportDay(
            dayIdx: day,
            label: 'Day $day',
            exercises: [
              for (var index = 0; index < 6; index++)
                planned('Exercise $day $index', [3]),
            ],
          ),
      ],
    );
    await LlmService(
      client: MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (limits.isEmpty) {
          limits.add(body['max_tokens'] as int);
          return _completion(jsonEncode(input.toJson()));
        }
        return _completion('{"advisories":[]}');
      }),
    ).fixPlanAdvisories(
      input,
      [],
      apiUrl: _url,
      revisionRequest: 'Make week 8 a deload',
    );
    expect(limits.single, greaterThan(5964));
  });

  test('a revision can move, remove or skip exercises in single weeks', () async {
    MesoImportData input() => MesoImportData(
      name: 'Block',
      numWeeks: 3,
      days: [
        ImportDay(
          dayIdx: 0,
          label: 'A',
          exercises: [
            planned('Dips', [3, 3, 3]),
            planned('Curl', [2, 2, 0]),
          ],
        ),
        ImportDay(
          dayIdx: 1,
          label: 'B',
          exercises: [
            planned('Squat', [3, 3, 3]),
          ],
        ),
      ],
    );
    final moved = await revise(input(), (days) {
      final from = days[0]['exercises'] as List;
      (days[1]['exercises'] as List).add(from.removeLast());
    });
    expect(moved.days[1].exercises.last.targetForWeek(2).reps, isEmpty);
    final skipped = await revise(input(), (days) {
      final target = days[1]['exercises'][0]['weekTargets'][1] as Map;
      target['reps'] = <int>[];
      target['rir'] = <int>[];
    });
    expect(skipped.days[1].exercises.single.targetForWeek(1).reps, isEmpty);
    await expectLater(
      revise(input(), (days) {
        for (final target in days[1]['exercises'][0]['weekTargets'] as List) {
          (target as Map)['reps'] = <int>[];
          target['rir'] = <int>[];
        }
      }),
      throwsA(isA<LlmException>()),
    );
  });

  test('an exercise added to a day keeps its place in reordered weeks', () async {
    ImportExercise ordered(String name, List<int?> positions) => ImportExercise(
      name: name,
      muscleGroup: 'chest',
      weekTargets: [
        for (final (week, position) in positions.indexed)
          ImportWeekTarget(
            weekIdx: week,
            reps: [8],
            rir: [2],
            position: position,
          ),
      ],
    );
    final revised = await revise(
      MesoImportData(
        name: 'Block',
        numWeeks: 2,
        days: [
          ImportDay(
            dayIdx: 0,
            label: 'A',
            exercises: [
              ordered('Dips', [null, 1]),
              ordered('Bench Press', [null, 0]),
            ],
          ),
        ],
      ),
      (days) {
        final exercises = days[0]['exercises'] as List;
        exercises.insert(0, {...exercises.first as Map, 'name': 'Push-Up'});
      },
    );
    expect(
      revised.days.single.trainedIn(1).map((exercise) => exercise.name),
      ['Push-Up', 'Bench Press', 'Dips'],
    );
  });

  test('an added exercise follows the last one trained that week', () async {
    ImportExercise ordered(String name, int? position) => ImportExercise(
      name: name,
      muscleGroup: 'chest',
      weekTargets: [
        const ImportWeekTarget(weekIdx: 0, reps: [8], rir: [2]),
        ImportWeekTarget(
          weekIdx: 1,
          reps: [if (position != null) 8],
          rir: [if (position != null) 2],
          position: position,
        ),
      ],
    );
    final revised = await revise(
      MesoImportData(
        name: 'Block',
        numWeeks: 2,
        days: [
          ImportDay(
            dayIdx: 0,
            label: 'A',
            exercises: [
              ordered('Dips', 1),
              ordered('Row', null),
              ordered('Curl', 0),
              ordered('Squat', 2),
            ],
          ),
        ],
      ),
      (days) {
        final exercises = days[0]['exercises'] as List;
        exercises.insert(2, {...exercises.first as Map, 'name': 'Push-Up'});
      },
    );
    expect(
      revised.days.single.trainedIn(1).map((exercise) => exercise.name),
      ['Curl', 'Dips', 'Push-Up', 'Squat'],
    );
  });

  test('a rest day named beside its number stays a rest day', () async {
    final prompts = <String>[];
    final service = LlmService(
      client: MockClient((request) async {
        prompts.add(request.body);
        final rest = !request.body.contains('Squat,3,5');
        return _completion(
          jsonEncode({
            'label': 'Day',
            'exercises': [
              if (!rest)
                {
                  'name': 'Squat',
                  'group': 'quads',
                  'sets': '3',
                  'reps': '5',
                  'rpe': '8',
                },
            ],
          }),
        );
      }),
      strictOutputs: true,
    );
    Future<MesoImportData> import(String secondWeek) => service.interpretPlan(
      'Week 1\nDAY 1\nSquat,3,5\nWeek 2\n$secondWeek',
      apiUrl: _url,
    );
    for (final rest in [
      'DAY 1,Rest,',
      'Week 2,DAY 1,Rest',
      'Week 2 DAY 1,Rest',
      'DAY 1 (Rest)',
      'Monday,Rest',
      'Week 2,Monday,Rest',
      'Upper A,Rest',
      'REST DAY\nTotal sets,12,60',
    ]) {
      final plan = await import(rest);
      expect(plan.skippedDayLabels, isEmpty, reason: rest);
      expect(plan.days.single.trainedIn(1), isEmpty, reason: rest);
    }
    final trained = await import(
      'DAY 1,Exercise,Sets,Reps,Rest\n,Squat,3,5,90s',
    );
    expect(trained.days.single.trainedIn(1), hasLength(1));
    expect(
      (await import('DAY 1,Exercise,Work,Rest\n,Squat,3,5 each,')).skippedDayLabels,
      isEmpty,
    );
  });

  test('a day that rests first is named after its training', () async {
    final plan =
        await LlmService(
          client: MockClient((request) async {
            final trained = request.body.contains('Squat,3,5');
            return _completion(
              jsonEncode({
                'label': trained ? 'Legs' : 'Rest',
                'exercises': [
                  if (trained)
                    {
                      'name': 'Squat',
                      'group': 'quads',
                      'sets': '3',
                      'reps': '5',
                      'rpe': '8',
                    },
                ],
              }),
            );
          }),
          strictOutputs: true,
        ).interpretPlan(
          'Week 1\nDAY 1,Rest\nWeek 2\nDAY 1\nSquat,3,5',
          apiUrl: _url,
        );
    expect(plan.days.single.label, 'Legs');
  });

  test('a replacement can keep the weeks its exercise skipped', () async {
    final input = MesoImportData(
      name: 'Block',
      numWeeks: 3,
      days: [
        ImportDay(
          dayIdx: 0,
          label: 'Push',
          exercises: [
            planned('Dips', [3, 0, 3]),
          ],
        ),
      ],
    );
    var requests = 0;
    final client = MockClient((_) async {
      if (requests++ > 0) return _completion('{"advisories":[]}');
      return _completion(
        jsonEncode(input.toJson()).replaceAll('Dips', 'Push-Up'),
      );
    });
    final revised = await LlmService(client: client, strictOutputs: true)
        .fixPlanAdvisories(
          input,
          [],
          apiUrl: _url,
          revisionRequest: 'Replace dips',
        );
    final exercise = revised.days.single.exercises.single;
    expect(exercise.name, 'Push-Up');
    expect(exercise.targetForWeek(1).reps, isEmpty);
    expect(requests, 2);
  });

  test('CSV weeks are matched by exercise name', () async {
    String day(List<(String, String, String)> exercises) => jsonEncode({
      'label': 'Day 1',
      'exercises': [
        for (final (name, sets, reps) in exercises)
          {
            'name': name,
            'group': 'other',
            'sets': sets,
            'reps': reps,
            'rpe': '8',
          },
      ],
    });
    final replies = [
      day([('Bench Press', '3', '8'), ('Squat', '4', '5'), ('Curl', '1', '6')]),
      day([
        ('Squat', '3', '3'),
        ('bench press', '4', '10'),
        ('Dips', '2', '9'),
        ('Curl', '1', '7'),
      ]),
    ].iterator;
    final plan = await LlmService(
      client: MockClient((_) async {
        replies.moveNext();
        return _completion(replies.current);
      }),
    ).interpretPlan('Week 1\nDAY 1\nx\nWeek 2\nDAY 1\ny', apiUrl: _url);
    final exercises = plan.days.single.exercises;
    expect(exercises.map((exercise) => exercise.name), [
      'Bench Press',
      'Dips',
      'Squat',
      'Curl',
    ]);
    expect(
      [
        for (final exercise in exercises)
          [for (var w = 0; w < 2; w++) exercise.targetForWeek(w).reps],
      ],
      [
        [
          [8, 8, 8],
          [10, 10, 10, 10],
        ],
        [
          [],
          [9, 9],
        ],
        [
          [5, 5, 5, 5],
          [3, 3, 3],
        ],
        [
          [6],
          [7],
        ],
      ],
    );
    final saved = MesoImportData.fromJson(
      jsonDecode(jsonEncode(plan.toJson())) as Map<String, dynamic>,
    ).asPrescribedEachWeek().days.single;
    expect(saved.exercisesForWeek(0).map((exercise) => exercise.name), [
      'Bench Press',
      'Squat',
      'Curl',
    ]);
    expect(saved.exercisesForWeek(1).map((exercise) => exercise.name), [
      'Squat',
      'Bench Press',
      'Dips',
      'Curl',
    ]);
  });

  test('unread and empty CSV weeks keep their place', () async {
    Future<List<List<String>>> weeks(String csv) async {
      final plan = await LlmService(
        client: MockClient(
          (request) async => _completion(
            request.body.contains('unread')
                ? 'nothing'
                : jsonEncode({
                    'label': 'Day',
                    'exercises': [
                      {
                        'name': 'Squat',
                        'group': 'quads',
                        'sets': '3',
                        'reps': '5',
                        'rpe': '8',
                      },
                    ],
                  }),
          ),
        ),
      ).interpretPlan(csv, apiUrl: _url);
      final day = plan.asPrescribedEachWeek().days.first;
      return [
        for (var week = 0; week < plan.numWeeks; week++)
          [for (final exercise in day.exercisesForWeek(week)) exercise.name],
      ];
    }

    expect(await weeks('Week 1\nDAY 1\nxa\nWeek 2\nDAY 1\nunread'), [
      ['Squat'],
      ['Squat'],
    ]);
    expect(await weeks('Week 1\nDAY 1\nxa\nWeek 2\n\nWeek 3\nDAY 1\nxa'), [
      ['Squat'],
      <String>[],
      ['Squat'],
    ]);
    expect(await weeks('Week 1\nDAY 1\nxa\nWeek 2\n'), [
      ['Squat'],
      <String>[],
    ]);
    expect(
      await weeks(
        'Week 1\nDAY 1\nxa\nDAY 2\nxb\n'
        'Week 2\nDAY 1 - Rest\nunread\nDAY 2\nxb\n'
        'Week 3\nDAY 1\nunread\nDAY 2\nxb',
      ),
      [
        ['Squat'],
        <String>[],
        ['Squat'],
      ],
    );
  });

  test('CSV days below a list of weeks are trained every week', () async {
    Future<List<List<String>>> weeks(String list) async {
      final plan = await LlmService(
        client: MockClient(
          (request) async => _completion(
            jsonEncode({
              'label': 'Day',
              'exercises': [
                for (final name in ['Bench', 'Squat'])
                  if (request.body.contains('$name,3'))
                    {
                      'name': name,
                      'group': 'other',
                      'sets': '3',
                      'reps': '5',
                      'rpe': '8',
                    },
              ],
            }),
          ),
        ),
      ).interpretPlan(
        '$list\nDay 1\nBench,3,8\nDay 2\nSquat,3,5',
        apiUrl: _url,
      );
      return [
        for (var week = 0; week < plan.numWeeks; week++)
          [
            for (final day in plan.asPrescribedEachWeek().days)
              for (final exercise in day.exercisesForWeek(week)) exercise.name,
          ],
      ];
    }

    expect(
      await weeks(
        'Week 1: RPE 7\nWeek 2: RPE 8\nWeek 3: RPE 9\nWeek 4: Deload',
      ),
      List.filled(4, ['Bench', 'Squat']),
    );
    expect(await weeks('Week 1: Rest\nWeek 2: Build'), [
      <String>[],
      ['Bench', 'Squat'],
    ]);
  });

  test('CSV week notes below the days keep every exercise', () async {
    final plan = await LlmService(
      client: MockClient(
        (request) async => _completion(
          jsonEncode({
            'label': '',
            'exercises': [
              for (final name in ['Bench', 'Squat'])
                if (request.body.contains('$name,3'))
                  {
                    'name': name,
                    'group': 'other',
                    'sets': '3',
                    'reps': '5',
                    'rpe': '8',
                  },
            ],
          }),
        ),
      ),
    ).interpretPlan(
      'Day 1\nBench,3,8\nDay 2\nSquat,3,5\nProgression\n'
      'Week 1,70%,RPE 7\nWeek 2,75%,RPE 8',
      apiUrl: _url,
    );
    expect(plan.numWeeks, 2);
    expect(plan.skippedDayLabels, isEmpty);
    expect(
      [
        for (final day in plan.asPrescribedEachWeek().days)
          for (var week = 0; week < 2; week++)
            day.exercisesForWeek(week).single.name,
      ],
      ['Bench', 'Bench', 'Squat', 'Squat'],
    );
  });

  test('an unread CSV session repeats the session before it', () async {
    final plan =
        await LlmService(
          client: MockClient((request) async {
            final body = request.body;
            if (body.contains('unread')) return _completion('nothing');
            return _completion(
              jsonEncode({
                'label': 'Day 1',
                'exercises': [
                  for (final name in ['Squat', if (body.contains('xa')) 'Curl'])
                    {
                      'name': name,
                      'group': 'quads',
                      'sets': '3',
                      'reps': '5',
                      'rpe': '8',
                    },
                ],
              }),
            );
          }),
        ).interpretPlan(
          'Week 1\nDAY 1\nxa\nWeek 2\nDAY 1\nunread\nWeek 3\nDAY 1\nxc',
          apiUrl: _url,
        );
    final day = plan.asPrescribedEachWeek().days.single;
    expect(
      [
        for (var week = 0; week < 3; week++)
          [for (final exercise in day.exercisesForWeek(week)) exercise.name],
      ],
      [
        ['Squat', 'Curl'],
        ['Squat', 'Curl'],
        ['Squat'],
      ],
    );
  });

  test('a CSV session missing from a week is a rest day that week', () async {
    Future<MesoImportData> import({String? failing}) =>
        LlmService(
          client: MockClient((request) async {
            if (failing != null && request.body.contains(failing)) {
              return _completion('unreadable');
            }
            return _completion(
              jsonEncode({
                'label': 'Day',
                'exercises': [
                  {
                    'name': 'Squat',
                    'group': 'quads',
                    'sets': '3',
                    'reps': '5',
                    'rpe': '8',
                  },
                ],
              }),
            );
          }),
        ).interpretPlan(
          'Week 1\nDAY 1\nxa\nDAY 2\nxb\nWeek 2\nDAY 1\nya\n'
          '${failing == null ? '' : 'DAY 2\n$failing\n'}',
          apiUrl: _url,
        );
    List<List<int>> trainingWeeks(MesoImportData plan) => [
      for (final day in plan.asPrescribedEachWeek().days)
        [
          for (var week = 0; week < 2; week++)
            if (day.exercisesForWeek(week).isNotEmpty) week,
        ],
    ];
    expect(trainingWeeks(await import()), [
      [0, 1],
      [0],
    ]);
    final partial = await import(failing: 'yb');
    expect(partial.skippedDayLabels, hasLength(1));
    expect(trainingWeeks(partial), [
      [0, 1],
      [0, 1],
    ]);
  });

  test(
    'generation keeps explicit catalog matches and preserves new variations',
    () async {
      const match = (name: 'Z-Press (Dumbbell)', group: 'shoulders');
      final library = [
        for (var i = 0; i < 130; i++) (name: 'Accessory $i', group: 'back'),
        match,
        (name: 'Single-arm Cable Row', group: 'back'),
        (name: 'Single Arm Cable Row', group: 'biceps'),
      ];
      final requestBodies = <Map<String, dynamic>>[];
      final session = {
        'label': 'Upper',
        'exercises': [
          {
            'name': ' z press dumbbell ',
            'group': 'chest',
            'weekTargets': [
              [0, 3, 5, 3],
            ],
          },
          {
            'name': 'Kettlebell Z-Press',
            'group': 'shoulders',
            'weekTargets': [
              [0, 3, 5, 3],
            ],
          },
          {
            'name': 'single arm cable row',
            'group': 'back',
            'weekTargets': [
              [0, 3, 5, 3],
            ],
          },
        ],
      };
      final replies = [
        _outline(),
        jsonEncode(session),
        '{"advisories":[]}',
      ].iterator;
      final result =
          await LlmService(
            compactGeneration: true,
            client: MockClient((request) async {
              requestBodies.add(
                jsonDecode(request.body) as Map<String, dynamic>,
              );
              expect(replies.moveNext(), isTrue);
              return _completion(replies.current);
            }),
          ).interpretDescription(
            'Use Z press dumbbell, Kettlebell Z-Press and a single arm cable row.',
            1,
            apiUrl: _url,
            trainingDays: 1,
            exerciseLibrary: library,
          );

      for (final request in requestBodies.take(2)) {
        final prompt = request['messages'][0]['content'] as String;
        final catalogJson = prompt
            .split('EXERCISE CATALOG (JSON data):\n')[1]
            .split('\n')
            .first;
        final rows = jsonDecode(catalogJson) as List;
        expect(
          rows,
          anyElement(equals({'name': match.name, 'group': match.group})),
        );
        expect(rows.length, lessThan(library.length));
        expect(
          prompt,
          contains('Honor the requested movement, equipment, and variation.'),
        );
      }
      expect(
        result.days.first.exercises.map(
          (e) => (name: e.name, group: e.muscleGroup),
        ),
        [
          match,
          (name: 'Kettlebell Z-Press', group: 'shoulders'),
          (name: 'single arm cable row', group: 'back'),
        ],
      );
    },
  );

  test(
    'catalog-aware fix preserves sparse targets after canonicalizing names',
    () async {
      final input = MesoImportData.fromJson({
        'name': 'Original',
        'numWeeks': 2,
        'days': [
          {
            'dayIdx': 0,
            'label': 'Upper',
            'exercises': [
              {
                'name': 'ring push ups',
                'muscleGroup': 'chest',
                'weekTargets': [
                  {
                    'weekIdx': 0,
                    'reps': [8],
                    'rir': [2],
                  },
                ],
              },
            ],
          },
        ],
      });
      final changed = input.toJson();
      final changedExercise =
          (changed['days'] as List).first['exercises'][0] as Map;
      changedExercise['name'] = 'RING PUSH-UPS';
      changedExercise['muscleGroup'] = 'triceps';
      final requests = <String>[];
      final replies = [jsonEncode(changed), '{"advisories":[]}'].iterator;
      final result =
          await LlmService(
            strictOutputs: true,
            client: MockClient((request) async {
              requests.add(
                jsonDecode(request.body)['messages'][0]['content'] as String,
              );
              expect(replies.moveNext(), isTrue);
              return _completion(replies.current);
            }),
          ).fixPlanAdvisories(
            input,
            [],
            apiUrl: _url,
            description: 'Keep rings.',
            exerciseLibrary: [(name: 'Ring Push-ups', group: 'chest')],
          );

      expect(
        requests.first,
        contains('{"name":"Ring Push-ups","group":"chest"}'),
      );
      expect(requests.first, contains('Keep rings.'));
      final exercise = result.days.single.exercises.single;
      expect(exercise.name, 'Ring Push-ups');
      expect(exercise.muscleGroup, 'chest');
      expect(exercise.weekTargets.single.weekIdx, 0);
    },
  );

  test('invalid payloads do not reach generation checkpoints', () async {
    final saved = <String, String>{};
    final metrics = <Map<String, Object?>>[];
    final replies = [
      '${_outline()} trailing text',
      _outline(),
      _session(weekCount: 1),
      _session(),
      '{"advisories":[{"severity":"error","scope":"program","message":"x"}]}',
    ].iterator;
    final client = MockClient((_) async {
      expect(replies.moveNext(), isTrue);
      return _completion(replies.current);
    });
    final result = await LlmService(
      client: client,
      compactGeneration: true,
      checkpoint: (key, request) async => saved[key] ??= await request(),
      onInferenceMetric: metrics.add,
    ).interpretDescription('Bench press', 2, apiUrl: _url, trainingDays: 1);

    expect(result.days.first.exercises, hasLength(1));
    expect(saved.keys.map((key) => key.split(':').take(3).join(':')), [
      'outline:-:1',
      'session:0:1',
    ]);
    expect(
      metrics.where((metric) => metric['stage'] == 'critic_failure'),
      hasLength(1),
    );
  });

  test('rejects an incomplete session when replaying checkpoints', () async {
    final saved = <String, String>{};
    final replies = [_outline(), _session(), '{"advisories":[]}'].iterator;
    final client = MockClient((_) async {
      expect(replies.moveNext(), isTrue);
      return _completion(replies.current);
    });
    Future<MesoImportData> generate() => LlmService(
      client: client,
      compactGeneration: true,
      checkpoint: (key, request) async => saved[key] ??= await request(),
    ).interpretDescription('Bench press', 2, apiUrl: _url, trainingDays: 1);
    await generate();
    final sessionKey = saved.keys.singleWhere(
      (key) => key.startsWith('session:'),
    );
    saved[sessionKey] = _session(weekCount: 1);

    final retry = await LlmService(
      client: MockClient((_) async => _completion(_session())),
      compactGeneration: true,
      checkpoint: (key, request) async => saved[key] ??= await request(),
    ).interpretDescription('Bench press', 2, apiUrl: _url, trainingDays: 1);
    expect(retry.days.first.exercises.single.weekTargets, hasLength(2));
    expect(saved.keys.any((key) => key.startsWith('session:0:1:')), isTrue);
  });

  test(
    'valid empty critic result checkpoints without a failure metric',
    () async {
      final saved = <String, String>{};
      final metrics = <Map<String, Object?>>[];
      final replies = [_outline(), _session(), '{"advisories":[]}'].iterator;
      final client = MockClient((_) async {
        expect(replies.moveNext(), isTrue);
        return _completion(replies.current);
      });
      await LlmService(
        client: client,
        compactGeneration: true,
        checkpoint: (key, request) async => saved[key] ??= await request(),
        onInferenceMetric: metrics.add,
      ).interpretDescription('Bench press', 2, apiUrl: _url, trainingDays: 1);
      expect(saved.keys.any((key) => key.startsWith('critic:')), isTrue);
      expect(
        metrics.map((metric) => metric['stage']),
        isNot(contains('critic_failure')),
      );
    },
  );

  test(
    'CSV validates completion before checkpointing and skips bad segments',
    () async {
      final saved = <String, String>{};
      final requestBodies = <Map<String, dynamic>>[];
      const valid =
          '{"label":"Lower","exercises":[{"name":"Squat","group":"quads","sets":"3","reps":"5","rpe":"8"}]}';
      final replies = ['```json\n$valid\n```', valid].iterator;
      final client = MockClient((request) async {
        requestBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        expect(replies.moveNext(), isTrue);
        return _completion(replies.current);
      });
      final result = await LlmService(
        client: client,
        strictOutputs: true,
        checkpoint: (key, request) async => saved[key] ??= await request(),
      ).interpretPlan('Push\nBench,3,5,8\nLower\nSquat,3,5,8', apiUrl: _url);

      expect(result.skippedDayLabels, ['Push']);
      expect(result.days.single.exercises.single.name, 'Squat');
      expect(saved.values, [valid]);
      expect(
        requestBodies.every(
          (body) => body['response_format']['type'] == 'json_schema',
        ),
        isTrue,
      );
    },
  );

  test(
    'strict CSV rejects an empty training extraction and accepts rest',
    () async {
      final saved = <String, String>{};
      final client = MockClient(
        (_) async => _completion('{"label":"Rest Day","exercises":[]}'),
      );
      final llm = LlmService(
        client: client,
        strictOutputs: true,
        checkpoint: (key, request) async => saved[key] ??= await request(),
      );
      await expectLater(
        llm.interpretPlan('Push\nBench,3,5,8', apiUrl: _url),
        throwsA(isA<LlmException>()),
      );
      expect(saved, isEmpty);
      final rest = await llm.interpretPlan('Rest Day', apiUrl: _url);
      expect(rest.days.single.label, 'Rest Day');
      expect(rest.days.single.exercises, isEmpty);
      expect(saved, hasLength(1));
    },
  );

  test(
    'fix retries incomplete plans and accepts reordered sparse exercises',
    () async {
      final input = MesoImportData.fromJson({
        'name': 'Original',
        'numWeeks': 2,
        'days': [
          {
            'dayIdx': 0,
            'label': 'Push',
            'exercises': [
              {
                'name': 'Bench Press',
                'muscleGroup': 'chest',
                'weekTargets': [
                  {
                    'weekIdx': 0,
                    'reps': [8],
                    'rir': [2],
                  },
                ],
              },
              {
                'name': 'Incline Press',
                'muscleGroup': 'chest',
                'weekTargets': [
                  {
                    'weekIdx': 1,
                    'reps': [10],
                    'rir': [3],
                  },
                ],
              },
            ],
          },
          {'dayIdx': 1, 'label': 'Rest', 'exercises': []},
        ],
      });
      final fixed = input.toJson();
      final trainingDay = (fixed['days'] as List).first as Map;
      trainingDay['exercises'] = (trainingDay['exercises'] as List).reversed
          .toList();
      final invalid = {
        ...fixed,
        'days': (fixed['days'] as List).take(1).toList(),
      };
      final replies = [
        jsonEncode(invalid),
        jsonEncode(fixed),
        '{"advisories":[]}',
      ].iterator;
      final saved = <String, String>{};
      final requestBodies = <Map<String, dynamic>>[];
      final client = MockClient((request) async {
        requestBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        expect(replies.moveNext(), isTrue);
        return _completion(replies.current);
      });
      final result = await LlmService(
        client: client,
        strictOutputs: true,
        checkpoint: (key, request) async => saved[key] ??= await request(),
      ).fixPlanAdvisories(input, [], apiUrl: _url);

      expect(result.toJson(), fixed);
      expect(saved.values, [jsonEncode(fixed), '{"advisories":[]}']);
      expect(
        requestBodies.every(
          (body) => body['response_format']['type'] == 'json_schema',
        ),
        isTrue,
      );
    },
  );

  test(
    'requested revisions can remove exercises without mutating the draft',
    () async {
      final input = MesoImportData.fromJson({
        'name': 'Upper',
        'numWeeks': 1,
        'days': [
          {
            'dayIdx': 0,
            'label': 'Upper',
            'exercises': [
              for (final name in ['Bench Press', 'Push-ups', 'Chest Fly'])
                {
                  'name': name,
                  'muscleGroup': 'chest',
                  'weekTargets': [
                    {
                      'weekIdx': 0,
                      'reps': [8],
                      'rir': [2],
                    },
                  ],
                },
            ],
          },
        ],
      });
      final proposal = input.toJson();
      (proposal['days'] as List).first['exercises'].removeRange(1, 3);
      final replies = [jsonEncode(proposal), '{"advisories":[]}'].iterator;
      final requests = <String>[];
      final revised =
          await LlmService(
            strictOutputs: true,
            client: MockClient((request) async {
              requests.add(
                jsonDecode(request.body)['messages'][0]['content'] as String,
              );
              expect(replies.moveNext(), isTrue);
              return _completion(replies.current);
            }),
          ).fixPlanAdvisories(
            input,
            [],
            apiUrl: _url,
            revisionRequest: 'Keep only the bench press',
          );
      expect(requests.first, contains('Keep only the bench press'));
      expect(revised.toJson(), proposal);
      expect(input.days.single.exercises, hasLength(3));
    },
  );

  test('replays compact generation from its stage checkpoints', () async {
    final responses = [_outline(), _session(), '{"advisories":[]}'];
    final saved = <String, String>{};
    var requests = 0;
    final client = MockClient((_) async => _completion(responses[requests++]));
    Future<Map<String, dynamic>> generate() async {
      final result =
          await LlmService(
            client: client,
            compactGeneration: true,
            checkpoint: (key, request) async => saved[key] ??= await request(),
          ).interpretDescription(
            'Build an upper body plan',
            2,
            apiUrl: _url,
            trainingDays: 1,
          );
      return result.toJson();
    }

    final first = await generate();
    expect(await generate(), first);
    expect(requests, 3);
    expect(saved.keys.map((key) => key.split(':').first), [
      'outline',
      'session',
      'critic',
    ]);
  });

  test(
    'sends schema constrained outline and compact session, then critic',
    () async {
      final requests = <Map<String, dynamic>>[];
      final result = await _generate([
        _outline(),
        _session(),
        '{"advisories":[]}',
      ], requests);

      expect(requests, hasLength(3));
      expect(requests[0]['response_format']['type'], 'json_schema');
      expect(
        requests[0]['messages'][0]['content'],
        contains('exactly 1 training days'),
      );
      expect(requests[1]['response_format']['type'], 'json_schema');
      expect(requests[1]['chat_template_kwargs'], {'enable_thinking': false});
      expect(
        requests[1]['messages'][0]['content'],
        contains('weekTargets entry is [weekIdx, sets, reps, rir'),
      );
      expect(
        requests[2]['messages'][0]['content'],
        contains('reviewing a generated mesocycle'),
      );
      expect(
        requests[1]['messages'][0]['content'],
        contains('0–1 RIR from the first training week'),
      );
      expect(requests[2]['messages'][0]['content'], contains('@RIR[3, 3, 2]'));
      expect(result.name, 'Test plan');
      expect(result.days.first.exercises.single.weekTargets[0].reps, [8, 8, 6]);
      expect(result.days.first.exercises.single.weekTargets[0].rir, [3, 3, 2]);
    },
  );

  test('retries an invalid outline before requesting a session', () async {
    final requests = <Map<String, dynamic>>[];
    final result = await _generate([
      '{"name":"bad","briefs":[{"dayIdx":0,"label":"Wrong day","primaryCompounds":["Stale lift"]},{"dayIdx":1,"label":"Another day"}]}',
      _outline(),
      _session(),
      '{"advisories":[]}',
    ], requests);

    expect(requests, hasLength(4));
    expect(
      requests[1]['messages'][0]['content'],
      contains('Previous response failed validation'),
    );
    final sessionPrompt = requests[2]['messages'][0]['content'] as String;
    expect(sessionPrompt, contains('Bench Press 0'));
    expect(sessionPrompt, isNot(contains('Stale lift')));
    expect(result.days.first.label, 'Upper');
    expect(result.days.first.exercises, hasLength(1));
  });

  test('retries invalid compact session with thinking enabled', () async {
    final requests = <Map<String, dynamic>>[];
    await _generate([
      _outline(),
      _session(weekCount: 1),
      _session(),
      '{"advisories":[]}',
    ], requests);

    expect(requests, hasLength(4));
    expect(requests[1]['chat_template_kwargs'], {'enable_thinking': false});
    expect(requests[2].containsKey('chat_template_kwargs'), isFalse);
    expect(
      requests[2]['messages'][0]['content'],
      contains('Previous response failed validation'),
    );
  });

  test('fails when all session retries are invalid', () async {
    final requests = <Map<String, dynamic>>[];
    await expectLater(
      _generate([
        _outline(),
        _session(weekCount: 1),
        _session(weekCount: 1),
        _session(weekCount: 1),
      ], requests),
      throwsA(isA<LlmException>()),
    );
    expect(requests, hasLength(4));
    expect(
      requests.last['messages'][0]['content'],
      contains('Previous response failed validation'),
    );
  });

  test('keeps a valid session when another day exhausts its retries', () async {
    final requests = <Map<String, dynamic>>[];
    final result = await _generate(
      [
        _outline(trainingDays: 2),
        _session(),
        _session(weekCount: 1),
        _session(weekCount: 1),
        _session(weekCount: 1),
        '{"advisories":[]}',
      ],
      requests,
      trainingDays: 2,
    );

    expect(requests, hasLength(6));
    expect(
      result.days
          .where((day) => day.exercises.isNotEmpty)
          .map((day) => day.label),
      ['Upper'],
    );
    expect(result.skippedDayLabels, ['Lower']);
  });

  test(
    'falls back when the endpoint rejects structured output options',
    () async {
      final requests = <Map<String, dynamic>>[];
      final responses = [_outline(), _session(), '{"advisories":[]}'];
      var responseIndex = 0;
      var rejectedOptions = false;
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        requests.add(body);
        if (!rejectedOptions && body.containsKey('response_format')) {
          rejectedOptions = true;
          return http.Response('{"error":"unsupported response_format"}', 400);
        }
        return _completion(responses[responseIndex++]);
      });

      final result = await LlmService(client: client, compactGeneration: true)
          .interpretDescription(
            'Build an upper body plan',
            2,
            apiUrl: _url,
            trainingDays: 1,
          );

      expect(result.days.first.exercises, hasLength(1));
      expect(requests, hasLength(4));
      expect(requests[0].containsKey('response_format'), isTrue);
      expect(requests[1].containsKey('response_format'), isFalse);
      expect(requests[2].containsKey('response_format'), isFalse);
    },
  );

  test('retries a response truncated by the generation limit', () async {
    final requests = <Map<String, dynamic>>[];
    var index = 0;
    final replies = [
      _completion(_outline()),
      _completion(_session(), finishReason: 'length'),
      _completion(_session()),
      _completion('{"advisories":[]}'),
    ];
    final client = MockClient((request) async {
      requests.add(jsonDecode(request.body) as Map<String, dynamic>);
      final reply = replies[index++];
      return reply;
    });

    final result = await LlmService(client: client, compactGeneration: true)
        .interpretDescription(
          'Build an upper body plan',
          2,
          apiUrl: _url,
          trainingDays: 1,
        );

    expect(result.days.first.exercises, hasLength(1));
    expect(requests, hasLength(4));
    expect(requests[1]['chat_template_kwargs'], {'enable_thinking': false});
    expect(requests[2].containsKey('chat_template_kwargs'), isFalse);
  });
}
