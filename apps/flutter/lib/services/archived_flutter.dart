import 'dart:convert';

class ArchivedFlutter {
  ArchivedFlutter(this.accountId, this.databases);

  final String accountId;
  final List<ArchivedFlutterDatabase> databases;

  int get operationCount =>
      databases.fold(0, (count, db) => count + db.operations.length);

  int get resultCount =>
      databases.fold(0, (count, db) => count + db.results.length);

  Set<String> get jobIds => {for (final db in databases) ...db.jobIds};

  String export() => const JsonEncoder.withIndent('  ').convert({
    'format': 'strength-guru-archived-flutter-v1',
    'accountId': accountId,
    'databases': databases.map((db) => db.toJson()).toList(),
  });
}

class ArchivedFlutterDatabase {
  ArchivedFlutterDatabase({
    required this.storage,
    required this.epoch,
    required this.cursor,
    required this.operations,
    required this.results,
    required this.jobIds,
  });

  final String storage;
  final String? epoch;
  final String? cursor;
  final List<Map<String, dynamic>> operations;
  final Map<String, String> results;
  final Set<String> jobIds;

  Map<String, dynamic> toJson() => {
    'storage': storage,
    'epoch': epoch,
    'cursor': cursor,
    'operations': operations,
    'results': results,
    'jobIds': jobIds.toList(),
  };
}
