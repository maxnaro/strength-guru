import 'dart:async';

import 'package:strength_guru_core/sync/client.dart';

import '../db/database.dart';
import 'archived_flutter.dart';
import 'browser_training_projection.dart';
import 'browser_sync_native.dart'
    if (dart.library.js_interop) 'browser_sync_web.dart'
    as platform;

export 'browser_training_projection.dart' show ProjectionUpdate;

abstract class BrowserSync {
  static BrowserSync open(
    AppDatabase db,
    ApiClient api,
    void Function() invalidated,
  ) => platform.openBrowserSync(db, api, invalidated);

  ApiClient get api;
  final events = StreamController<void>.broadcast();
  final projectionUpdates = StreamController<ProjectionUpdate>.broadcast();
  bool connected = false;
  int pending = 0;
  int conflicts = 0;
  String? message;
  String? epoch;
  void Function(Object)? onError;

  Future<void> initialize();
  Future<void> synchronize();
  Future<List<Map<String, dynamic>>> pendingRows();
  Future<String> exportPending();
  Future<void> discard(String id);
  Future<void> keepLocal(String id);
  Future<void> restore(String token);
  Future<String> legacyStatus();
  Future<bool> adoptLegacy();
  Future<String> exportLegacy();
  Future<dynamic> readDraft(String key);
  Future<void> writeDraft(String key, Object? value);
  Future<List<Map<String, dynamic>>> listDrafts(String prefix);
  String generationDraftKey();
  Future<String> submitJob(String workflowId);
  Future<ArchivedFlutter> archivedFlutter();
  Future<int> recoverArchivedJobs(ArchivedFlutter archive);
  void close();
}
