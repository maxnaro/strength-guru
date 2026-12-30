import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import '../platform/download.dart';
import '../services/browser_sync.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_motion.dart';
import '../theme/tokens.dart';

String syncLabel(BrowserSync sync) => sync.conflicts > 0
    ? '${sync.conflicts} ${sync.conflicts == 1 ? 'conflict' : 'conflicts'}'
    : sync.pending > 0
    ? '${sync.pending} pending'
    : sync.connected
    ? 'Synced'
    : 'Offline';

class SyncStatus extends ConsumerWidget {
  const SyncStatus({super.key, this.onlyWhenNeeded = false});

  final bool onlyWhenNeeded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncClientProvider);
    if (sync == null) return const SizedBox.shrink();
    return StreamBuilder<void>(
      stream: sync.events.stream,
      builder: (context, _) {
        final settled =
            sync.connected && sync.pending == 0 && sync.conflicts == 0;
        if (onlyWhenNeeded && settled) return const SizedBox.shrink();
        final p = pal(context);
        final label = syncLabel(sync);
        return Semantics(
          container: true,
          button: true,
          label: label,
          excludeSemantics: true,
          onTap: () => showSyncReview(context, ref),
          child: InkWell(
            onTap: () => showSyncReview(context, ref),
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                border: Border.all(color: p.border),
                borderRadius: BorderRadius.circular(SGRadius.card),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.circle,
                    size: 6,
                    color: sync.connected && sync.conflicts == 0
                        ? p.success
                        : p.accent,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      label,
                      style: SGText.body(
                        12,
                        weight: FontWeight.w700,
                        color: p.textDim,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

Future<void> showSyncReview(BuildContext parentContext, WidgetRef ref) async {
  final sync = ref.read(syncClientProvider);
  if (sync == null) {
    await showSGSheet<void>(
      parentContext,
      child: Text(
        'Training data is stored locally on this device.',
        style: SGText.body(14, color: pal(parentContext).textDim),
      ),
    );
    return;
  }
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
                    Uint8List.fromList(utf8.encode(await sync.exportPending())),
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
                onTap: () async {
                  Navigator.pop(sheetContext);
                  final reload = await showSGConfirmation(
                    parentContext,
                    title: 'Reload app update?',
                    message: sync.pending == 0
                        ? 'This will reload the app.'
                        : 'Pending changes are saved on this device. This will reload the app.',
                    confirmLabel: 'Reload',
                    destructive: false,
                  );
                  if (reload == true && parentContext.mounted) {
                    ref.read(activateUpdateProvider)();
                  }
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
                    '${_pendingResourceLabel(row)} · ${row['state'] == 'conflict' ? 'Conflict' : 'Pending'}',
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
                              !_unrepeatable.contains(row['code']))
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
                              final confirm = await showSGConfirmation(
                                context,
                                title: 'Discard this local change?',
                                message:
                                    'Export pending changes first if you want to retain a copy. The server version will be used.',
                                confirmLabel: 'Discard',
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

const _unrepeatable = {
  'result_unconfirmed',
  'dataset_changed',
  'program_changed',
  'deleted_reference',
  'plan_changed',
  'upgrade_required',
};

String _pendingResourceLabel(Map<String, dynamic> row) {
  final resource = row['resource'] as String? ?? '';
  if (resource == 'program') return 'Training plan';
  if (resource.startsWith('session:')) return 'Workout session';
  if (resource.startsWith('set:')) return 'Workout set';
  if (resource.startsWith('workout_supersets:')) return 'Workout superset';
  if (resource.startsWith('setting:')) return 'Workout setting';
  return resource.isEmpty ? 'Change' : resource;
}

Future<void> showArchivedFlutterRecovery(
  BuildContext context,
  BrowserSync sync,
) async {
  final loading = sync.archivedFlutter();
  await showDialog<void>(
    context: context,
    animationStyle: SGMotion.dialog(context),
    builder: (dialogContext) => FutureBuilder(
      future: loading,
      builder: (context, snapshot) {
        final archive = snapshot.data;
        final hasData =
            archive != null &&
            (archive.operationCount > 0 ||
                archive.resultCount > 0 ||
                archive.jobIds.isNotEmpty);
        final p = pal(context);
        return AlertDialog(
          backgroundColor: p.surface,
          title: Text(
            'Recover comparison app data',
            style: SGText.display(20, color: p.text),
          ),
          contentTextStyle: SGText.body(15, color: p.textDim),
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
                  'Recovered jobs appear under Saved jobs on Profile.',
                ),
          actions: [
            SGButton.ghost(
              label: 'Close',
              color: p.textDim,
              onTap: () => Navigator.pop(dialogContext),
            ),
            if (hasData)
              SGButton.soft(
                label: 'Download recovery data',
                color: p.accent,
                onTap: () async {
                  final data = await sync.archivedFlutter();
                  await downloadBytes(
                    Uint8List.fromList(utf8.encode(data.export())),
                    'strength-guru-comparison-recovery.json',
                    'application/json',
                  );
                },
              ),
            if (archive?.jobIds.isNotEmpty == true)
              SGButton.solid(
                label: 'Recover saved jobs',
                color: p.accent,
                onTap: () async {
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
              ),
          ],
        );
      },
    ),
  );
}
