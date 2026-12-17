import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sabuflix/data/playback.dart';
import 'package:sabuflix/data/streams.dart';
import 'package:sabuflix/data/subtitles.dart';

String fixture(String name) => File('test/fixtures/$name').readAsStringSync();

List<SubtitleSource> proSubs() => ((jsonDecode(fixture('opensubtitles_pro.json')) as Map)['subtitles'] as List)
    .map(SubtitleSource.fromJson)
    .whereType<SubtitleSource>()
    .toList();

StreamSource video(String text, {String? filename}) => StreamSource.fromJson(
  {
    'name': 'X 1080p',
    'description': text,
    'url': 'https://cdn.test/v',
    if (filename != null) 'behaviorHints': {'filename': '$filename|^|lixo'},
  },
  addonId: 'x',
  dubbed: false,
)!;

void main() {
  episodeTests();
  test('entende os jeitos de escrever o idioma', () {
    expect(normalizeSubtitleLang('Portuguese (BR)', 'pt-br'), 'pob');
    expect(normalizeSubtitleLang('pob'), 'pob');
    expect(normalizeSubtitleLang('por', 'pt-pt'), 'por');
    expect(normalizeSubtitleLang('eng', 'en'), 'eng');
    expect(normalizeSubtitleLang('English'), 'eng');
    expect(normalizeSubtitleLang('spa'), 'spa');

    final subs = proSubs();
    expect(subs.where((s) => s.isBrazilian), hasLength(8));
    expect(subs.where((s) => s.lang == 'por'), hasLength(4));
    expect(subs.first.release, isNotNull);
    expect(sortSubtitles(subs).first.isBrazilian, isTrue);
  });

  test('escolhe pt-BR do mesmo lançamento do vídeo', () {
    final subs = proSubs();
    final rarbgX265 = video('Pulp.Fiction.1994.1080p.BluRay.x265-RARBG.mkv');
    final picked = pickSubtitle(subs, rarbgX265)!;
    expect(picked.isBrazilian, isTrue);
    expect(picked.release, 'Pulp.Fiction.1994.1080p.BluRay.x265-RARBG');

    final yify = video('', filename: 'Pulp.Fiction.1994.1080p.BrRip.x264.YIFY.mp4');
    expect(pickSubtitle(subs, yify)!.release, 'Pulp.Fiction.1994.1080p.BrRip.x264.YIFY');

    // Sem pt, fica com inglês; com maxTier 1, nada.
    final onlyEnglish = subs.where((s) => s.isEnglish).toList();
    expect(pickSubtitle(onlyEnglish, rarbgX265)!.isEnglish, isTrue);
    expect(pickSubtitle(onlyEnglish, rarbgX265, maxTier: 1), isNull);
  });

  test('limpa o arquivo: sem cabeçalho do addon, sem WEBVTT repetido, sem propaganda', () {
    final clean = cleanSubtitle(fixture('subtitle_ptbr.vtt'));
    expect(clean.startsWith('WEBVTT\n\n00:00:14.417 --> 00:00:18.421\nPulp (polpa, pasta) 1. Matéria'), isTrue);
    expect(clean, isNot(contains('OpenSubtitles')));
    expect('WEBVTT'.allMatches(clean), hasLength(1));
    expect(clean, isNot(contains('\nheader\n')));
    expect(RegExp(r'^\d+$', multiLine: true).hasMatch(clean), isFalse); // sem números de bloco
  });

  test('converte SRT e tira propaganda no fim', () {
    const srt =
        '\uFEFF1\r\n00:00:01,500 --> 00:00:03,000\r\nOlá.\r\n\r\n'
        '2\r\n00:00:04,000 --> 00:00:06,250\r\nTudo bem?\r\n\r\n'
        '3\r\n01:59:00,000 --> 01:59:05,000\r\nAdvertise your product or brand here\r\ncontact www.OpenSubtitles.org today\r\n';
    expect(
      cleanSubtitle(srt),
      'WEBVTT\n\n00:00:01.500 --> 00:00:03.000\nOlá.\n\n00:00:04.000 --> 00:00:06.250\nTudo bem?\n',
    );
  });
}

void episodeTests() {
  test('descarta fonte de outro episódio', () {
    StreamSource src(String d) =>
        StreamSource.fromJson({'name': 'X', 'description': d, 'url': 'https://a.test/v'}, addonId: 'x', dubbed: false)!;
    expect(src('Breaking.Bad.S03.E11.1080p.mkv').matchesEpisode('tt0903747:3:1'), isFalse);
    expect(src('Breaking.Bad.S03E01.1080p.mkv').matchesEpisode('tt0903747:3:1'), isTrue);
    expect(src('breaking.bad.s3e1.720p').matchesEpisode('tt0903747:3:1'), isTrue);
    expect(src('Breaking Bad 1080p (sem marcação)').matchesEpisode('tt0903747:3:1'), isTrue);
    expect(src('Breaking.Bad.S03.E11.1080p.mkv').matchesEpisode('tt0903747'), isTrue); // filme: não se aplica
  });
}
