import 'package:drift/wasm.dart';
import 'package:web/web.dart' as web;

import '../db/account_database_name.dart';
import '../db/database.dart';
import 'archived_flutter.dart';

Future<ArchivedFlutter> readArchivedFlutter(String accountId) async {
  final name = accountDatabaseName(accountId);
  final base = Uri.parse(web.document.baseURI);
  final probe = await WasmDatabase.probe(
    sqlite3Uri: base.resolve('sqlite3.wasm'),
    driftWorkerUri: base.resolve('drift_worker.dart.js'),
    databaseName: name,
  );
  final databases = <ArchivedFlutterDatabase>[];
  final storages = probe.availableStorages.toList()
    ..sort((a, b) => a.index.compareTo(b.index));

  for (final (storage, databaseName) in probe.existingDatabases.toSet()) {
    if (databaseName != name) continue;
    final implementation = storages
        .where((candidate) => candidate.storageApi == storage)
        .firstOrNull;
    if (implementation == null) {
      throw StateError('This browser could not open the archived database.');
    }
    final connection = await probe.open(
      implementation,
      name,
      enableMigrations: false,
    );
    final db = AppDatabase(connection);
    try {
      databases.add(await readArchivedFlutterDatabase(db, storage.name));
    } finally {
      await db.close();
    }
  }

  return ArchivedFlutter(accountId, databases);
}

Future<ArchivedFlutterDatabase> readArchivedFlutterDatabase(
  AppDatabase db,
  String storage,
) => db.transaction(() async {
  final tables = {
    for (final row
        in await db
            .customSelect(
              "SELECT name FROM sqlite_master WHERE type = 'table' AND name IN ('sg_meta', 'sg_outbox')",
            )
            .get())
      row.read<String>('name'),
  };
  final metadata = {
    if (tables.contains('sg_meta'))
      for (final row
          in await db
              .customSelect(
                "SELECT key, value FROM sg_meta WHERE key IN ('epoch', 'cursor', 'ai_jobs') OR key LIKE 'result:%'",
              )
              .get())
        row.read<String>('key'): row.read<String>('value'),
  };
  final operations = [
    if (tables.contains('sg_outbox'))
      for (final row
          in await db
              .customSelect(
                'SELECT id, resource, body, state, error FROM sg_outbox ORDER BY rowid',
              )
              .get())
        row.data,
  ];
  return ArchivedFlutterDatabase(
    storage: storage,
    epoch: metadata['epoch'],
    cursor: metadata['cursor'],
    operations: operations,
    results: {
      for (final entry in metadata.entries)
        if (entry.key.startsWith('result:'))
          entry.key.substring(7): entry.value,
    },
    jobIds: {
      for (final id in (metadata['ai_jobs'] ?? '').split(','))
        if (id.isNotEmpty) id,
    },
  );
});
