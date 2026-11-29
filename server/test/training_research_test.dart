import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

import '../lib/training_research.dart';

void main() {
  test(
    'uses a preset query and supplies at most two public excerpts',
    () async {
      final client = MockClient((request) async {
        expect(request.url.scheme, 'https');
        expect(request.url.host, 'www.ebi.ac.uk');
        expect(
          request.url.queryParameters['query'],
          contains('resistance training'),
        );
        expect(request.url.toString(), isNot(contains('private-description')));
        expect(request.followRedirects, isFalse);
        return http.Response(
          jsonEncode({
            'resultList': {
              'result': [
                {'id': 'invalid', 'title': 'Skip', 'abstractText': 'skip'},
                for (final id in ['123', '456', '789'])
                  {
                    'id': id,
                    'title': '<b>Training review</b>',
                    'abstractText': '<p>Review conclusion.</p>',
                  },
              ],
            },
          }),
          200,
        );
      });

      final research = await fetchTrainingResearch(
        'private-description',
        client: client,
      );
      expect(
        research,
        contains('Training review (https://pubmed.ncbi.nlm.nih.gov/123/)'),
      );
      expect(research, contains('https://pubmed.ncbi.nlm.nih.gov/456/'));
      expect(research, isNot(contains('/789/')));
      expect(research, isNot(contains('<p>')));
    },
  );

  test('falls back to existing prompts on HTTP and decoding errors', () async {
    for (final response in [
      http.Response('Unavailable', 503),
      http.Response('Invalid JSON', 200),
    ]) {
      final client = MockClient((_) async => response);
      expect(await fetchTrainingResearch('strength', client: client), isEmpty);
    }
  });
}
