import 'dart:convert';
import 'dart:io';
import 'package:drift/native.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shelf/shelf.dart';
import 'package:strength_guru_core/data/starter_plans.dart';
import 'package:strength_guru_core/db/database.dart';
import 'package:strength_guru_core/db/queries.dart';
import 'package:strength_guru_core/models/history_import_data.dart';
import 'package:strength_guru_core/seed/seeder.dart';
import 'package:strength_guru_core/services/supersets.dart';
import 'package:strength_guru_core/sync/client.dart';
import 'package:strength_guru_core/sync/deload.dart';
import 'package:strength_guru_core/sync/storage.dart';
import 'package:strength_guru_core/sync/protocol.dart';
import 'package:strength_guru_server/application.dart';
import 'package:strength_guru_server/store.dart';
import 'package:strength_guru_server/jobs.dart';
import 'package:strength_guru_server/backups.dart';
import 'package:test/test.dart';

void main() {
  late AppDatabase server;
  late Store store;
  late Directory temporary;
  late Handler handler;
  var online = true;
  var loseAcknowledgement = false;
  final clients = <SyncClient>[];

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    temporary = await Directory.systemTemp.createTemp('sg-test-');
    server = AppDatabase(NativeDatabase.memory());
    store = Store(server);
    await store.initialize();
    await Seeder.seedIfEmpty(server);
    handler = accountApplication(
      store: store,
      jobs: Jobs(server, 'http://127.0.0.1:1', 'test'),
      backups: Backups(store, temporary),
      origin: 'https://gym.example',
      webRoot: temporary.path,
    );
    online = true;
    loseAcknowledgement = false;
  });
  tearDown(() async {
    for (final c in clients) {
      c.close();
      await c.db.close();
    }
    clients.clear();
    await server.close();
    await temporary.delete(recursive: true);
  });

  Future<SyncClient> device([String? path]) async {
    final local = AppDatabase(
      path == null ? NativeDatabase.memory() : NativeDatabase(File(path)),
    );
    final client = SyncClient(
      local,
      ApiClient(
        Uri.parse('https://gym.example'),
        client: MockClient((request) async {
          if (!online) throw const SocketException('Offline');
          final response = await handler(
            Request(
              request.method,
              request.url,
              headers: request.headers,
              body: request.bodyBytes,
            ),
          );
          final body = await response.readAsString();
          if (loseAcknowledgement && request.url.path.endsWith('/commands')) {
            loseAcknowledgement = false;
            throw const SocketException('Acknowledgement lost');
          }
          return http.Response(
            body,
            response.statusCode,
            headers: response.headers,
          );
        }),
      ),
    );
    clients.add(client);
    await client.initialize();
    return client;
  }

  test(
    'bootstrap preserves IDs and logging works offline then syncs once',
    () async {
      final client = await device();
      final meso = (await client.db.getActiveMesocycle())!;
      final slot =
          (await client.db.select(client.db.exerciseSlots).get()).first;
      online = false;
      final session = await client.db.getOrCreateSessionLog(meso.id, 0, 0);
      await client.db.upsertSetEntry(
        sessionId: session.id,
        exerciseId: slot.exerciseId,
        slotId: slot.id,
        setIndex: 0,
        weight: 80,
        reps: 8,
        rir: 2,
        done: true,
      );
      await client.synchronize().catchError((Object _) {});
      expect((await client.db.getSetsForSession(session.id)).single.weight, 80);
      expect(client.pending, 2);
      expect(await server.getSessionLog(meso.id, 0, 0), isNull);
      online = true;
      loseAcknowledgement = true;
      await client.synchronize().catchError((Object _) {});
      await client.synchronize();
      await client.synchronize();
      expect(client.pending, 0);
      expect((await server.getSetsForSession(session.id)).length, 1);
      expect((await server.getSetsForSession(session.id)).single.weight, 80);
    },
  );

  test(
    'concurrent edits retain the local version until explicitly resolved',
    () async {
      final first = await device();
      final meso = (await first.db.getActiveMesocycle())!;
      final slot = (await first.db.select(first.db.exerciseSlots).get()).first;
      final session = await first.db.getOrCreateSessionLog(meso.id, 0, 0);
      await first.synchronize();
      await first.db.upsertSetEntry(
        sessionId: session.id,
        exerciseId: slot.exerciseId,
        slotId: slot.id,
        setIndex: 0,
        weight: 80,
        reps: 8,
        rir: 2,
        done: true,
      );
      await first.synchronize();
      final second = await device();
      online = false;
      await second.db.upsertSetEntry(
        sessionId: session.id,
        exerciseId: slot.exerciseId,
        slotId: slot.id,
        setIndex: 0,
        weight: 90,
        reps: 8,
        rir: 2,
        done: true,
      );
      await second.synchronize().catchError((Object _) {});
      online = true;
      await first.db.upsertSetEntry(
        sessionId: session.id,
        exerciseId: slot.exerciseId,
        slotId: slot.id,
        setIndex: 0,
        weight: 85,
        reps: 8,
        rir: 2,
        done: true,
      );
      await first.synchronize();
      await second.synchronize();
      expect(second.conflicts, 1);
      expect((await second.db.getSetsForSession(session.id)).single.weight, 90);
      expect((await server.getSetsForSession(session.id)).single.weight, 85);
      final conflict = (await second.conflictRows()).single;
      await second.keepLocal(conflict['id'] as String);
      expect((await server.getSetsForSession(session.id)).single.weight, 90);
    },
  );

  test(
    'restoring server dataset never replays pending edits automatically',
    () async {
      final client = await device();
      final meso = (await client.db.getActiveMesocycle())!;
      online = false;
      await client.db.getOrCreateSessionLog(meso.id, 0, 0);
      await client.synchronize().catchError((Object _) {});
      await writeMeta(server, 'epoch', 'restored');
      online = true;
      await expectLater(
        client.synchronize(),
        throwsA(isA<ProtocolException>()),
      );
      expect(client.pending, 1);
      expect(jsonDecode(await client.exportPending()), hasLength(1));
      expect(await server.getSessionLog(meso.id, 0, 0), isNull);
    },
  );

  test(
    'program changes require connectivity and are not applied locally offline',
    () async {
      final client = await device();
      final meso = (await client.db.getActiveMesocycle())!;
      online = false;
      await expectLater(
        client.db.renameMeso(meso.id, 'Unsaved'),
        throwsA(isA<SocketException>()),
      );
      expect((await client.db.getActiveMesocycle())!.name, meso.name);
    },
  );

  test('a copied starter plan keeps its deload weeks on the server', () async {
    final client = await device();
    final plan = starterPlans.first.build();
    final meso = await client.db.importMesoFromPlan(plan);
    expect(meso.deloadWeeks, '${plan.numWeeks - 1}');
    expect(
      (await server.exportMesoToImportData(meso.id)).deloadWeeks,
      plan.deloadWeeks,
    );
    expect(
      (await client.db.exportMesoToImportData(meso.id)).deloadWeeks,
      plan.deloadWeeks,
    );
  });

  test('a deload is accepted and undone through sync commands', () async {
    final client = await device();
    final meso = await server.createMeso('Deload');
    final exercise = await server.findOrCreateExerciseByName('Squat', 'quads');
    final slot = await server.findOrCreateExerciseSlot(meso.id, exercise.id);
    await server.setDayOverride(meso.id, -1, 0, [slot.id]);
    await server.upsertWeekTarget(
      mesoId: meso.id,
      weekIdx: 1,
      slotId: slot.id,
      reps: [8, 8, 8],
      rir: [2, 2, 2],
    );
    await client.synchronize();
    final accept = deloadPayload(meso.id, 1, [
      (
        slotId: slot.id,
        expectedReps: [8, 8, 8],
        expectedRir: [2, 2, 2],
        reps: [8, 8],
        rir: [4, 4],
      ),
    ]);
    Future<List<Object?>> state() async {
      final block = await (client.db.select(
        client.db.mesocycles,
      )..where((table) => table.id.equals(meso.id))).getSingle();
      final target = await client.db.getWeekTarget(meso.id, 1, slot.id);
      return [block.deloadWeeks, target!.reps, target.rir];
    }

    await client.db.dispatch<void>('acceptDeload', accept);
    await client.synchronize();
    expect(await state(), [
      '1',
      [8, 8],
      [4, 4],
    ]);
    await expectLater(
      client.db.dispatch<void>('acceptDeload', accept),
      throwsA(
        isA<ProtocolException>().having(
          (e) => e.message,
          'message',
          'Week 2 has changed. Reopen the review.',
        ),
      ),
    );
    expect(client.conflicts, 0);
    await client.db.dispatch<void>('undoDeload', {
      'mesoId': meso.id,
      'weekIdx': 1,
    });
    await client.synchronize();
    expect(await state(), [
      '',
      [8, 8, 8],
      [2, 2, 2],
    ]);
  });

  test('sync compresses a large response when requested', () async {
    await server.setSetting('large_test_setting', 'a' * 40000);
    final uri = Uri.parse('https://gym.example/api/v1/sync');
    final plain = await handler(Request('GET', uri));
    final compressed = await handler(
      Request('GET', uri, headers: {'accept-encoding': 'gzip'}),
    );
    expect(plain.headers['content-encoding'], isNull);
    expect(compressed.headers['content-encoding'], 'gzip');
    expect(compressed.headers['vary'], 'Accept-Encoding');
    expect(compressed.headers['cache-control'], 'no-store');
    final bytes = await compressed.read().expand((chunk) => chunk).toList();
    expect(utf8.decode(gzip.decode(bytes)), await plain.readAsString());
  });

  test('cross-origin mutations and malformed JSON are rejected', () async {
    var response = await handler(
      Request(
        'POST',
        Uri.parse('https://gym.example/api/v1/commands'),
        headers: {
          'origin': 'https://evil.example',
          'content-type': 'application/json',
        },
        body: '{}',
      ),
    );
    expect(response.statusCode, 403);
    response = await handler(
      Request(
        'POST',
        Uri.parse('https://gym.example/api/v1/commands'),
        headers: {
          'origin': 'https://gym.example',
          'content-type': 'application/json',
        },
        body: '{',
      ),
    );
    expect(response.statusCode, 400);
  });

  test(
    'day swaps and week deletion replicate primary-key moves without stale rows',
    () async {
      final client = await device();
      final meso = (await client.db.getActiveMesocycle())!;
      await server.getOrCreateSessionLog(meso.id, 1, 0);
      await server.getOrCreateSessionLog(meso.id, 2, 0);
      await client.synchronize();
      await client.db.swapDays(meso.id, 0, 1);
      expect(await trainingSnapshot(client.db), await trainingSnapshot(server));
      await client.db.deleteWeek(
        meso.id,
        0,
        expectedState: await client.db.weekDeletionState(meso.id, 0),
      );
      expect(await trainingSnapshot(client.db), await trainingSnapshot(server));
      expect(
        (await server.select(server.sessionLogs).get())
            .map((r) => r.weekIdx)
            .toList(),
        [0, 1],
      );
    },
  );

  test(
    'deleted offline session becomes a conflict without blocking later valid work',
    () async {
      final first = await device();
      final old = (await first.db.getActiveMesocycle())!;
      final other = await server.createMeso('Other program');
      await first.synchronize();
      online = false;
      await first.db.getOrCreateSessionLog(old.id, 0, 0);
      await first.db.getOrCreateSessionLog(other.id, 0, 0);
      await first.synchronize().catchError((Object _) {});
      await server.deleteMeso(old.id);
      online = true;
      await first.synchronize();
      expect(first.conflicts, 1);
      expect(await server.getSessionLog(other.id, 0, 0), isNotNull);
      expect(await first.exportPending(), contains(old.id));
    },
  );

  test(
    'pending edits survive database close and cached initialization does not await the network',
    () async {
      final path = '${temporary.path}/device.sqlite';
      final first = await device(path);
      final meso = (await first.db.getActiveMesocycle())!;
      online = false;
      await first.db.getOrCreateSessionLog(meso.id, 0, 0);
      await first.synchronize().catchError((Object _) {});
      first.close();
      await first.db.close();
      clients.remove(first);
      final resumed = await device(path).timeout(const Duration(seconds: 1));
      expect(resumed.pending, 1);
      expect(await resumed.db.getSessionLog(meso.id, 0, 0), isNotNull);
      await resumed.synchronize().catchError((Object _) {});
      online = true;
      await resumed.synchronize();
      expect(resumed.pending, 0);
    },
  );

  test('an outbox write failure rolls back the local set atomically', () async {
    final client = await device();
    final meso = (await client.db.getActiveMesocycle())!;
    final slot = (await client.db.select(client.db.exerciseSlots).get()).first;
    final session = await client.db.getOrCreateSessionLog(meso.id, 0, 0);
    await client.synchronize();
    await client.db.customStatement(
      "CREATE TRIGGER full_disk BEFORE INSERT ON sg_outbox BEGIN SELECT RAISE(ABORT, 'disk full'); END",
    );
    await expectLater(
      client.db.upsertSetEntry(
        sessionId: session.id,
        exerciseId: slot.exerciseId,
        slotId: slot.id,
        setIndex: 0,
        weight: 80,
        reps: 8,
        rir: 2,
        done: true,
      ),
      throwsA(anything),
    );
    expect(await client.db.getSetsForSession(session.id), isEmpty);
    expect(client.pending, 0);
  });

  test(
    'program guards reject stale logging but permit an accepted retry',
    () async {
      final meso = (await server.getActiveMesocycle())!;
      final epoch = (await readMeta(server, 'epoch'))!;
      final body = {
        'operationId': 'session-once',
        'epoch': epoch,
        'type': 'getOrCreateSessionLog',
        'payload': {'mesoId': meso.id, 'weekIdx': 1, 'dayIdx': 0},
        'expectedRevision': 0,
        'expectedProgramRevision': 0,
      };
      final first = await store.command(body);
      await store.command({
        'operationId': 'delete-week',
        'epoch': epoch,
        'type': 'deleteWeek',
        'payload': {
          'mesoId': meso.id,
          'weekIdx': 0,
          'expectedState': await server.weekDeletionState(meso.id, 0),
        },
        'expectedRevision': 0,
      });
      expect(await store.command(body), first);
      await expectLater(
        store.command({...body, 'operationId': 'stale-session'}),
        throwsA(
          isA<ProtocolException>().having(
            (e) => e.code,
            'code',
            'program_changed',
          ),
        ),
      );
      await expectLater(
        store.command(
          {...body, 'operationId': 'old-app'}
            ..remove('expectedProgramRevision'),
        ),
        throwsA(
          isA<ProtocolException>().having(
            (e) => e.code,
            'code',
            'upgrade_required',
          ),
        ),
      );
    },
  );

  test('history import syncs once and the server validates it', () async {
    final client = await device();
    final active = (await server.getActiveMesocycle())!;
    final data = HistoryImportData(
      source: HistorySource.hevy,
      year: 2025,
      startDate: DateTime.utc(2024, 12, 30, 12),
      exercises: const [HistoryExercise(title: 'Zercher', name: 'Zercher')],
      workouts: [
        HistoryWorkout(
          start: '2025-03-28T17:29:00',
          at: DateTime.utc(2025, 3, 28, 17, 29),
          sets: const [
            HistorySet(
              exercise: 0,
              ordinal: 0,
              weight: 60,
              reps: 5,
              sourceWeight: 60,
            ),
          ],
        ),
      ],
    );
    loseAcknowledgement = true;
    await expectLater(
      client.db.importHistory(data),
      throwsA(isA<SocketException>()),
    );
    await client.synchronize();
    expect((await client.db.importHistory(data)).added, 0);
    expect(await server.select(server.setEntries).get(), hasLength(1));
    expect(await client.db.select(client.db.setEntries).get(), hasLength(1));
    expect((await server.getActiveMesocycle())!.id, active.id);

    Future<void> send(Map<String, dynamic> payload) async => store.command({
      'operationId': 'invalid-history',
      'epoch': await readMeta(server, 'epoch'),
      'type': 'importHistory',
      'payload': {'data': payload},
      'expectedRevision': await revisionFor(server, 'program'),
    });
    for (final invalid in [
      {...data.toJson(), 'year': 2024},
      {...data.toJson(), 'source': 'other'},
      {...data.toJson(), 'workouts': 'none'},
    ]) {
      await expectLater(
        send(invalid),
        throwsA(
          isA<ProtocolException>().having(
            (e) => e.code,
            'code',
            'invalid_history',
          ),
        ),
      );
    }
    expect(await server.select(server.setEntries).get(), hasLength(1));
  });

  test(
    'a set queued offline survives a rest setting changed elsewhere',
    () async {
      final phone = await device();
      final desktop = await device();
      final meso = (await phone.db.getActiveMesocycle())!;
      final slot = (await phone.db.select(phone.db.exerciseSlots).get()).first;
      online = false;
      final session = await phone.db.getOrCreateSessionLog(meso.id, 0, 0);
      await phone.db.upsertSetEntry(
        sessionId: session.id,
        exerciseId: slot.exerciseId,
        slotId: slot.id,
        setIndex: 0,
        weight: 80,
        reps: 8,
        rir: 2,
        done: true,
      );
      await phone.synchronize().catchError((Object _) {});
      online = true;
      await desktop.db.setSetting('rest_compound_seconds', '240');
      await desktop.db.setSetting(
        'exercise_kind:${slot.exerciseId}',
        'accessory',
      );
      await phone.synchronize();
      expect(phone.conflicts, 0);
      expect(phone.pending, 0);
      expect((await server.getSetsForSession(session.id)).single.weight, 80);
      expect(await phone.db.getSetting('rest_compound_seconds'), '240');
    },
  );

  test('rest setting edits from two devices keep the last value', () async {
    final phone = await device();
    final desktop = await device();
    await phone.db.setSetting('rest_compound_seconds', '195');
    await phone.db.setSetting('rest_compound_seconds', '210');
    await desktop.db.setSetting('rest_compound_seconds', '240');
    await phone.synchronize();
    for (final client in [phone, desktop]) {
      expect(client.conflicts, 0);
      expect(client.pending, 0);
      expect(await client.db.getSetting('rest_compound_seconds'), '240');
      expect(await revisionFor(client.db, 'setting:rest_compound_seconds'), 3);
    }
    expect(await server.getSetting('rest_compound_seconds'), '240');
    expect(await revisionFor(server, 'program'), 0);
  });

  test('a rest setting with a lost acknowledgement is applied once', () async {
    final client = await device();
    loseAcknowledgement = true;
    await expectLater(
      client.db.setSetting('rest_compound_seconds', '240'),
      throwsA(isA<SocketException>()),
    );
    expect(client.pending, 1);
    await client.synchronize();
    expect(client.pending, 0);
    expect(client.conflicts, 0);
    expect(await client.db.getSetting('rest_compound_seconds'), '240');
    expect(await revisionFor(server, 'setting:rest_compound_seconds'), 1);
    await client.db.setSetting('rest_compound_seconds', '180');
    expect(await server.getSetting('rest_compound_seconds'), '180');
  });

  test('other settings still use the program revision', () async {
    final client = await device();
    await client.db.setSetting('plain_setting', 'off');
    await client.db.setSetting('restful', 'on');
    expect(await revisionFor(server, 'program'), 2);
    expect(await revisionFor(server, 'setting:plain_setting'), 0);
  });

  test('repeating a setting after a lost reply and a change stores it', () async {
    final client = await device();
    for (final key in ['rest_sound', 'plain_setting']) {
      loseAcknowledgement = true;
      await expectLater(
        client.db.setSetting(key, 'on'),
        throwsA(isA<SocketException>()),
      );
      await client.db.setSetting(key, 'off');
      await client.db.setSetting(key, 'on');
      expect(await server.getSetting(key), 'on');
      expect(await client.db.getSetting(key), 'on');
      expect(client.pending, 0);
    }
  });

  test('an offline workout group syncs once and leaves the plan alone', () async {
    final phone = await device();
    final desktop = await device();
    final meso = (await phone.db.getActiveMesocycle())!;
    final slots = (await phone.db.getDayOverride(
      meso.id,
      0,
      0,
    ))!.exerciseIdsCsv.split(',');
    final group = [slots.take(2).toList()];
    final key = workoutSupersetsKey(meso.id, 0, 0);
    online = false;
    await phone.db.setWorkoutSupersets(meso.id, 0, 0, [slots.take(3).toList()]);
    await phone.db.setWorkoutSupersets(meso.id, 0, 0, group);
    expect(decodeSupersets(await phone.db.getSetting(key)), group);
    online = true;
    loseAcknowledgement = true;
    await expectLater(phone.synchronize(), throwsA(isA<SocketException>()));
    await phone.synchronize();
    await desktop.synchronize();
    for (final db in [phone.db, server, desktop.db]) {
      expect(decodeSupersets(await db.getSetting(key)), group);
      expect(await db.getSetting(supersetsKey(meso.id, 0)), isNull);
      expect(await revisionFor(db, 'program'), 0);
    }
    expect(await revisionFor(server, key), 2);
    expect(phone.pending + phone.conflicts, 0);

    await phone.db.setWorkoutSupersets(meso.id, 0, 0, null);
    await phone.synchronize();
    await desktop.synchronize();
    expect(await desktop.db.getSetting(key), isNull);
  });

  test('an exercise note does not conflict with a set queued offline', () async {
    final phone = await device();
    final desktop = await device();
    final meso = (await phone.db.getActiveMesocycle())!;
    online = false;
    await phone.db.getOrCreateSessionLog(meso.id, 0, 0);
    online = true;
    await desktop.db.setSetting(exerciseNoteKey('dips'), 'Seat 4');
    await phone.synchronize();
    expect(phone.conflicts, 0);
    expect(await phone.db.getSetting(exerciseNoteKey('dips')), 'Seat 4');
  });

  test('swapping an ungrouped exercise needs no superset command', () async {
    final client = await device();
    final meso = (await client.db.getActiveMesocycle())!;
    online = false;
    await client.db.swapInSupersets(meso.id, 0, 'old', 'new');
    online = true;
    await client.db.setSupersets(meso.id, 0, [
      ['old', 'other'],
    ]);
    await client.db.swapInSupersets(meso.id, 0, 'old', 'new');
    expect(decodeSupersets(await server.getSetting(supersetsKey(meso.id, 0))), [
      ['old', 'new', 'other'],
    ]);
  });

  test('a note counts an emoji as one character, like the editor', () async {
    final client = await device();
    final key = exerciseNoteKey('dips');
    final note = '${'a' * 99}👍🏽';
    await client.db.setSetting(key, note);
    expect(await server.getSetting(key), note);
  });

  test('the server refuses broken groups and long notes', () async {
    final client = await device();
    final meso = (await client.db.getActiveMesocycle())!;
    Future<void> send(String type, Map<String, dynamic> payload) async =>
        store.command({
          'operationId': '$type-${payload.hashCode}',
          'epoch': await readMeta(server, 'epoch'),
          'type': type,
          'payload': payload,
          'expectedRevision': 0,
          'expectedProgramRevision': 0,
        });
    final day = {'mesoId': meso.id, 'weekIdx': 0, 'dayIdx': 0};
    for (final (type, payload) in [
      ('setWorkoutSupersets', {...day, 'groups': 'a'}),
      ('setWorkoutSupersets', {...day, 'weekIdx': -1, 'groups': null}),
      ('setWorkoutSupersets', {...day, 'weekIdx': 99, 'groups': null}),
      ('setSupersets', {...day, 'groups': [['a']]}),
      ('setSetting', {'key': exerciseNoteKey('dips'), 'value': 'a' * 101}),
    ]) {
      await expectLater(
        send(type, payload),
        throwsA(isA<ProtocolException>()),
        reason: '$type $payload',
      );
    }
  });

  test('a week deletion based on an older plan is refused', () async {
    final meso = (await server.getActiveMesocycle())!;
    final other = await device();
    final stale = await device();
    await server.getOrCreateSessionLog(meso.id, 1, 0);
    await stale.synchronize();
    final shown = await stale.db.weekDeletionState(meso.id, 1);
    await other.db.deleteWeek(
      meso.id,
      0,
      expectedState: await other.db.weekDeletionState(meso.id, 0),
    );
    await other.db.setMesoNumWeeks(meso.id, meso.numWeeks);
    final before = await trainingSnapshot(server);
    await expectLater(
      stale.db.deleteWeek(meso.id, 1, expectedState: shown),
      throwsA(isA<ProtocolException>()),
    );
    expect(await trainingSnapshot(server), before);
    await stale.db.deleteWeek(
      meso.id,
      1,
      expectedState: await stale.db.weekDeletionState(meso.id, 1),
    );
    await server.setMesoNumWeeks(meso.id, meso.numWeeks);
    for (final week in [-1, meso.numWeeks]) {
      await expectLater(
        server.deleteWeek(meso.id, week),
        throwsA(isA<ProtocolException>()),
      );
    }
    await server.setMesoNumWeeks(meso.id, 1);
    await expectLater(
      server.deleteWeek(meso.id, 0),
      throwsA(isA<ProtocolException>()),
    );
  });

  test('a week deletion refused by the server leaves nothing pending', () async {
    final meso = (await server.getActiveMesocycle())!;
    final stale = await device();
    final shown = await stale.db.weekDeletionState(meso.id, 0);
    await server.deleteWeek(meso.id, 0);
    await store.command({
      'operationId': 'other-device',
      'epoch': await readMeta(server, 'epoch'),
      'type': 'renameMeso',
      'payload': {'id': meso.id, 'name': 'Renamed'},
      'expectedRevision': await revisionFor(server, 'program'),
    });
    await expectLater(
      stale.db.deleteWeek(meso.id, 0, expectedState: shown),
      throwsA(isA<ProtocolException>().having((e) => e.code, 'code', 'refused')),
    );
    expect(stale.conflicts, 0);
    expect(stale.pending, 0);
  });

  test('a week with a converted weight can be rated and deleted', () async {
    final meso = (await server.getActiveMesocycle())!;
    final session = await server.getOrCreateSessionLog(meso.id, 1, 0);
    final slot = (await server.select(server.exerciseSlots).get()).first;
    final client = await device();
    await client.db.upsertSetEntry(
      sessionId: session.id,
      slotId: slot.id,
      exerciseId: slot.exerciseId,
      setIndex: 0,
      weight: 3 * 0.45359237,
      reps: 8,
      rir: 2,
      done: true,
    );
    await client.synchronize();
    await client.db.rateWeek(
      meso.id,
      1,
      'easier',
      expectedState: await client.db.weekState(meso.id, 1),
    );
    await client.db.deleteWeek(
      meso.id,
      1,
      expectedState: await client.db.weekDeletionState(meso.id, 1),
    );
    expect(
      (await server.getActiveMesocycle())!.numWeeks,
      meso.numWeeks - 1,
    );
  });

  test('older apps can still switch target guidance', () async {
    final meso = (await server.getActiveMesocycle())!;
    Future<void> send(String id, String type, Map<String, dynamic> payload) async =>
        store.command({
          'operationId': id,
          'epoch': await readMeta(server, 'epoch'),
          'type': type,
          'payload': payload,
          'expectedRevision': await revisionFor(server, 'program'),
        });
    await send('rename', 'renameMeso', {'id': meso.id, 'name': 'Renamed'});
    for (final value in ['off', 'on']) {
      await send('guidance-$value', 'setSetting', {
        'key': 'target_guidance',
        'value': value,
      });
      expect(await server.getSetting('target_guidance'), value);
    }
  });

  test('a stale guidance change from an older app is refused', () async {
    final meso = (await server.getActiveMesocycle())!;
    Future<void> send(
      String id,
      String type,
      Map<String, dynamic> payload,
      int revision,
    ) async => store.command({
      'operationId': id,
      'epoch': await readMeta(server, 'epoch'),
      'type': type,
      'payload': payload,
      'expectedRevision': revision,
    });
    Future<void> sendGuidance(String value, int revision) => send(
      'guidance-$value-$revision',
      'setSetting',
      {'key': 'target_guidance', 'value': value},
      revision,
    );
    await sendGuidance('off', 0);
    await send('first', 'renameMeso', {'id': meso.id, 'name': 'One'}, 0);
    await send('second', 'renameMeso', {'id': meso.id, 'name': 'Two'}, 1);
    await expectLater(
      sendGuidance('on', 1),
      throwsA(
        isA<ProtocolException>().having((e) => e.code, 'code', 'conflict'),
      ),
    );
    expect(await server.getSetting('target_guidance'), 'off');
  });

  test('two current apps cannot overwrite each other\'s guidance', () async {
    final first = await device();
    final second = await device();
    await first.db.setSetting('target_guidance', 'off');
    await second.synchronize();
    await store.command({
      'operationId': 'third',
      'epoch': await readMeta(server, 'epoch'),
      'type': 'setSetting',
      'payload': {'key': 'target_guidance', 'value': 'on'},
      'resource': 'setting:target_guidance',
      'expectedRevision': 1,
    });
    await expectLater(
      store.command({
        'operationId': 'stale',
        'epoch': await readMeta(server, 'epoch'),
        'type': 'setSetting',
        'payload': {'key': 'target_guidance', 'value': 'off'},
        'resource': 'setting:target_guidance',
        'expectedRevision': await revisionFor(server, 'program'),
      }),
      throwsA(
        isA<ProtocolException>().having((e) => e.code, 'code', 'conflict'),
      ),
    );
    expect(await server.getSetting('target_guidance'), 'on');
  });

  test('a rating must be a known effort', () async {
    final meso = (await server.getActiveMesocycle())!;
    final state = await server.weekState(meso.id, 0);
    await expectLater(
      server.rateWeek(meso.id, 0, 'brutal', expectedState: state),
      throwsA(isA<ProtocolException>()),
    );
    for (final effort in ['easier', 'as_planned', 'harder', '']) {
      await server.rateWeek(
        meso.id,
        0,
        effort,
        expectedState: await server.weekState(meso.id, 0),
      );
    }
  });

  test('a refused change does not claim to be kept', () async {
    final meso = (await server.getActiveMesocycle())!;
    final stale = await device();
    final shown = await stale.db.weekDeletionState(meso.id, 0);
    await server.deleteMeso(meso.id);
    await expectLater(
      stale.db.deleteWeek(meso.id, 0, expectedState: shown),
      throwsA(
        isA<ProtocolException>().having(
          (error) => error.message,
          'message',
          isNot(contains('retained')),
        ),
      ),
    );
  });

  test('a rating or deletion of a week that changed is refused', () async {
    final meso = (await server.getActiveMesocycle())!;
    final session = await server.getOrCreateSessionLog(meso.id, 1, 0);
    final slot = (await server.select(server.exerciseSlots).get()).first;
    final stale = await device();
    final other = await device();
    final shown = await stale.db.weekState(meso.id, 1);
    final shownForDeletion = await stale.db.weekDeletionState(meso.id, 1);
    Future<void> expectRefused() async {
      for (final change in [
        () => stale.db.rateWeek(meso.id, 1, 'harder', expectedState: shown),
        () => stale.db.deleteWeek(
          meso.id,
          1,
          expectedState: shownForDeletion,
        ),
      ]) {
        await expectLater(change(), throwsA(isA<ProtocolException>()));
        expect(stale.conflicts, 0);
      }
    }

    await stale.db.rateWeek(meso.id, 1, 'easier', expectedState: shown);
    expect(await server.getSetting(weekEffortKey(meso.id, 1)), 'easier');
    expect(await revisionFor(server, 'program'), 0);
    await other.db.upsertSetEntry(
      sessionId: session.id,
      exerciseId: slot.exerciseId,
      slotId: slot.id,
      setIndex: 0,
      weight: 80,
      reps: 8,
      rir: 2,
      done: true,
    );
    await other.synchronize();
    await expectRefused();
    await other.db.deleteWeek(
      meso.id,
      0,
      expectedState: await other.db.weekDeletionState(meso.id, 0),
    );
    await other.db.setMesoNumWeeks(meso.id, meso.numWeeks);
    await expectRefused();
    expect(await server.getSetting(weekEffortKey(meso.id, 0)), 'easier');
    expect(await server.getSetting(weekEffortKey(meso.id, 1)), isNull);
  });

  test('deleting a week is refused when its settings have changed', () async {
    final meso = (await server.getActiveMesocycle())!;
    final changes = <Future<void> Function()>[
      () => server.setSetting(workoutSupersetsKey(meso.id, 1, 0), 'a,b'),
      () => server.setSetting(weekEffortKey(meso.id, 1), 'harder'),
      () => server.setSetting('weekly-review:${meso.id}:1:slot', 'Accepted'),
      () => server.toggleDeloadWeek(meso.id, 1),
    ];
    for (final change in changes) {
      final shown = await server.weekDeletionState(meso.id, 1);
      await change();
      await expectLater(
        server.deleteWeek(meso.id, 1, expectedState: shown),
        throwsA(isA<ProtocolException>()),
      );
    }
    final shown = await server.weekDeletionState(meso.id, 1);
    await server.setSetting(weekEffortKey(meso.id, 0), 'harder');
    await server.deleteWeek(meso.id, 1, expectedState: shown);
    expect(
      (await server.getActiveMesocycle())!.numWeeks,
      meso.numWeeks - 1,
    );
  });

  test('a week is identified by what it shows and stores', () async {
    final meso = (await server.getActiveMesocycle())!;
    final session = await server.getOrCreateSessionLog(meso.id, 1, 0);
    final slot = (await server.select(server.exerciseSlots).get()).first;
    Future<void> log(double weight, DateTime at) => server.upsertSetEntry(
      sessionId: session.id,
      exerciseId: slot.exerciseId,
      slotId: slot.id,
      setIndex: 0,
      weight: weight,
      reps: 8,
      rir: 2,
      done: true,
      loggedAt: at,
    );
    final at = DateTime.utc(2026, 12, 1);
    await log(80, at);
    await (server.delete(server.dayOverrides)
          ..where((t) => t.weekIdx.equals(1))
          ..where((t) => t.dayIdx.equals(0)))
        .go();
    final states = {await server.weekState(meso.id, 1)};
    for (final change in [
      () => log(80.0001, at),
      () => log(80.0001, at.add(const Duration(minutes: 5))),
      () => server.setDayOverride(meso.id, -1, 0, [slot.id, 'other']),
      () => server.toggleDeloadWeek(meso.id, 1),
    ]) {
      await change();
      expect(states.add(await server.weekState(meso.id, 1)), isTrue);
    }
  });

  test('a synced deletion needs the week that was confirmed', () async {
    final meso = (await server.getActiveMesocycle())!;
    final phone = await device();
    await expectLater(
      phone.db.deleteWeek(meso.id, 0),
      throwsA(isA<ProtocolException>()),
    );
    expect((await server.getActiveMesocycle())!.numWeeks, meso.numWeeks);
  });

  test('week changes from an old app version ask for an update', () async {
    final meso = (await server.getActiveMesocycle())!;
    final asksForUpdate = throwsA(
      isA<ProtocolException>().having((e) => e.code, 'code', 'upgrade_required'),
    );
    await expectLater(
      executeCommand(server, 'setSetting', {
        'key': weekEffortKey(meso.id, 0),
        'value': 'harder',
      }),
      asksForUpdate,
    );
    await expectLater(
      executeCommand(server, 'deleteWeek', {'mesoId': meso.id, 'weekIdx': 0}),
      asksForUpdate,
    );
    expect(await server.getSetting(weekEffortKey(meso.id, 0)), isNull);
  });

  test('a week is not mistaken for an identical one', () async {
    final meso = (await server.getActiveMesocycle())!;
    await server.delete(server.weekTargets).go();
    await server.delete(server.dayOverrides).go();
    final shown = await server.weekDeletionState(meso.id, 1);
    await server.deleteWeek(meso.id, 0);
    await server.setMesoNumWeeks(meso.id, meso.numWeeks);
    await expectLater(
      server.deleteWeek(meso.id, 1, expectedState: shown),
      throwsA(isA<ProtocolException>()),
    );
    final session = await server.getOrCreateSessionLog(meso.id, 1, 0);
    final before = await server.weekState(meso.id, 1);
    await server.swapDays(meso.id, 0, 1);
    expect(
      (await server.select(server.sessionLogs).get()).single.id,
      session.id,
    );
    expect(await server.weekState(meso.id, 1), isNot(before));
  });

  test('a confirmed week cannot stand in for an identical one', () async {
    final meso = (await server.getActiveMesocycle())!;
    await server.delete(server.weekTargets).go();
    await server.delete(server.dayOverrides).go();
    expect(
      await server.weekState(meso.id, 0),
      isNot(await server.weekState(meso.id, 1)),
    );
    await expectLater(
      server.deleteWeek(
        meso.id,
        1,
        expectedState: await server.weekDeletionState(meso.id, 0),
      ),
      throwsA(isA<ProtocolException>()),
    );
  });

  test('simultaneous ratings of one week cannot both be saved', () async {
    final meso = (await server.getActiveMesocycle())!;
    final shown = await server.weekState(meso.id, 1);
    Future<bool> rate(String effort) => server
        .rateWeek(meso.id, 1, effort, expectedState: shown)
        .then((_) => true, onError: (_) => false);
    expect(await [rate('harder'), rate('easier')].wait, [true, false]);
    expect(await server.getSetting(weekEffortKey(meso.id, 1)), 'harder');
  });

  test('a rating is refused for another rating or a missing week', () async {
    final meso = (await server.getActiveMesocycle())!;
    Future<String> state(int week) => server.weekState(meso.id, week);
    final shown = await state(1);
    await server.rateWeek(meso.id, 1, 'harder', expectedState: shown);
    await expectLater(
      server.rateWeek(meso.id, 1, 'easier', expectedState: shown),
      throwsA(isA<ProtocolException>()),
    );
    expect(await server.getSetting(weekEffortKey(meso.id, 1)), 'harder');
    for (final week in [-1, meso.numWeeks]) {
      await expectLater(
        server.rateWeek(
          meso.id,
          week,
          'harder',
          expectedState: await state(week),
        ),
        throwsA(isA<ProtocolException>()),
      );
      expect(await server.getSetting(weekEffortKey(meso.id, week)), isNull);
    }
  });

  test('the guidance setting leaves offline sets valid', () {
    expect(isPlanIndependentSetting('target_guidance'), isTrue);
    expect(isPlanIndependentSetting('supersets:meso:0'), isFalse);
  });
}
