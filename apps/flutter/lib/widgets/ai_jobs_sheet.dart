import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../screens/meso_import_screen.dart';
import '../providers.dart';
import '../services/api.dart';
import '../theme/tokens.dart';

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
          'kind': request?['kind'] ?? 'AI job',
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

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .6,
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'AI jobs',
                    style: SGText.display(20, color: pal(context).text),
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh AI jobs',
                  onPressed: () => setState(() {}),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            Expanded(
              child: FutureBuilder(
                future: load(),
                builder: (context, snapshot) {
                  if (snapshot.hasError) return Text('${snapshot.error}');
                  if (!snapshot.hasData)
                    return const Center(child: CircularProgressIndicator());
                  if (snapshot.data!.isEmpty)
                    return const Center(
                      child: Text('Your AI jobs will appear here.'),
                    );
                  return ListView(
                    children: [
                      for (final job in snapshot.data!)
                        ListTile(
                          title: Text('${job['kind']} · ${job['state']}'),
                          subtitle: Text(job['progress'] as String? ?? ''),
                          onTap: () {
                            final llm = ref.read(llmServiceProvider);
                            Navigator.pop(context);
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => MesoImportScreen(
                                  resumeWorkflow: true,
                                  dataProducer: (progress, status) =>
                                      llm.resumeWorkflow(
                                        job['workflow'] as String,
                                        onProgress: progress,
                                        onReasoning: status,
                                      ),
                                ),
                              ),
                            );
                          },
                          trailing: ['queued', 'running'].contains(job['state'])
                              ? IconButton(
                                  tooltip: 'Cancel AI job',
                                  icon: const Icon(Icons.cancel_outlined),
                                  onPressed: () async {
                                    final llm = ref.read(llmServiceProvider);
                                    await ref
                                        .read(apiProvider)
                                        .json('DELETE', 'jobs/${job['id']}');
                                    await llm.clearWorkflow(job['workflow'] as String);
                                    if (mounted) setState(() {});
                                  },
                                )
                              : null,
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
