import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:strength_guru_core/sync/client.dart';

import '../screens/meso_import_screen.dart';
import '../providers.dart';
import '../services/api.dart';
import '../services/llm_service.dart';
import '../theme/sg_list.dart';
import '../theme/tokens.dart';
import 'brand_mark.dart';

typedef _SavedJob = ({
  String workflow,
  String title,
  String status,
  bool running,
});

class AiJobsSheet extends ConsumerStatefulWidget {
  const AiJobsSheet({super.key});
  @override
  ConsumerState<AiJobsSheet> createState() => _AiJobsSheetState();
}

class _AiJobsSheetState extends ConsumerState<AiJobsSheet> {
  static const _refreshInterval = Duration(seconds: 3);

  late Future<List<_SavedJob>> _jobs = _load();
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(_refreshInterval, (_) => _refresh());
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  Future<List<_SavedJob>> _load() async {
    final sync = ref.read(syncClientProvider)!;
    final api = ref.read(apiProvider);
    final entries = <String, Map<String, dynamic>>{};
    for (final rows in await Future.wait([
      for (final prefix in ['track:', 'active:', 'request:', 'review:'])
        sync.listDrafts(prefix),
    ])) {
      for (final row in rows) {
        final [prefix, id] = (row['key'] as String).split(':');
        entries.putIfAbsent(id, () => {})[prefix] = row['value'];
      }
    }
    final revised = {
      for (final entry in entries.values)
        if (entry['track'] case {'revision': {'parent': final String parent}})
          parent,
    };
    return Future.wait([
      for (final MapEntry(key: id, value: entry) in entries.entries)
        if (!revised.contains(id)) _describe(api, id, entry),
    ]);
  }

  Future<_SavedJob> _describe(
    ApiClient api,
    String workflow,
    Map<String, dynamic> entry,
  ) async {
    final active = entry['active'] as String?;
    Map<String, dynamic>? job;
    if (active != null) {
      try {
        job = await api.json('GET', 'jobs/$active');
      } catch (_) {}
    }
    final kind = AiJobKind.named(
      (entry['track'] as Map?)?['kind'] ??
          (entry['request'] as Map?)?['kind'] ??
          job?['kind'],
    );
    final reviewed = entry.containsKey('review');
    final running =
        !reviewed && const {'queued', 'running'}.contains(job?['state']);
    return (
      workflow: workflow,
      title: kind?.title ?? 'Saved plan',
      status: reviewed
          ? 'Ready to review'
          : switch (job?['state']) {
              'queued' => 'Waiting to start',
              'running' => job!['progress'] as String,
              'complete' => 'Ready to review',
              'failed' => 'Failed. Open to retry.',
              'cancelled' => 'Cancelled. Open to retry.',
              _ => active == null ? 'Not sent yet' : 'Status unavailable',
            },
      running: running,
    );
  }

  void _refresh() => setState(() {
    _jobs = _load();
  });

  Future<void> _cancel(_SavedJob job) async {
    await ref.read(llmServiceProvider).discardWorkflow(job.workflow);
    if (mounted) _refresh();
  }

  void _open(String workflow) {
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => MesoImportScreen(workflow: workflow),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .6,
        child: Column(
          spacing: 12,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Saved jobs',
                    style: SGText.display(20, color: p.text),
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh saved jobs',
                  onPressed: _refresh,
                  icon: Icon(Icons.refresh, color: p.textDim),
                ),
              ],
            ),
            Expanded(
              child: FutureBuilder(
                future: _jobs,
                builder: (context, snapshot) {
                  if (snapshot.hasError)
                    return SGListMessage('${snapshot.error}', error: true);
                  final jobs = snapshot.data;
                  if (jobs == null) return Center(child: const LoadingMark());
                  if (jobs.isEmpty)
                    return const SGListMessage(
                      'Your saved jobs will appear here.',
                    );
                  return ListView.separated(
                    itemCount: jobs.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final job = jobs[index];
                      return SGListItem(
                        title: job.title,
                        subtitle: job.status,
                        onTap: () => _open(job.workflow),
                        trailing: job.running
                            ? IconButton(
                                tooltip: 'Cancel job',
                                icon: Icon(
                                  Icons.cancel_outlined,
                                  color: p.warn,
                                ),
                                onPressed: () => _cancel(job),
                              )
                            : Icon(Icons.chevron_right, color: p.textDim),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
