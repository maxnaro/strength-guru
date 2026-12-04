import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:collection/collection.dart';
import 'package:strength_guru_core/sync/client.dart';
import 'package:strength_guru_core/sync/storage.dart';

import '../db/database.dart';
import 'archived_flutter.dart';
import 'archived_flutter_web.dart';
import 'browser_sync.dart';

@JS('StrengthGuruReplica.open')
external _Replica _openReplica(
  JSString accountId,
  JSFunction changed,
  JSFunction invalidated,
);

extension type _Replica._(JSObject _) implements JSObject {
  external JSPromise<JSAny?> initialize();
  external JSPromise<JSAny?> sync();
  external JSPromise<JSString> command(JSString type, JSString payload);
  external JSPromise<JSString> exportPending();
  external JSPromise<JSAny?> discard(JSString id);
  external JSPromise<JSAny?> keepLocal(JSString id);
  external JSPromise<JSAny?> restore(JSString token);
  external JSPromise<JSString> legacyStatus();
  external JSPromise<JSBoolean> adoptLegacy();
  external JSPromise<JSString> exportLegacy();
  external JSPromise<JSString> readDraft(JSString key);
  external JSPromise<JSAny?> writeDraft(JSString key, JSString? value);
  external JSPromise<JSString> listDrafts(JSString prefix);
  external JSString generationDraftKey();
  external JSPromise<JSString> submitJob(JSString workflowId);
  external JSPromise<JSNumber> recoverArchivedJobs(JSString ids);
  external void close();
}

BrowserSync openBrowserSync(
  AppDatabase db,
  ApiClient api,
  void Function() invalidated,
) => _BrowserSync(db, api, invalidated);

class _BrowserSync extends BrowserSync {
  _BrowserSync(this.db, this.api, this._invalidated);

  final AppDatabase db;
  @override
  final ApiClient api;
  final void Function() _invalidated;
  _Replica? _replica;
  bool _ready = false;
  bool _closed = false;
  Future<void> _projection = Future.value();
  Map<String, dynamic>? _latestTables;
  Map<String, Map<String, Map<String, dynamic>>> _projectedTables = {};
  Object? _projectionError;

  _Replica get _shared {
    if (_closed) throw StateError('The training connection is closed.');
    api.assertActive?.call();
    return _replica ??= _openReplica(
      api.accountId!.toJS,
      ((JSString json) => _changed(json.toDart)).toJS,
      _invalidated.toJS,
    );
  }

  void _changed(String json) {
    if (_closed) return;
    final state = jsonDecode(json) as Map<String, dynamic>;
    _ready = state['ready'] == true;
    connected = state['connected'] == true;
    pending = state['pending'] as int;
    conflicts = (state['conflicts'] as List).length;
    message = state['error'] as String?;
    epoch = state['epoch'] as String?;
    if (state['tables'] case final Map<String, dynamic> tables) {
      _latestTables = tables;
      _queueProjection();
    } else {
      events.add(null);
    }
  }

  void _queueProjection() {
    _projection = _projection.then((_) async {
      final tables = _latestTables;
      if (_closed || tables == null) return;
      _latestTables = null;
      try {
        final incoming = {
          for (final entry in trainingKeys.entries)
            entry.key: {
              for (final row
                  in (tables[entry.key] as List).cast<Map<String, dynamic>>())
                jsonEncode([for (final column in entry.value) row[column]]):
                    row,
            },
        };
        await db.batch((batch) async {
          for (final table in trainingKeys.keys.toList().reversed) {
            final keys = trainingKeys[table]!;
            for (final previous
                in _projectedTables[table]?.entries ?? const []) {
              if (!incoming[table]!.containsKey(previous.key)) {
                batch.customStatement(
                  'DELETE FROM "$table" WHERE ${keys.map((key) => '"$key" = ?').join(' AND ')}',
                  [for (final key in keys) previous.value[key]],
                );
              }
            }
          }
          for (final table in trainingKeys.keys) {
            await upsertRawRows(db, batch, table, [
              for (final row in incoming[table]!.entries)
                if (!const MapEquality<String, dynamic>().equals(
                  _projectedTables[table]?[row.key],
                  row.value,
                ))
                  row.value,
            ]);
          }
        });
        _projectedTables = incoming;
        _projectionError = null;
        if (!_closed) {
          db.markTablesUpdated(db.allTables.toSet());
          dataVersion++;
        }
      } catch (error) {
        _latestTables ??= tables;
        _projectionError = error;
      }
      if (!_closed) events.add(null);
    });
  }

