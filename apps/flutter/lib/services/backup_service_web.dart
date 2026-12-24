import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../platform/download.dart';
import '../providers.dart';
import '../theme/sg_atoms.dart';

class BackupService {
  static Future<void> backup([WidgetRef? ref]) async {
    final sync = ref!.read(syncClientProvider)!;
    await sync.synchronize();
    if (sync.pending > 0)
      throw StateError(
        'Resolve or export pending changes before creating a server backup.',
      );
    final response = await sync.api.request('GET', 'backups');
    await downloadBytes(
      response.bodyBytes,
      'strength-guru.sqlite',
      'application/vnd.sqlite3',
    );
  }

  static Future<bool> restore(WidgetRef ref) async {
    final sync = ref.read(syncClientProvider)!;
    await sync.synchronize();
    if (sync.pending > 0)
      throw StateError(
        'Export or resolve pending workout changes before restoring.',
      );
    final result = await FilePicker.pickFiles(withData: true);
    if (result == null || result.files.single.bytes == null) return false;
    final inspected = await sync.api.request(
      'POST',
      'backups/inspect',
      bytes: result.files.single.bytes,
    );
    final preview = Map<String, dynamic>.from(
      jsonDecode(inspected.body) as Map,
    );
    if (!ref.context.mounted) return false;
    final counts = preview['counts'] as Map;
    final confirmed = await showSGConfirmation(
      ref.context,
      title: 'Replace all training data?',
      message:
          'Restoring deletes this account\'s current training data and replaces it with the backup: ${counts['mesocycles']} plans, ${counts['session_logs']} sessions and ${counts['set_entries']} sets. A recovery snapshot is saved first.',
      confirmLabel: 'Restore',
    );
    if (confirmed != true) return false;
    await sync.synchronize();
    if (sync.pending > 0)
      throw StateError('Resolve pending changes before restoring.');
    await sync.restore(preview['token'] as String);
    ref.invalidate(activeMesoProvider);
    ref.invalidate(allMesosProvider);
    return true;
  }
}
