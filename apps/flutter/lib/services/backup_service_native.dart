import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqlite3/sqlite3.dart';
import '../providers.dart';
import '../theme/sg_atoms.dart';

class BackupService {
  static const _dbName = 'strength_guru';

  static Future<File> _getDbFile() async {
    final docs = await getApplicationDocumentsDirectory();
    return File(p.join(docs.path, '$_dbName.sqlite'));
  }

  static Future<void> backup([WidgetRef? ref]) async {
    final file = await _getDbFile();
    if (!await file.exists()) {
      throw Exception('Database file not found at ${file.path}');
    }

    await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path)], subject: 'StrengthGuru Backup'),
    );
  }

  static Future<bool> restore(WidgetRef ref) async {
    final result = await FilePicker.pickFiles(type: FileType.any);

    if (result == null || result.files.single.path == null) {
      return false;
    }

    final backupFile = File(result.files.single.path!);

    try {
      final testDb = sqlite3.open(backupFile.path);
      try {
        final integrity = testDb.select('PRAGMA integrity_check');
        if (integrity.first.columnAt(0) != 'ok') {
          throw Exception('Database integrity check failed.');
        }

        final tables = testDb.select(
          "SELECT name FROM sqlite_master WHERE type='table' AND name='mesocycles'",
        );
        if (tables.isEmpty) {
          throw Exception('Invalid StrengthGuru backup (missing core tables).');
        }
      } finally {
        testDb.close();
      }
    } catch (e) {
      throw Exception(
        'The selected file is not a valid StrengthGuru backup: $e',
      );
    }

    if (!ref.context.mounted) return false;
    final confirmed = await showSGConfirmation(
      ref.context,
      title: 'Replace all training data?',
      message:
          'Restoring deletes your current training data and replaces it with the backup.',
      confirmLabel: 'Restore',
    );
    if (confirmed != true) return false;
    final db = ref.read(dbProvider);

    await db.close();

    final dbFile = await _getDbFile();

    final walFile = File('${dbFile.path}-wal');
    final shmFile = File('${dbFile.path}-shm');
    final journalFile = File('${dbFile.path}-journal');

    if (await walFile.exists()) await walFile.delete();
    if (await shmFile.exists()) await shmFile.delete();
    if (await journalFile.exists()) await journalFile.delete();

    await backupFile.copy(dbFile.path);

    ref.invalidate(dbProvider);

    return true;
  }
}
