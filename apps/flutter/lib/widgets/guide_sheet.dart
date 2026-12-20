import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/api.dart';
import '../theme/sg_atoms.dart';
import '../theme/tokens.dart';
import 'brand_mark.dart';

class GuideSheet extends ConsumerStatefulWidget {
  final String exerciseName;
  const GuideSheet({super.key, required this.exerciseName});
  static Future<void> show(BuildContext context, String exerciseName) =>
      showSGSheet<void>(
        context,
        maxHeightFraction: .72,
        child: GuideSheet(exerciseName: exerciseName),
      );
  @override
  ConsumerState<GuideSheet> createState() => _GuideSheetState();
}

class _GuideSheetState extends ConsumerState<GuideSheet> {
  late final api = ref.read(apiProvider);
  late final Future<Map<String, dynamic>> videos = api.json(
    'GET',
    'guides?exercise=${Uri.encodeComponent(widget.exerciseName)}',
  );
  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(widget.exerciseName, style: SGText.display(20, color: p.text)),
            const SizedBox(height: 16),
            FutureBuilder(
              future: videos,
              builder: (context, snapshot) {
                if (snapshot.hasError)
                  return Text(
                    'Could not load guides. You can still search YouTube.',
                    style: SGText.body(14, color: p.textDim),
                  );
                if (!snapshot.hasData) return const LoadingMark();
                return Column(
                  children: [
                    for (final video in snapshot.data!['videos'] as List)
                      ListTile(
                        leading: const Icon(Icons.play_circle_outline),
                        title: Text(
                          video['title'] as String,
                          style: SGText.body(14, color: p.text),
                        ),
                        onTap: () => launchUrl(
                          api.origin.resolve('/guide/${video['id']}'),
                          webOnlyWindowName: '_blank',
                        ),
                      ),
                  ],
                );
              },
            ),
            SGButton.ghost(
              label: 'Search YouTube',
              color: p.accent,
              onTap: () => launchUrl(
                Uri.https('www.youtube.com', '/results', {
                  'search_query':
                      '${widget.exerciseName} exercise form tutorial',
                }),
                webOnlyWindowName: '_blank',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