  Future<void> _waitForProjection() async {
    await _projection;
    if (_projectionError case final Object error) throw error;
  }

  @override
  Future<void> initialize() async {
    await _shared.initialize().toDart;
    if (!_ready) await _shared.sync().toDart;
    if (!_ready)
      throw StateError('Connect once to download your training data.');
    if (_latestTables != null) _queueProjection();
    await _waitForProjection();
    db.mutationDispatcher = _dispatch;
  }

  Future<dynamic> _dispatch(String type, Map<String, dynamic> payload) async {
    try {
      final result = await _shared
          .command(type.toJS, jsonEncode(payload).toJS)
          .toDart;
      await _projection;
      if (_projectionError != null) {
        onError?.call(
          StateError(
            'Your change was saved. Reload to refresh the workout view.',
          ),
        );
      }
      return jsonDecode(result.toDart);
    } catch (error) {
      onError?.call(error);
      rethrow;
    }
  }

  @override
  Future<void> synchronize() async {
    await _shared.sync().toDart;
    if (_latestTables != null) _queueProjection();
    await _waitForProjection();
  }

  @override
  Future<List<Map<String, dynamic>>> pendingRows() async =>
      (jsonDecode(await exportPending()) as List).cast<Map<String, dynamic>>();

  @override
  Future<String> exportPending() async =>
      (await _shared.exportPending().toDart).toDart;

  @override
  Future<void> discard(String id) async {
    await _shared.discard(id.toJS).toDart;
    await _waitForProjection();
  }

  @override
  Future<void> keepLocal(String id) async {
    await _shared.keepLocal(id.toJS).toDart;
    await _waitForProjection();
  }

  @override
  Future<void> restore(String token) async {
    await _shared.restore(token.toJS).toDart;
    await _waitForProjection();
  }

  @override
  Future<String> legacyStatus() async =>
      (await _shared.legacyStatus().toDart).toDart;

  @override
  Future<bool> adoptLegacy() async =>
      (await _shared.adoptLegacy().toDart).toDart;

  @override
  Future<String> exportLegacy() async =>
      (await _shared.exportLegacy().toDart).toDart;

  @override
  Future<dynamic> readDraft(String key) async =>
      jsonDecode((await _shared.readDraft(key.toJS).toDart).toDart);

  @override
  Future<void> writeDraft(String key, Object? value) async {
    await _shared
        .writeDraft(key.toJS, value == null ? null : jsonEncode(value).toJS)
        .toDart;
  }

  @override
  Future<List<Map<String, dynamic>>> listDrafts(String prefix) async =>
      (jsonDecode(
        (await _shared.listDrafts(prefix.toJS).toDart).toDart,
      ) as List).cast<Map<String, dynamic>>();

  @override
  String generationDraftKey() => _shared.generationDraftKey().toDart;

  @override
  Future<String> submitJob(String workflowId) async =>
      (await _shared.submitJob(workflowId.toJS).toDart).toDart;

  @override
  Future<ArchivedFlutter> archivedFlutter() async {
    api.assertActive?.call();
    final archive = await readArchivedFlutter(api.accountId!);
    api.assertActive?.call();
    return archive;
  }

  @override
  Future<int> recoverArchivedJobs(ArchivedFlutter archive) async {
    if (archive.accountId != api.accountId) {
      throw StateError('The archived data belongs to a different account.');
    }
    return (await _shared
            .recoverArchivedJobs(jsonEncode(archive.jobIds.toList()).toJS)
            .toDart)
        .toDartInt;
  }

  @override
  void close() {
    _closed = true;
    _replica?.close();
    unawaited(events.close());
  }
}
