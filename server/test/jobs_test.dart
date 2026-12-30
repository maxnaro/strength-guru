import 'package:strength_guru_server/backups.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:drift/drift.dart' show Variable, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:strength_guru_core/db/database.dart';
import 'package:strength_guru_server/store.dart';
import 'package:strength_guru_server/jobs.dart';
import 'package:strength_guru_core/sync/storage.dart';
import 'package:strength_guru_core/sync/protocol.dart';
import 'package:test/test.dart';

void main() {
  late AppDatabase db;
  late HttpServer inference;
  late Jobs jobs;
  var requests = 0;
  var ready = true;
  const content =
      '{"label":"Push","exercises":[{"name":"Bench Press","group":"chest","sets":"3","reps":"8","rpe":"8"}]}';
  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    requests = 0;
    ready = true;
    db = AppDatabase(NativeDatabase.memory());
    await Store(db).initialize();
    inference = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    inference.listen((request) async {
      await request.drain<void>();
      request.response.headers.contentType = ContentType.json;
      if (request.uri.path == '/health') {
        request.response.statusCode = ready ? 200 : 503;
        request.response.write('{}');
      } else {
        requests++;
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {'content': content},
              },
            ],
          }),
        );
      }
      await request.response.close();
    });
    jobs = Jobs(db, 'http://127.0.0.1:${inference.port}', 'test');
  });
  tearDown(() async {
    jobs.close();
    await inference.close(force: true);
    await db.close();
  });
  test(
    'weekly interpretation validates input and throttles repeated calls',
    () async {
      await expectLater(
        jobs.interpretWeeklyReview({'summary': ' '}),
        throwsA(
          isA<ProtocolException>().having((e) => e.status, 'status', 400),
        ),
      );
      const summary = {'summary': '12 completed sets over 2 sessions.'};
      expect(await jobs.interpretWeeklyReview(summary), {
        'interpretation': content,
      });
      await expectLater(
        jobs.interpretWeeklyReview(summary),
        throwsA(
          isA<ProtocolException>().having((e) => e.status, 'status', 429),
        ),
      );
      expect(requests, 1);
    },
  );

  Future<Map<String, dynamic>> finish(String id, {Jobs? queue}) async {
    for (var i = 0; i < 100; i++) {
      final row = await (queue ?? jobs).get(id);
      if (['complete', 'failed', 'cancelled'].contains(row['state']))
        return row;
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    fail('Job did not finish');
  }

  test(
    'CSV job persists results independently of the creating request',
    () async {
      final job = await jobs.create({
        'kind': 'csv',
        'input': {'csv': 'Bench Press,3,8,8'},
      });
      final result = await finish(job['id'] as String);
      expect(result['state'], 'complete');
      expect((result['result'] as Map)['days'], isNotEmpty);
      expect(requests, 1);
    },
  );
  test('new generation snapshots the account exercise catalog', () async {
    await db
        .into(db.exercises)
        .insert(
          const Exercise(
            id: 'catalog-bench',
            name: 'My Flat Bench',
            group: 'chest',
          ),
        );
    final job = await jobs.create({
      'kind': 'generate',
      'input': {
        'description': 'Build a bench session',
        'numWeeks': 1,
        'exerciseLibrary': [
          {'name': 'Client-only name', 'group': 'chest'},
        ],
      },
    });
    await (db.delete(
      db.exercises,
    )..where((row) => row.id.equals('catalog-bench'))).go();
    final row = await db
        .customSelect(
          'SELECT checkpoints FROM sg_jobs WHERE id = ?',
          variables: [Variable(job['id'] as String)],
        )
        .getSingle();
    final catalog = jsonDecode(
      row.read<String>('checkpoints'),
    )['exercise-catalog'];
    expect(catalog, [
      {'name': 'My Flat Bench', 'group': 'chest'},
    ]);
  });
  test('restart resumes from the last persisted model response', () async {
    await db.customStatement(
      'INSERT INTO sg_jobs (id, kind, request, state, checkpoints, created_at) VALUES (?, ?, ?, ?, ?, ?)',
      [
        'restart',
        'csv',
        jsonEncode({'csv': 'Bench Press,3,8,8'}),
        'running',
        jsonEncode({'0': content}),
        DateTime.now().toUtc().toIso8601String(),
      ],
    );
    await jobs.start();
    expect((await finish('restart'))['state'], 'complete');
    expect(requests, 0);
  });
  test('legacy generation resumes from bare numeric checkpoints', () async {
    const outline =
        '{"name":"Legacy plan","days":["Push","Rest","Rest","Rest","Rest","Rest","Rest"]}';
    const session =
        '{"label":"Push","exercises":[{"name":"Bench Press","group":"chest","weekTargets":[{"weekIdx":0,"reps":[8,8,8],"rir":[2,2,2]}]}]}';
    await db.customStatement(
      'INSERT INTO sg_jobs (id, kind, request, state, checkpoints, created_at) VALUES (?, ?, ?, ?, ?, ?)',
      [
        'legacy-generation',
        'generate',
        jsonEncode({
          'description': 'A simple push session',
          'numWeeks': 1,
          'goal': 'strength',
        }),
        'running',
        jsonEncode({'0': outline, '1': session, '2': '{"advisories":[]}'}),
        DateTime.now().toUtc().toIso8601String(),
      ],
    );
    await jobs.start();
    final result = await finish('legacy-generation');
    expect(result['state'], 'complete');
    final days = (result['result'] as Map)['days'] as List;
    expect(days.first['exercises'].single['name'], 'Bench Press');
    expect(requests, 0);
  });
  test('resumes compact-v1 generation with original prompt keys', () async {
    const prefix = 'generation-compact-v1';
    await db.customStatement(
      'INSERT INTO sg_jobs (id, kind, request, state, checkpoints, created_at) VALUES (?, ?, ?, ?, ?, ?)',
      [
        'compact-generation',
        'generate',
        jsonEncode({
          'description': 'Bench press',
          'numWeeks': 2,
          'trainingDays': 1,
        }),
        'running',
        jsonEncode({
          'generation-checkpoint-version': 'compact-v1',
          'training-research': '',
          '$prefix:outline:-:0:19739501-97d9-5ea9-9a4a-9ce2d2d7a8c6':
              '{"name":"Test plan","briefs":[{"dayIdx":0,"label":"Upper","muscles":["chest"],"setBudget":{"chest":3},"primaryCompounds":["Bench Press 0"]}]}',
          '$prefix:session:0:0:bf279195-bb25-5bb9-b028-a57f583adafb':
              '{"label":"Upper","exercises":[{"name":"Bench Press","group":"chest","weekTargets":[[0,2,8,3,1,6,2],[1,2,9,3,1,7,2]]}]}',
          '$prefix:critic:-:0:2fde6e5c-381f-537a-8ec5-0cdf254f1ebc':
              '{"advisories":[]}',
        }),
        DateTime.now().toUtc().toIso8601String(),
      ],
    );
    await jobs.start();
    final result = await finish('compact-generation');
    expect(result['state'], 'complete');
    final days = (result['result'] as Map)['days'] as List;
    expect(days.first['exercises'].single['name'], 'Bench Press');
    expect(requests, 0);
  });

  test('queued job can be cancelled without inference', () async {
    await db.customStatement(
      'INSERT INTO sg_jobs (id, kind, request, state, created_at) VALUES (?, ?, ?, ?, ?)',
      [
        'cancel',
        'csv',
        '{}',
        'queued',
        DateTime.now().toUtc().toIso8601String(),
      ],
    );
    await jobs.cancel('cancel');
    await jobs.start();
    expect((await jobs.get('cancel'))['state'], 'cancelled');
    expect(requests, 0);
  });

  test('disabled inference rejects new jobs and keeps saved jobs', () async {
    const body = {
      'id': 'disabled',
      'kind': 'csv',
      'input': {'csv': 'Bench Press,3,8,8'},
    };
    await db.customStatement(
      'INSERT INTO sg_jobs (id, kind, request, state, created_at) VALUES (?, ?, ?, ?, ?)',
      ['disabled', 'csv', jsonEncode(body['input']), 'running', 'now'],
    );
    jobs = Jobs(db, null, 'test');
    await jobs.start();
    expect(await jobs.available(), isFalse);
    expect((await jobs.create(body))['state'], 'queued');
    await expectLater(
      jobs.create({...body, 'id': 'new'}),
      throwsA(
        isA<ProtocolException>().having(
          (e) => e.code,
          'code',
          'ai_unavailable',
        ),
      ),
    );
    await jobs.cancel('disabled');
    expect((await jobs.get('disabled'))['state'], 'cancelled');
    expect(requests, 0);
  });

  test('persisted jobs wait for inference to become ready', () async {
    ready = false;
    await db.customStatement(
      'INSERT INTO sg_jobs (id, kind, request, state, created_at) VALUES (?, ?, ?, ?, ?)',
      [
        'warmup',
        'csv',
        jsonEncode({'csv': 'Bench Press,3,8,8'}),
        'queued',
        'now',
      ],
    );
    await jobs.start();
    expect(await jobs.available(), isFalse);
    expect((await jobs.get('warmup'))['state'], 'queued');
    ready = true;
    expect((await finish('warmup'))['state'], 'complete');
    expect(requests, 1);
  });

  test('graceful shutdown leaves active work resumable', () async {
    await inference.close(force: true);
    inference = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final entered = Completer<void>();
    inference.listen((request) async {
      await request.drain<void>();
      if (request.uri.path == '/health') {
        request.response.write('{}');
        await request.response.close();
      } else {
        if (!entered.isCompleted) entered.complete();
      }
    });
    jobs = Jobs(db, 'http://127.0.0.1:${inference.port}', 'test');
    final job = await jobs.create({
      'kind': 'csv',
      'input': {'csv': 'Bench Press,3,8,8'},
    });
    await entered.future.timeout(const Duration(seconds: 2));
    jobs.close();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect((await jobs.get(job['id'] as String))['state'], 'running');
  });

  test('a shared worker serializes jobs across account databases', () async {
    await inference.close(force: true);
    inference = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final firstRequest = Completer<void>();
    final releaseFirst = Completer<void>();
    inference.listen((request) async {
      await request.drain<void>();
      if (request.uri.path == '/health') {
        request.response.write('{}');
      } else {
        requests++;
        if (requests == 1) {
          firstRequest.complete();
          await releaseFirst.future;
        }
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {'content': content},
              },
            ],
          }),
        );
      }
      await request.response.close();
    });

    final worker = JobWorker();
    final secondDb = AppDatabase(NativeDatabase.memory());
    await Store(secondDb).initialize();
    final baseUrl = 'http://127.0.0.1:${inference.port}';
    jobs = Jobs(db, baseUrl, 'test', worker: worker);
    final other = Jobs(secondDb, baseUrl, 'test', worker: worker);
    addTearDown(() async {
      if (!releaseFirst.isCompleted) releaseFirst.complete();
      await worker.close();
      await secondDb.close();
    });
    const body = {
      'id': 'same-id',
      'kind': 'csv',
      'input': {'csv': 'Bench Press,3,8,8'},
    };
    await jobs.create(body);
    await firstRequest.future.timeout(const Duration(seconds: 2));
    await other.create(body);
    expect((await other.get('same-id'))['state'], 'queued');
    expect(requests, 1);
    await other.cancel('same-id');
    expect((await jobs.get('same-id'))['state'], 'running');
    await other.create({...body, 'id': 'next'});
    releaseFirst.complete();
    expect((await finish('same-id'))['state'], 'complete');
    expect((await finish('next', queue: other))['state'], 'complete');
    expect((await other.get('same-id'))['state'], 'cancelled');
    expect(requests, 2);
  });

  test('malformed persisted job fails rather than starving the queue', () async {
    await db.customStatement(
      'INSERT INTO sg_jobs (id, kind, request, state, created_at) VALUES (?, ?, ?, ?, ?)',
      ['bad', 'csv', '[]', 'queued', DateTime.now().toUtc().toIso8601String()],
    );
    await jobs.start();
    expect((await finish('bad'))['state'], 'failed');
  });

  test(
    'job IDs retry without duplicate work and reject different input',
    () async {
      final body = {
        'id': 'same-id',
        'kind': 'csv',
        'input': {'csv': 'Bench Press,3,8,8'},
      };
      final first = await jobs.create(body);
      final result = await finish(first['id'] as String);
      expect(result['state'], 'complete');
      await inference.close(force: true);
      expect((await jobs.create(body))['id'], 'same-id');
      await expectLater(
        jobs.create({
          ...body,
          'input': {'csv': 'Different'},
        }),
        throwsA(anything),
      );
      expect((await jobs.list())['jobs'], hasLength(1));
      expect(requests, 1);
    },
  );
  test('jobs reject a stale dataset and paginate equal timestamps', () async {
    final epoch = (await readMeta(db, 'epoch'))!;
    await expectLater(
      jobs.create({
        'id': 'stale',
        'epoch': '$epoch-old',
        'kind': 'csv',
        'input': {'csv': 'x'},
      }),
      throwsA(
        isA<ProtocolException>().having(
          (e) => e.code,
          'code',
          'dataset_changed',
        ),
      ),
    );
    for (var i = 0; i < 101; i++) {
      await db.customStatement(
        'INSERT INTO sg_jobs (id, kind, request, state, created_at) VALUES (?, ?, ?, ?, ?)',
        [
          'job-${i.toString().padLeft(3, '0')}',
          'csv',
          '{}',
          'complete',
          'same',
        ],
      );
    }
    final first = await jobs.list();
    expect(first['jobs'], hasLength(100));
    final cursor = first['nextCursor'] as Map;
    final second = await jobs.list(
      beforeCreated: cursor['createdAt'] as String,
      beforeId: cursor['id'] as String,
    );
    expect(second['jobs'], hasLength(1));
    expect(second['nextCursor'], isNull);
  });

  test('restoring a backup frees the worker from a cancelled job', () async {
    await inference.close(force: true);
    inference = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final entered = Completer<void>();
    inference.listen((request) async {
      await request.drain<void>();
      if (request.uri.path != '/health' && !entered.isCompleted) {
        entered.complete();
        return;
      }
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'choices': [
            {
              'message': {'content': content},
            },
          ],
        }),
      );
      await request.response.close();
    });
    final worker = JobWorker();
    final secondDb = AppDatabase(NativeDatabase.memory());
    await Store(secondDb).initialize();
    final directory = await Directory.systemTemp.createTemp('sg-restore-');
    final baseUrl = 'http://127.0.0.1:${inference.port}';
    jobs = Jobs(db, baseUrl, 'test', worker: worker);
    final other = Jobs(secondDb, baseUrl, 'test', worker: worker);
    addTearDown(() async {
      await worker.close();
      await secondDb.close();
      await directory.delete(recursive: true);
    });
    final backups = Backups(
      Store(db),
      directory,
      onRestored: jobs.stopCancelled,
    );
    final preview = await backups.inspect(await backups.export());
    const body = {
      'kind': 'csv',
      'input': {'csv': 'Bench Press,3,8,8'},
    };
    await jobs.create({...body, 'id': 'stuck'});
    await entered.future.timeout(const Duration(seconds: 2));
    await other.create({...body, 'id': 'waiting'});
    await backups.restore(preview['token'] as String);
    expect((await finish('waiting', queue: other))['state'], 'complete');
    expect((await jobs.get('stuck'))['state'], 'cancelled');
  });
}
