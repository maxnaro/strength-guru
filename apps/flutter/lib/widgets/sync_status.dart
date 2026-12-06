import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import '../platform/download.dart';
import '../services/browser_sync.dart';
import '../theme/sg_atoms.dart';
import '../theme/tokens.dart';
import 'ai_jobs_sheet.dart';

class SyncStatus extends ConsumerWidget {
  const SyncStatus({super.key, this.signOut});
  final Future<void> Function()? signOut;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncClientProvider);
    if (sync == null) return const SizedBox.shrink();
    return StreamBuilder<void>(
      stream: sync.events.stream,
      builder: (context, _) {
        final label = sync.conflicts > 0
            ? '${sync.conflicts} changes need review'
            : sync.pending > 0
            ? '${sync.pending} changes pending sync'
            : sync.connected
            ? 'Synced'
            : 'Offline · saved on this device';
        return Material(
          color: Theme.of(context).colorScheme.surface,
          child: InkWell(
            onTap: () => _review(context, ref),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
              child: Row(
                children: [
                  Icon(
                    sync.connected
                        ? Icons.cloud_done_outlined
                        : Icons.cloud_off,
                    size: 16,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(label, style: const TextStyle(fontSize: 12)),
                  ),
                  const Icon(Icons.chevron_right, size: 16),
                  if (signOut != null)
                    IconButton(
                      tooltip: 'Sign out',
                      icon: const Icon(Icons.logout, size: 18),
                      onPressed: signOut,
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _review(BuildContext parentContext, WidgetRef ref) async {
    final sync = ref.read(syncClientProvider)!;
    await showSGSheet<void>(
      parentContext,
      maxHeightFraction: .65,
      child: StatefulBuilder(
        builder: (sheetContext, setState) {
          final p = pal(sheetContext);
          return FutureBuilder(
            future: sync.pendingRows(),
            builder: (context, snapshot) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sync and pending changes',
                  style: SGText.display(20, color: p.text),
                ),
                if (sync.message != null) ...[
                  const SizedBox(height: 8),
                  Text(sync.message!, style: SGText.body(14, color: p.textDim)),
                ],
                const SizedBox(height: 24),
                SGButton.solid(
                  label: 'Retry sync',
                  leadingIcon: Icon(Icons.sync, size: 18, color: p.bg),
                  fullWidth: true,
                  onTap: () async {
                    try {
                      await sync.synchronize();
                    } catch (_) {}
                    if (sheetContext.mounted) setState(() {});
                  },
                ),
                const SizedBox(height: 12),
                SGButton.soft(
                  label: 'Export pending changes',
                  color: p.accent,
                  leadingIcon: Icon(
                    Icons.file_download_outlined,
                    size: 18,
                    color: p.accent,
                  ),
                  fullWidth: true,
                  onTap: () async {
                    await downloadBytes(
                      Uint8List.fromList(
                        utf8.encode(await sync.exportPending()),
                      ),
                      'strength-guru-pending.json',
                      'application/json',
                    );
                  },
                ),
                const SizedBox(height: 12),
                SGButton.soft(
                  label: 'Apply app update',
                  color: p.accent,
                  leadingIcon: Icon(
                    Icons.system_update_alt,
                    size: 18,
                    color: p.accent,
                  ),
                  fullWidth: true,
                  onTap: () {
                    Navigator.pop(sheetContext);
                    showDialog<void>(
                      context: parentContext,
                      builder: (context) => AlertDialog(
                        title: const Text('Reload app update?'),
                        content: Text(
                          sync.pending == 0
                              ? 'This will reload the app.'
                              : 'Pending changes are saved on this device. This will reload the app.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Cancel'),
                          ),
                          TextButton(
                            onPressed: () {
                              Navigator.pop(context);
                              ref.read(activateUpdateProvider)();
                            },
                            child: const Text('Reload'),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(height: 12),
                SGButton.ghost(
                  label: 'AI jobs and saved results',
                  color: p.textDim,
                  fullWidth: true,
                  onTap: () {
                    Navigator.pop(sheetContext);
                    showSGSheet<void>(
                      parentContext,
                      maxHeightFraction: .72,
                      child: const AiJobsSheet(),
                    );
                  },
                ),
                const SizedBox(height: 12),
                SGButton.ghost(
                  label: 'Recover comparison app data',
                  color: p.textDim,
                  fullWidth: true,
                  onTap: () => showArchivedFlutterRecovery(sheetContext, sync),
                ),
                const SizedBox(height: 24),
                Text(
                  'PENDING CHANGES',
                  style: SGText.mono(11, color: p.textFaint, ls: 1.2),
                ),
                const SizedBox(height: 12),
                if (snapshot.hasError)
                  Text(
                    'Could not read pending changes.',
                    style: SGText.body(14, color: p.textDim),
                  ),
                if (snapshot.hasData && snapshot.data!.isEmpty)
                  Text(
                    'No pending changes.',
                    style: SGText.body(14, color: p.textDim),
                  ),
                for (final row in snapshot.data ?? [])
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${_pendingResourceLabel(row)} · ${row['state'] == 'conflict' ? 'Needs review' : 'Pending'}',
                      style: SGText.body(
                        15,
                        weight: FontWeight.w700,
                        color: p.text,
                      ),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          row['error'] as String? ??
                              'Waiting for server acknowledgement',
                          style: SGText.body(13, color: p.textDim),
                        ),
                        Wrap(
                          spacing: 8,
                          children: [
                            if (row['state'] == 'conflict' &&
                                row['code'] != 'result_unconfirmed' &&
                                row['code'] != 'dataset_changed')
                              SGButton.ghost(
                                label: 'Keep my edit',
                                color: p.accent,
                                onTap: () async {
                                  try {
                                    await sync.keepLocal(row['id'] as String);
                                  } catch (_) {}
                                  if (sheetContext.mounted) setState(() {});
                                },
                              ),
                            SGButton.ghost(
                              label: 'Use server version',
                              color: p.textDim,
                              onTap: () async {
                                final confirm = await showDialog<bool>(
                                  context: context,
                                  builder: (context) => AlertDialog(
                                    title: const Text(
                                      'Discard this local change?',
                                    ),
                                    content: const Text(
                                      'Export pending changes first if you want to retain a copy. The server version will be used.',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(context, false),
                                        child: const Text('Cancel'),
                                      ),
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(context, true),
                                        child: const Text('Discard'),
                                      ),
                                    ],
                                  ),
                                );
                                if (confirm == true) {
                                  try {
                                    await sync.discard(row['id'] as String);
                                  } catch (_) {}
                                }
                                if (sheetContext.mounted) setState(() {});
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                    leading: row['state'] == 'conflict'
                        ? Icon(
                            Icons.warning_amber_rounded,
                            color: p.warn,
                            semanticLabel: 'Conflict needs review',
                          )
                        : Icon(
                            Icons.cloud_upload_outlined,
                            color: p.textDim,
                            semanticLabel: 'Pending sync',
                          ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

String _pendingResourceLabel(Map<String, dynamic> row) {
  final resource = row['resource'] as String? ?? '';
  if (resource == 'program') return 'Training program';
  if (resource.startsWith('session:')) return 'Workout session';
  if (resource.startsWith('set:')) return 'Workout set';
  return resource.isEmpty ? 'Change' : resource;
}

Future<void> showArchivedFlutterRecovery(
  BuildContext context,
  BrowserSync sync,
) async {
  final loading = sync.archivedFlutter();
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => FutureBuilder(
      future: loading,
      builder: (context, snapshot) {
        final archive = snapshot.data;
        final hasData =
            archive != null &&
            (archive.operationCount > 0 ||
                archive.resultCount > 0 ||
                archive.jobIds.isNotEmpty);
        return AlertDialog(
          title: const Text('Recover comparison app data'),
          content: snapshot.connectionState != ConnectionState.done
              ? const LinearProgressIndicator()
              : snapshot.hasError
              ? Text('Could not read saved comparison data. ${snapshot.error}')
              : !hasData
              ? const Text(
                  'No comparison app changes or saved jobs were found for this account.',
                )
              : Text(
                  '${archive.operationCount} pending changes, '
                  '${archive.resultCount} saved command results, and '
                  '${archive.jobIds.length} saved jobs. '
                  'Download workout changes to review their stored request details. '
                  'Recovered jobs appear under AI jobs and saved results.',
                ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
            if (hasData)
              TextButton(
                onPressed: () async {
                  final data = await sync.archivedFlutter();
                  await downloadBytes(
                    Uint8List.fromList(utf8.encode(data.export())),
                    'strength-guru-comparison-recovery.json',
                    'application/json',
                  );
                },
                child: const Text('Download recovery data'),
              ),
            if (archive?.jobIds.isNotEmpty == true)
              FilledButton(
                onPressed: () async {
                  try {
                    final count = await sync.recoverArchivedJobs(archive!);
                    if (!dialogContext.mounted) return;
                    Navigator.pop(dialogContext);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Recovered $count saved jobs.')),
                      );
                    }
                  } catch (error) {
                    if (dialogContext.mounted) {
                      ScaffoldMessenger.of(dialogContext).showSnackBar(
                        SnackBar(
                          content: Text('Could not recover saved jobs. $error'),
                        ),
                      );
                    }
                  }
                },
                child: const Text('Recover saved jobs'),
              ),
          ],
        );
      },
    ),
  );
}
