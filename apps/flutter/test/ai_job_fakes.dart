import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:strength_guru/services/browser_sync.dart';
import 'package:strength_guru_core/sync/client.dart';

class FakeDrafts extends Fake implements BrowserSync {
  final values = <String, dynamic>{};
  final jobs = <String, Map<String, dynamic>>{};
  bool offline = false;
  Object? submitError;
  int submitted = 0;
  final deleted = <String>[];

  @override
  late final api = ApiClient(
    Uri.parse('http://localhost'),
    client: MockClient((request) async {
      if (offline) throw http.ClientException('offline');
      final id = request.url.pathSegments.last;
      if (request.method == 'DELETE') {
        deleted.add(id);
        return http.Response('{}', 200);
      }
      return http.Response(jsonEncode(jobs[id]), 200);
    }),
  );

  @override
  final events = StreamController<void>.broadcast();
  @override
  int conflicts = 0;
  @override
  int pending = 0;
  @override
  bool connected = true;
  @override
  String? epoch = 'epoch';

  @override
  Future<dynamic> readDraft(String key) async => values[key];

  @override
  Future<void> writeDraft(String key, Object? value) async {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = jsonDecode(jsonEncode(value));
    }
  }

  @override
  Future<List<Map<String, dynamic>>> listDrafts(String prefix) async => [
    for (final entry in values.entries)
      if (entry.key.startsWith(prefix))
        {'key': entry.key, 'value': entry.value},
  ];

  @override
  String generationDraftKey() => 'generation:test';

  @override
  Future<String> submitJob(String workflowId) async {
    if (values['active:$workflowId'] case final String active) return active;
    if (submitError case final error?) throw error;
    if (!values.containsKey('request:$workflowId')) {
      throw StateError('The saved job request could not be found.');
    }
    submitted++;
    final id = 'job-$submitted';
    jobs[id] = {'id': id, 'state': 'running', 'progress': 'Working'};
    values['active:$workflowId'] = id;
    values.remove('request:$workflowId');
    return id;
  }

  void complete(String id, [String name = 'Finished plan']) => jobs[id] = {
    'id': id,
    'state': 'complete',
    'progress': 'Complete',
    'result': planJson(name),
  };

  void fail(String id) => jobs[id] = {
    'id': id,
    'state': 'failed',
    'progress': 'Failed',
    'error': 'The model stopped.',
  };
}

Map<String, dynamic> planJson(String name, [String exercise = 'Squat']) => {
  'name': name,
  'numWeeks': 1,
  'days': [
    {
      'dayIdx': 0,
      'label': 'Lower',
      'exercises': [
        {
          'name': exercise,
          'muscleGroup': 'quads',
          'weekTargets': [
            {
              'weekIdx': 0,
              'reps': [8, 8],
              'rir': [2, 2],
            },
          ],
        },
      ],
    },
  ],
};
