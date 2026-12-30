import 'dart:async';
import 'dart:io';
import 'dart:isolate';
// ignore: experimental_member_use
import 'package:drift/remote.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:strength_guru_core/sync/storage.dart';
import 'package:strength_guru_core/sync/protocol.dart';
import 'package:uuid/uuid.dart';
import 'store.dart';

typedef _Preview = ({File file, DateTime time, String? epoch});

const _previewLifetime = Duration(hours: 1);
const _expired = ProtocolException(
  'expired_import',
  'Select the backup again.',
);

class Backups {
  final Store store;
  final Directory directory;
  final Future<void> Function()? onRestored;
  final DateTime Function() _now;
  final Map<String, _Preview> _previews = {};
  final Map<String, Future<void>> _restoring = {};
  Backups(
    this.store,
    this.directory, {
    this.onRestored,
    DateTime Function() now = DateTime.now,
  }) : _now = now;

  Future<File> snapshot() async {
    await directory.create(recursive: true);
    final file = File('${directory.path}/${const Uuid().v4()}.sqlite');
    await store.db.customStatement('VACUUM INTO ?', [file.path]);
    return file;
  }

  /// A copy with only the training tables, small enough to restore later.
  Future<List<int>> export() async {
    final file = await snapshot();
    try {
      await _keepTrainingData(file.path);
      return await file.readAsBytes();
    } finally {
      await file.delete();
    }
  }

  static Future<void> _keepTrainingData(String path) => Isolate.run(() {
    final copy = sqlite3.open(path);
    try {
      for (final type in ['trigger', 'table']) {
        for (final row in copy.select(
          r"SELECT name FROM sqlite_master WHERE type = ? AND name LIKE 'sg\_%' ESCAPE '\'",
          [type],
        )) {
          copy.execute('DROP $type "${row['name']}"');
        }
      }
      copy.execute('VACUUM');
    } finally {
      copy.close();
    }
  });

  /// Leaves previews it cannot remove, so that accounts still open.
  Future<void> removeAbandonedPreviews() async {
    if (!await directory.exists()) return;
    final oldest = _now().subtract(_previewLifetime);
    _previews.removeWhere(
      (token, preview) =>
          preview.time.isBefore(oldest) && !_restoring.containsKey(token),
    );
    final kept = {for (final preview in _previews.values) preview.file.path};
    try {
      await for (final file in directory.list()) {
        if (file is File &&
            file.uri.pathSegments.last.startsWith('import-') &&
            !kept.contains(file.path) &&
            (await file.stat()).modified.isBefore(oldest)) {
          await _deletePreview(file);
        }
      }
    } on FileSystemException catch (error) {
      stderr.writeln('Could not list old backup previews: $error');
    }
  }

  static Future<void> _deletePreview(File file) async {
    try {
      await file.delete();
    } on PathNotFoundException {
      return;
    } on FileSystemException catch (error) {
      stderr.writeln('Could not delete an old backup preview: $error');
    }
  }

  Future<Map<String, dynamic>> inspect(List<int> bytes) async {
    await directory.create(recursive: true);
    await removeAbandonedPreviews();
    final epoch = await readMeta(store.db, 'epoch');
    final token = const Uuid().v4();
    final file = File('${directory.path}/import-$token.sqlite');
    await file.writeAsBytes(bytes, flush: true);
    try {
      final source = sqlite3.open(file.path, mode: OpenMode.readOnly);
      try {
        final counts = await _check(source);
        _previews[token] = (file: file, time: _now(), epoch: epoch);
        return {'token': token, 'counts': counts};
      } finally {
        source.close();
      }
    } on SqliteException {
      await file.delete();
      throw const ProtocolException(
        'invalid_backup',
        'This file is not a valid SQLite backup.',
      );
    } catch (_) {
      await file.delete();
      rethrow;
    }
  }

  Future<Map<String, int>> _check(Database source) async {
    source.execute('PRAGMA trusted_schema = OFF');
    if (source.select('PRAGMA integrity_check').single.values.single != 'ok')
      throw const ProtocolException(
        'invalid_backup',
        'SQLite integrity check failed.',
      );
    if (source.select('PRAGMA user_version').single.values.single != 8)
      throw const ProtocolException(
        'unsupported_schema',
        'Export a schema-v8 SQLite backup.',
      );
    final counts = <String, int>{};
    for (final table in trainingKeys.keys) {
      if (source.select(
            'SELECT name FROM sqlite_master WHERE type = ? AND name = ?',
            ['table', table],
          ).length !=
          1)
        throw ProtocolException(
          'invalid_backup',
          'Missing training table: $table.',
        );
      await _checkColumns(source, table);
      counts[table] =
          source.select('SELECT COUNT(*) AS n FROM "$table"').single['n']
              as int;
    }
    if (source.select('PRAGMA foreign_key_check').isNotEmpty)
      throw const ProtocolException(
        'invalid_backup',
        'The backup contains broken training references.',
      );
    return counts;
  }

