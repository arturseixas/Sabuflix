import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sabuflix/data/streams.dart';
import 'package:sabuflix/data/subtitles.dart';

void main() {
  const timing = '00:00:00.000 --> 00:00:10.000';
  const error = 'WEBVTT\n\n$timing\n>>OpenSubtitles v3+ v0.0.4<<\n\n'
      '$timing\nerror getting sub, Sub ID:8568054';
  const first = SubtitleSource(url: 'https://a.test/1', lang: 'pob');
  const other = SubtitleSource(url: 'https://b.test/2', lang: 'por');
  const english = SubtitleSource(url: 'https://c.test/en', lang: 'eng');

  test('erro do fornecedor com HTTP 200 não vira legenda', () async {
    final old = SubtitleTexts.client;
    final requests = <String>[];
    SubtitleTexts.client = MockClient((request) async {
      requests.add(request.url.host);
      return http.Response(request.url.host == 'b.test' ? '$timing\nOlá!' : error, 200);
    });
    try {
      final none = await SubtitleTexts.loadWithFallback(first, [first, english], null);
      expect(none, isNull);
      final result = await SubtitleTexts.loadWithFallback(first, [first, other, english], null);
      expect(result?.$1, other);
      expect(result?.$2, contains('Olá!'));
      expect(requests, ['a.test', 'a.test', 'b.test']);
    } finally {
      SubtitleTexts.client = old;
    }
  });
}
