import 'package:drift_flutter/drift_flutter.dart';

import '../platform/web_mount.dart';
import 'account_database_name.dart';
import 'database.dart';

AppDatabase openDatabase({String? accountId}) => AppDatabase(
  driftDatabase(
    name: accountId == null
        ? 'strength_guru'
        : accountDatabaseName(accountId),
    web: DriftWebOptions(
      sqlite3Wasm: Uri.parse('${webMount}sqlite3.wasm'),
      driftWorker: Uri.parse('${webMount}drift_worker.dart.js'),
      onResult: (result) {
        if (result.chosenImplementation.toString().toLowerCase().contains(
          'memory',
        )) {
          throw StateError(
            'Persistent browser storage is unavailable. Open the app outside private browsing to save workouts.',
          );
        }
      },
    ),
  ),
);
