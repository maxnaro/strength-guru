import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

Future<String> fetchTrainingResearch(String goal, {http.Client? client}) async {
  final topic = switch (goal) {
    'strength' => 'TITLE_ABS:strength AND TITLE_ABS:"training volume"',
    'hypertrophy' => 'TITLE_ABS:hypertrophy',
    _ => 'TITLE_ABS:strength AND TITLE_ABS:hypertrophy',
  };
  final uri = Uri.https('www.ebi.ac.uk', '/europepmc/webservices/rest/search', {
    'query':
        'SRC:MED AND HAS_ABSTRACT:Y AND PUB_TYPE:"meta-analysis" AND TITLE_ABS:"resistance training" AND $topic',
    'format': 'json',
    'resultType': 'core',
    'pageSize': '2',
  });
  final transport = client ?? http.Client();
  try {
    return await _readResearch(
      transport,
      uri,
    ).timeout(const Duration(seconds: 12));
  } on Exception {
    return '';
  } finally {
    if (client == null) transport.close();
  }
}

Future<String> _readResearch(http.Client client, Uri uri) async {
  final request = http.Request('GET', uri)..followRedirects = false;
  final response = await client.send(request);
  if (response.statusCode != 200) return '';

  final body = <int>[];
  await for (final chunk in response.stream) {
    if (body.length + chunk.length > 256 * 1024) return '';
    body.addAll(chunk);
  }
  final data = jsonDecode(utf8.decode(body));
  if (data is! Map || data['resultList'] is! Map) return '';
  final results = data['resultList']['result'];
  if (results is! List) return '';

  final references = <String>[];
  for (final result in results.whereType<Map>()) {
    final id = result['id'];
    if (id is! String || !RegExp(r'^\d{1,12}$').hasMatch(id)) continue;
    final title = _plainText(result['title']);
    final abstract = _plainText(result['abstractText']);
    if (title.isEmpty || abstract.isEmpty) continue;
    final titleExcerpt = title.length <= 220
        ? title
        : '${title.substring(0, 220)}…';
    // The conclusion is usually at the end of a structured abstract.
    final excerpt = abstract.length <= 720
        ? abstract
        : '…${abstract.substring(abstract.length - 720)}';
    references.add(
      '$titleExcerpt (https://pubmed.ncbi.nlm.nih.gov/$id/)\n$excerpt',
    );
    if (references.length == 2) break;
  }
  return references.join('\n\n');
}

String _plainText(Object? value) => value is String
    ? value
          .replaceAll(RegExp(r'<[^>]*>'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim()
    : '';
