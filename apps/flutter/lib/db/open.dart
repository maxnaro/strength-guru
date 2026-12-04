import 'package:drift_flutter/drift_flutter.dart';

import 'account_database_name.dart';
import 'database.dart';

AppDatabase openDatabase({String? accountId}) => AppDatabase(
  driftDatabase(
    name: accountId == null ? 'strength_guru' : accountDatabaseName(accountId),
    web: DriftWebOptions(
      sqlite3Wasm: Uri.parse('/sqlite3.wasm'),
      driftWorker: Uri.parse('/drift_worker.dart.js'),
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
