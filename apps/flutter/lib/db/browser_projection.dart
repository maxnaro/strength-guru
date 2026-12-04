import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';
import 'package:sqlite3/wasm.dart';
import 'package:web/web.dart' as web;

import 'database.dart';

AppDatabase openBrowserProjection() => AppDatabase(
  LazyDatabase(() async {
    final sqlite = await WasmSqlite3.loadFromUrl(
      Uri.parse(web.document.baseURI).resolve('sqlite3.wasm'),
    );
    sqlite.registerVirtualFileSystem(InMemoryFileSystem(), makeDefault: true);
    return WasmDatabase.inMemory(sqlite);
  }),
);