  Future<void> _checkColumns(Database source, String table) async {
    final live = {
      for (final row
          in await store.db.customSelect('PRAGMA table_info("$table")').get())
        row.read<String>('name'),
    };
    final found = {
      for (final row in source.select('PRAGMA table_info("$table")'))
        row['name'] as String,
    };
    if (live.length != found.length || !live.containsAll(found))
      throw ProtocolException(
        'invalid_backup',
        'The columns of $table do not match this version.',
      );
  }

  Future<void> restore(String token, {String? expectedEpoch}) {
    final running = _restoring[token];
    if (running != null) return running;
    final restoring = _restore(token, expectedEpoch);
    _restoring[token] = restoring;
    return restoring.whenComplete(() => _restoring.remove(token));
  }

  /// Settles a restore whose response was lost: afterwards it has either
  /// finished or can no longer happen.
  Future<void> cancelRestore(String token) async {
    while (_restoring.containsKey(token)) {
      await _restoring[token]!.catchError((_) {});
    }
    final preview = _previews.remove(token);
    if (preview != null) await _deletePreview(preview.file);
  }

  Future<void> _restore(String token, String? expectedEpoch) async {
    final preview = _previews[token];
    if (preview == null) throw _expired;
    var retryable = false;
    try {
      if (_now().difference(preview.time) > _previewLifetime) throw _expired;
      final source = sqlite3.open(preview.file.path, mode: OpenMode.readOnly);
      try {
        await _replaceAfterSnapshot(source, preview.epoch, expectedEpoch);
      } finally {
        source.close();
      }
    } on ProtocolException catch (error) {
      retryable = error.code == 'restore_busy';
      rethrow;
    } finally {
      if (!retryable) {
        _previews.remove(token);
        await _deletePreview(preview.file);
      }
    }
    await onRestored?.call();
  }

  /// Retries until no other change slipped in between the recovery snapshot and
  /// the replacement, so that the snapshot holds everything being replaced.
  Future<void> _replaceAfterSnapshot(
    Database source,
    String? previewedEpoch,
    String? expectedEpoch,
  ) async {
    for (var attempt = 0; attempt < 5; attempt++) {
      final before = await _lastChange();
      final recovery = await snapshot();
      var replaced = false;
      try {
        replaced = await store.db.transaction(() async {
          if (await _lastChange() != before) return false;
          await _checkEpoch(previewedEpoch, expectedEpoch);
          await _replaceTrainingData(source);
          return true;
        });
      } finally {
        if (!replaced) await recovery.delete();
      }
      if (replaced) return;
    }
    throw const ProtocolException(
      'restore_busy',
      'Training data kept changing on another device. Try again shortly.',
      409,
    );
  }

  Future<int> _lastChange() async =>
      (await store.db
              .customSelect(
                'SELECT COALESCE(MAX(seq), 0) AS seq FROM sg_changes',
              )
              .getSingle())
          .read<int>('seq');

  Future<void> _checkEpoch(String? previewed, String? expected) async {
    final epoch = await readMeta(store.db, 'epoch');
    if (expected != null && expected != epoch)
      throw const ProtocolException(
        'dataset_changed',
        'The server dataset changed. Inspect the backup again before restoring.',
        409,
      );
    if (previewed != epoch)
      throw const ProtocolException(
        'expired_import',
        'Another backup was restored after this preview. Select the backup again.',
      );
  }

  Future<void> _replaceTrainingData(Database source) async {
    for (final table in trainingKeys.keys.toList().reversed) {
      await store.db.customStatement('DELETE FROM "$table"');
    }
    for (final table in trainingKeys.keys) {
      for (final row in source.select('SELECT * FROM "$table"')) {
        if (table == 'settings' && (row['key'] as String).startsWith('llm_'))
          continue;
        await _copyRow(table, Map<String, dynamic>.from(row));
      }
    }
    await store.db.customStatement('DELETE FROM sg_revisions');
    await store.db.customStatement('DELETE FROM sg_operations');
    await store.db.customStatement(
      "UPDATE sg_jobs SET state = 'cancelled' WHERE state IN ('running', 'queued')",
    );
    await writeMeta(store.db, 'epoch', const Uuid().v4());
  }

  Future<void> _copyRow(String table, Map<String, dynamic> row) async {
    try {
      await upsertRawRow(store.db, table, row);
    } catch (error) {
      final cause = error is DriftRemoteException ? error.remoteCause : error;
      const constraintViolation = 19;
      if (cause is SqliteException && cause.resultCode != constraintViolation)
        rethrow;
      throw ProtocolException(
        'invalid_backup',
        'The backup has a row in $table that cannot be restored.',
      );
    }
  }
}
