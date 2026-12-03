import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:strength_guru_core/sync/storage.dart';
import '../screens/meso_import_screen.dart';
import '../providers.dart';
import '../services/api.dart';

class AiJobsSheet extends ConsumerStatefulWidget {
  const AiJobsSheet({super.key});
  @override
  ConsumerState<AiJobsSheet> createState() => _AiJobsSheetState();
}

class _AiJobsSheetState extends ConsumerState<AiJobsSheet> {
  Future<List<Map<String, dynamic>>> load() async {
    final db = ref.read(dbProvider);
    final api = ref.read(apiProvider);
    final ids = (await readMeta(db, 'ai_jobs') ?? '')
        .split(',')
        .where((s) => s.isNotEmpty);
    return Future.wait(
      ids.map((id) async {
        try {
          return await api.json('GET', 'jobs/$id');
        } catch (_) {
          return <String, dynamic>{
            'id': id,
            'state': 'unavailable',
            'kind': 'AI job',
          };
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
                const Expanded(
                  child: Text('AI jobs', style: TextStyle(fontSize: 20)),
                ),
                IconButton(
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
                                  dataProducer: (progress, status) =>
                                      llm.resumeJob(
                                        job['id'] as String,
                                        onProgress: progress,
                                        onReasoning: status,
                                      ),
                                ),
                              ),
                            );
                          },
                          trailing: ['queued', 'running'].contains(job['state'])
                              ? IconButton(
                                  icon: const Icon(Icons.cancel_outlined),
                                  onPressed: () async {
                                    await ref.read(apiProvider).json(
                                      'DELETE',
                                      'jobs/${job['id']}',
                                    );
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
