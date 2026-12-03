import 'dart:convert';

import 'package:drift_flutter/drift_flutter.dart';

import 'database.dart';

AppDatabase openDatabase({String? accountId}) => AppDatabase(
  driftDatabase(
    name: accountId == null
        ? 'strength_guru'
        : 'strength_guru_account_${base64Url.encode(utf8.encode(accountId))}',
    web: DriftWebOptions(
      sqlite3Wasm: Uri.parse('/flutter/sqlite3.wasm'),
      driftWorker: Uri.parse('/flutter/drift_worker.dart.js'),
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
