import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../screens/meso_import_screen.dart';
import '../providers.dart';
import '../services/api.dart';
import '../theme/sg_list.dart';
import '../theme/tokens.dart';
import 'brand_mark.dart';

class AiJobsSheet extends ConsumerStatefulWidget {
  const AiJobsSheet({super.key});
  @override
  ConsumerState<AiJobsSheet> createState() => _AiJobsSheetState();
}

class _AiJobsSheetState extends ConsumerState<AiJobsSheet> {
  Future<List<Map<String, dynamic>>> load() async {
    final sync = ref.read(syncClientProvider)!;
    final api = ref.read(apiProvider);
    final drafts = await Future.wait([
      sync.listDrafts('active:'),
      sync.listDrafts('request:'),
      sync.listDrafts('review:'),
    ]);
    final entries = <String, Map<String, dynamic>>{};
    for (final rows in drafts) {
      for (final row in rows) {
        final key = row['key'] as String;
        final separator = key.indexOf(':');
        final prefix = key.substring(0, separator);
        final id = key.substring(separator + 1);
        entries.putIfAbsent(id, () => {})[prefix] = row['value'];
      }
    }
    return Future.wait(
      entries.entries.map((entry) async {
        final active = entry.value['active'] as String?;
        final request = entry.value['request'] as Map<String, dynamic>?;
        final fallback = <String, dynamic>{
          'workflow': entry.key,
          'kind': request?['kind'] ?? 'Job',
          'state': entry.value.containsKey('review')
              ? 'saved review'
              : active == null
              ? 'saved request'
              : 'unavailable',
        };
        if (active == null) return fallback;
        try {
          final job = await api.json('GET', 'jobs/$active');
          return {...job, 'workflow': entry.key};
        } catch (_) {
          return fallback;
        }
      }),
    );
  }

  late Future<List<Map<String, dynamic>>> _jobs = load();

  void _refresh() => setState(() => _jobs = load());

  Future<void> _cancel(Map<String, dynamic> job) async {
    final llm = ref.read(llmServiceProvider);
    await ref.read(apiProvider).json('DELETE', 'jobs/${job['id']}');
    await llm.clearWorkflow(job['workflow'] as String);
    if (mounted) _refresh();
  }

  void _resume(String workflow) {
    final llm = ref.read(llmServiceProvider);
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => MesoImportScreen(
          resumeWorkflow: true,
          dataProducer: (progress, status) => llm.resumeWorkflow(
            workflow,
            onProgress: progress,
            onReasoning: status,
          ),
        ),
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
                  if (jobs == null)
                    return Center(
                      child: const LoadingMark(),
                    );
                  if (jobs.isEmpty)
                    return const SGListMessage(
                      'Your saved jobs will appear here.',
                    );
                  return ListView.separated(
                    itemCount: jobs.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final job = jobs[index];
                      final active =
                          job['state'] == 'queued' || job['state'] == 'running';
                      return SGListItem(
                        title: '${job['kind']} · ${job['state']}',
                        subtitle: job['progress'] as String?,
                        onTap: () => _resume(job['workflow'] as String),
                        trailing: active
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
