import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sabuflix/data/addons.dart';
import 'package:sabuflix/data/playback.dart';
import 'package:sabuflix/data/streams.dart';
import 'package:shared_preferences/shared_preferences.dart';

String fixture(String name) => File('test/fixtures/$name').readAsStringSync();

/// Resposta JSON em UTF-8 (os addons mandam emoji nos nomes).
http.Response jsonResponse(String body, [int status = 200]) =>
    http.Response(body, status, headers: {'content-type': 'application/json; charset=utf-8'});

const _original = Addon(id: 'hdhub', role: AddonRole.original, manifestUrl: 'https://orig.test/cfg/manifest.json');
const _dubbed = Addon(id: 'frost', role: AddonRole.dubbed, manifestUrl: 'https://dub.test/usr/manifest.json');
const _subs = Addon(id: 'subs', role: AddonRole.subtitles, manifestUrl: 'https://subs.test/manifest.json');

List<StreamSource> hdhubStreams() {
  final json = jsonDecode(fixture('hdhub_streams.json')) as Map<String, dynamic>;
  return (json['streams'] as List)
      .cast<Map<String, dynamic>>()
      .map((j) => StreamSource.fromJson(j, addonId: 'hdhub', dubbed: false))
      .whereType<StreamSource>()
      .toList();
}

Map<String, dynamic> dubbedStream(String url, String title) => {
  'name': 'Frost',
  'title': title,
  'url': url,
  'behaviorHints': {
    'proxyHeaders': {
      'request': {'Referer': 'https://dub.test/'},
    },
  },
};

void main() {
  penguplayTests();
  speedTests();
  group('leitura das fontes', () {
    test('ignora avisos, doações e links externos; lê qualidade, tamanho e áudio', () {
      final list = hdhubStreams();
      expect(list, hasLength(18)); // 20 itens, 2 são só links de doação/Discord
      expect(list.every((s) => s.url.startsWith('https://')), isTrue);

      final r2 = list.firstWhere((s) => s.url.contains('r2.cloudflarestorage') && s.height == 1080);
      expect(r2.sizeLabel, '3,6 GB');
      expect(r2.hevc, isFalse);
      expect(r2.audioLanguages, containsAll(['hi', 'en']));
      expect(r2.audioLabel, 'Original + hindi');

      final cdn = list.firstWhere((s) => s.url.endsWith('/file2'));
      expect(cdn.height, 1080);
      expect(cdn.sizeBytes, 4 << 30); // "[4GB]" no texto
      expect(cdn.hevc, isTrue);

      final remux = list.firstWhere((s) => s.url.contains('file9'));
      expect(remux.remux, isTrue);
      expect(remux.downloadOnly, isTrue);
      expect(remux.qualityLabel, '1080p');
    });

    test('não toca torrent, YouTube nem esquemas estranhos', () {
      StreamSource? parse(Map<String, dynamic> j) => StreamSource.fromJson(j, addonId: 'x', dubbed: false);
      expect(parse({'infoHash': 'abc'}), isNull);
      expect(parse({'ytId': 'abc'}), isNull);
      expect(parse({'externalUrl': 'https://x.test'}), isNull);
      expect(parse({'url': 'magnet:?xt=urn:btih:abc'}), isNull);
      expect(parse({'url': 'https://cdn.test/v.m3u8'})!.isHls, isTrue);
    });

    test('lê cabeçalhos do proxyHeaders e legendas da própria fonte', () {
      final s = StreamSource.fromJson(
        {
          ...dubbedStream('https://dub.test/a.m3u8', 'Filme 1080p Dublado'),
          'subtitles': [
            {'url': 'https://dub.test/pt.srt', 'lang': 'pob'},
            {'url': 'nope', 'lang': 'eng'},
          ],
        },
        addonId: 'frost',
        dubbed: true,
      )!;
      expect(s.headers, {'Referer': 'https://dub.test/'});
      expect(s.subtitles.single.isBrazilian, isTrue);
      expect(s.audioLabel, 'Dublado');
    });
    test('FrostStream: cabeçalhos no campo "headers" e idioma no título', () {
      final s = StreamSource.fromJson(
        {
          'name': 'FrostStream 720p',
          'title': '🎬 Breaking Bad\n🥏 T01·E01\n🍃 MyEmbed\n🌎 Português',
          'url': 'https://froststream.cc/series/v1.abc',
          'behaviorHints': {'notWebReady': true, 'bingeGroup': 'myembed-serie-1396'},
          'headers': {'Referer': 'https://embed.test/', 'User-Agent': 'Mozilla/5.0'},
        },
        addonId: 'froststream',
        dubbed: true,
      )!;
      expect(s.headers, {'Referer': 'https://embed.test/', 'User-Agent': 'Mozilla/5.0'});
      expect(s.height, 720);
      expect(s.hasPortugueseAudio, isTrue);
      expect(s.bingeGroup, 'myembed-serie-1396');
    });
  });

  group('escolha automática', () {
    test('legendado: 1080p leve na frente; remux, 4K enorme e "download only" no fim', () {
      final ranked = rankSources(hdhubStreams(), AudioMode.legendado);
      final first = ranked.first;
      expect(first.height, 1080);
      expect(first.sizeBytes! < 5 * (1 << 30), isTrue);
      expect(first.downloadOnly, isFalse);
      final last = ranked.last;
      expect(last.downloadOnly || last.remux, isTrue);
      expect(ranked.indexWhere((s) => s.remux), greaterThan(ranked.length - 5));
    });

    test('dublado: fontes dubladas na frente, originais como reserva', () {
      final dub = StreamSource.fromJson(
        dubbedStream('https://dub.test/a', 'Filme 720p'),
        addonId: 'frost',
        dubbed: true,
      )!;
      final ranked = rankSources([...hdhubStreams(), dub], AudioMode.dublado);
      expect(ranked.first, dub);
      expect(rankSources([...hdhubStreams(), dub], AudioMode.legendado).last, dub);
    });

    test('legendado de filme estrangeiro evita arquivo só com áudio em hindi', () {
      final hindiOnly = StreamSource.fromJson(
        {'name': 'X 1080p', 'description': 'Hindi', 'url': 'https://a.test/1'},
        addonId: 'x',
        dubbed: false,
      )!;
      final dual = StreamSource.fromJson(
        {'name': 'X 720p', 'description': 'Hindi + English', 'url': 'https://a.test/2'},
        addonId: 'x',
        dubbed: false,
      )!;
      expect(rankSources([hindiOnly, dual], AudioMode.legendado).first, dual);
      expect(rankSources([hindiOnly, dual], AudioMode.legendado, indianTitle: true).first, hindiOnly);
    });

    test('legendas: pt-BR, depois pt, depois inglês; outras somem', () {
      final sorted = sortSubtitles([
        const SubtitleSource(url: 'https://s/1', lang: 'eng'),
        const SubtitleSource(url: 'https://s/2', lang: 'spa'),
        const SubtitleSource(url: 'https://s/3', lang: 'por'),
        const SubtitleSource(url: 'https://s/4', lang: 'pob'),
        const SubtitleSource(url: 'https://s/4', lang: 'pob'),
      ]);
      expect(sorted.map((s) => s.url), ['https://s/4', 'https://s/3', 'https://s/1']);
    });
  });

  group('manifesto', () {
    test('respeita tipos e prefixos de id', () {
      final m = AddonManifest.fromJson(jsonDecode(fixture('hdhub_manifest.json')) as Map<String, dynamic>);
      expect(m.supports('stream', 'movie', 'tt0816692'), isTrue);
      expect(m.supports('stream', 'series', 'tt0903747:1:1'), isTrue);
      expect(m.supports('stream', 'movie', 'yt:abc'), isFalse);
      expect(m.supports('subtitles', 'movie', 'tt0816692'), isFalse);
      expect(m.supports('stream', 'tv', 'tt1'), isFalse);
    });
  });

  group('plano de reprodução', () {
    late List<Uri> requested;
    late Set<String> deadLinks;

    Playback playback({bool dubbedHasStreams = true}) {
      requested = [];
      final client = MockClient((req) async {
        requested.add(req.url);
        final url = req.url.toString();
        if (url == 'https://orig.test/cfg/manifest.json') return http.Response(fixture('hdhub_manifest.json'), 200);
        if (url == 'https://dub.test/usr/manifest.json') return http.Response('{"error":"Acesso negado."}', 403);
        if (url == 'https://subs.test/manifest.json') {
          return http.Response(
            jsonEncode({
              'resources': ['subtitles'],
              'types': ['movie', 'series'],
              'idPrefixes': ['tt'],
            }),
            200,
          );
        }
        if (url.startsWith('https://orig.test/cfg/stream/movie/tt0816692')) {
          return jsonResponse(fixture('hdhub_streams.json'));
        }
        if (url.startsWith('https://dub.test/usr/stream/movie/tt0816692')) {
          return http.Response(
            jsonEncode({
              'streams': dubbedHasStreams ? [dubbedStream('https://dub.test/v/1.m3u8', 'Interstellar 1080p')] : [],
            }),
            200,
          );
        }
        if (url.startsWith('https://subs.test/subtitles/movie/tt0816692')) {
          return http.Response(
            jsonEncode({
              'subtitles': [
                {'id': '1', 'url': 'https://subs.test/f/1.srt', 'lang': 'eng'},
                {'id': '2', 'url': 'https://subs.test/f/2.srt', 'lang': 'pob'},
              ],
            }),
            200,
          );
        }
        // Teste de link (Range: bytes=0-1).
        if ((req.headers['Range'] ?? '').startsWith('bytes=0-')) {
          if (deadLinks.any(url.contains)) return http.Response('<Error>expired</Error>', 403);
          return http.Response('xx', 206, headers: {'content-type': 'video/x-matroska'});
        }
        return http.Response('{}', 404);
      });
      return Playback(
        client: AddonClient(client: client, addons: const [_original, _dubbed, _subs]),
      );
    }

    setUp(() {
      deadLinks = {};
      SharedPreferences.setMockInitialValues({});
    });

    test('legendado: pula o link expirado e deixa ele como última reserva', () async {
      final p = playback();
      final ranked = rankSources(hdhubStreams(), AudioMode.legendado);
      deadLinks = {ranked.first.url};
      final plan = await p.resolve('movie', 'tt0816692', mode: AudioMode.legendado);
      expect(plan.effective, AudioMode.legendado);
      expect(plan.sources.first, ranked[1]);
      expect(plan.verified, contains(ranked[1].url));
      expect(plan.verified, isNot(contains(ranked.first.url)));
      expect(plan.sources.last, ranked.first);
      expect(plan.subtitles.first.lang, 'pob');
      // Manifesto do dublado não carregou, mas a busca de fontes foi feita mesmo assim.
      expect(requested.any((u) => u.host == 'dub.test' && u.path.contains('/stream/')), isTrue);
    });

    test('dublado: usa a fonte dublada com os cabeçalhos dela', () async {
      final plan = await playback().resolve('movie', 'tt0816692', mode: AudioMode.dublado);
      expect(plan.effective, AudioMode.dublado);
      expect(plan.dubbedUnavailable, isFalse);
      expect(plan.sources.first.url, 'https://dub.test/v/1.m3u8');
      expect(plan.sources.first.headers['Referer'], 'https://dub.test/');
    });

    test('dublado sem dublagem cai no legendado e avisa', () async {
      final plan = await playback(dubbedHasStreams: false).resolve('movie', 'tt0816692', mode: AudioMode.dublado);
      expect(plan.effective, AudioMode.legendado);
      expect(plan.dubbedUnavailable, isTrue);
      expect(plan.sources.first.height, 1080);
    });

    test('escolha manual vai primeiro, sem teste', () async {
      final p = playback();
      final pick = hdhubStreams().firstWhere((s) => s.height == 720);
      final plan = await p.resolve('movie', 'tt0816692', mode: AudioMode.legendado, preferred: pick);
      expect(plan.sources.first, pick);
      expect(plan.sources.where((s) => s == pick), hasLength(1));
      expect(requested.where((u) => u.toString() == pick.url), isEmpty);
    });

    test('sem nenhuma fonte, o plano vem vazio', () async {
      final plan = await playback().resolve('movie', 'tt9999999', mode: AudioMode.legendado);
      expect(plan.isEmpty, isTrue);
    });

    test('progresso: retoma no meio, some ao terminar e lembra o episódio', () async {
      SharedPreferences.setMockInitialValues({});
      final p = playback();
      await p.load();
      p.saveProgress('tt1:1:2', const Duration(minutes: 10), const Duration(minutes: 45), seriesId: 'tt1');
      expect(p.progress('tt1:1:2')!.resumable, isTrue);
      expect(p.lastEpisode('tt1'), 'tt1:1:2');
      p.saveProgress('tt1:1:2', const Duration(minutes: 44), const Duration(minutes: 45), seriesId: 'tt1');
      expect(p.progress('tt1:1:2'), isNull);

      p.setMode(AudioMode.dublado);
      final reloaded = playback();
      await reloaded.load();
      expect(reloaded.mode, AudioMode.dublado);
      expect(reloaded.lastEpisode('tt1'), 'tt1:1:2');
    });
  });
}

List<StreamSource> penguStreams() {
  final json = jsonDecode(fixture('penguplay_streams.json')) as Map<String, dynamic>;
  return (json['streams'] as List)
      .cast<Map<String, dynamic>>()
      .map((j) => StreamSource.fromJson(j, addonId: 'penguplay', dubbed: false))
      .whereType<StreamSource>()
      .toList();
}

void penguplayTests() {
  group('PenguPlay', () {
    StreamSource find(String text) => penguStreams().firstWhere((s) => s.description.contains(text));

    test('lê dublagens, legendas fixas e "Original Audio"', () {
      final list = penguStreams();
      expect(list, hasLength(24)); // 25 itens, 1 é o pedido de doação

      final russianSubs = find('Russian sub audio');
      expect(russianSubs.hardsubLanguage, 'ru');
      expect(russianSubs.foreignHardsub, isTrue);
      expect(russianSubs.audioLabel, 'Original · legenda fixa em russo');

      final french = find('French dub audio');
      expect(french.dubLanguage, 'fr');
      expect(french.foreignDub, isTrue);
      expect(french.audioLabel, 'Dublado em francês');

      final hindi = find('Hindi dub audio');
      expect(hindi.indianDubOnly, isTrue);

      // "[Hindi]" no título não vale mais que "Original Audio".
      final original = find('MP4 • Original Audio • ~1.4 Mbps');
      expect(original.originalAudio, isTrue);
      expect(original.indianDubOnly, isFalse);
      expect(original.audioLabel, 'Original');
      expect(original.suitsSubbed(), isTrue);

      expect(find('Audio: English').audioLanguages, {'en'});
      expect(find('H.265 • DASH • Original Audio').isAdaptive, isTrue);
      expect(find('HLS • BluRay • x264 • ~3.5').isAdaptive, isTrue);
      expect(find('VegaMovies · PixelDrain').isAdaptive, isFalse);
    });

    test('legendado nunca começa por dublagem estrangeira ou legenda fixa', () {
      final ranked = rankSources(penguStreams(), AudioMode.legendado);
      final firstHalf = ranked.take(ranked.length ~/ 2);
      expect(firstHalf.any((s) => s.foreignDub || s.foreignHardsub || s.indianDubOnly), isFalse);
      expect(ranked.first.height, 1080);
      expect(ranked.last.foreignDub || ranked.last.foreignHardsub || ranked.last.indianDubOnly, isTrue);
    });

    test('português declarado conta como dublado; legenda fixa em português não', () {
      StreamSource s(String d) => StreamSource.fromJson(
        {'name': 'X 1080p', 'description': d, 'url': 'https://a.test/x'},
        addonId: 'p',
        dubbed: false,
      )!;
      expect(s('MP4 • Portuguese dub audio').hasPortugueseAudio, isTrue);
      expect(s('MP4 • Portuguese dub audio').audioLabel, 'Dublado');
      expect(s('🎧 Audio: Portuguese, English').audioLabel, 'Dublado e original');
      expect(s('MP4 • Portuguese sub audio').hasPortugueseAudio, isFalse);
      expect(s('MP4 • Portuguese sub audio').foreignHardsub, isFalse);
    });
  });

  test('não espera o addon lento quando o rápido já trouxe fontes', () async {
    const fast = Addon(id: 'fast', role: AddonRole.original, manifestUrl: 'https://fast.test/manifest.json');
    const slow = Addon(id: 'slow', role: AddonRole.original, manifestUrl: 'https://slow.test/manifest.json');
    final client = MockClient((req) async {
      if (req.url.path.endsWith('manifest.json')) return http.Response('{}', 404);
      if (req.url.host == 'slow.test') {
        await Future<void>.delayed(const Duration(milliseconds: 600));
        return jsonResponse(
          jsonEncode({
            'streams': [
              {'name': 'Slow 1080p', 'url': 'https://s.test/1'},
            ],
          }),
        );
      }
      return jsonResponse(
        jsonEncode({
          'streams': [
            {'name': 'Fast 720p', 'url': 'https://f.test/1'},
          ],
        }),
      );
    });
    final p = Playback(
      client: AddonClient(client: client, addons: const [slow, fast]),
    );

    final sw = Stopwatch()..start();
    final (first, _) = await p.fetchAll('movie', 'tt1', patience: const Duration(milliseconds: 50));
    expect(sw.elapsedMilliseconds, lessThan(500));
    expect(first.map((s) => s.url), ['https://f.test/1']);

    await Future<void>.delayed(const Duration(milliseconds: 700));
    final (later, _) = await p.fetchAll('movie', 'tt1', patience: const Duration(milliseconds: 50));
    // O lento chegou no cache e entra na ordem dos addons.
    expect(later.map((s) => s.url), ['https://s.test/1', 'https://f.test/1']);
  });
}

void speedTests() {
  group('rapidez', () {
    const a = Addon(id: 'a', role: AddonRole.original, manifestUrl: 'https://a.test/manifest.json');
    // Três fontes: a melhor (1080p) tem servidor lento, a segunda (720p) responde na hora.
    final streams = [
      {'name': 'X 1080p', 'url': 'https://slow.test/1080'},
      {'name': 'X 720p', 'url': 'https://fast.test/720'},
      {'name': 'X 480p', 'url': 'https://dead.test/480'},
    ];

    Playback make(Map<String, int> probeCalls) => Playback(
      client: AddonClient(
        addons: const [a],
        client: MockClient((req) async {
          if (req.url.path.endsWith('manifest.json')) return http.Response('{}', 404);
          if (req.url.host == 'a.test') return jsonResponse(jsonEncode({'streams': streams}));
          probeCalls.update(req.url.host, (n) => n + 1, ifAbsent: () => 1);
          if (req.url.host == 'slow.test') await Future<void>.delayed(const Duration(seconds: 4));
          if (req.url.host == 'dead.test') return http.Response('gone', 404);
          return http.Response('xx', 206, headers: {'content-type': 'video/mp4'});
        }),
      ),
    );

    test('não espera o servidor lento: toca a melhor que respondeu em ~1,5 s', () async {
      final calls = <String, int>{};
      final p = make(calls);
      final sw = Stopwatch()..start();
      final plan = await p.resolve('movie', 'tt1', mode: AudioMode.legendado);
      expect(sw.elapsed, lessThan(const Duration(milliseconds: 2500)));
      expect(plan.sources.map((s) => s.url), [
        'https://fast.test/720',
        'https://slow.test/1080',
        'https://dead.test/480',
      ]);
      expect(plan.verified, {'https://fast.test/720'});
    });

    test('a melhor responde na hora: não espera o resto', () async {
      final calls = <String, int>{};
      final p = Playback(
        client: AddonClient(
          addons: const [a],
          client: MockClient((req) async {
            if (req.url.path.endsWith('manifest.json')) return http.Response('{}', 404);
            if (req.url.host == 'a.test') return jsonResponse(jsonEncode({'streams': streams}));
            if (req.url.host != 'slow.test') await Future<void>.delayed(const Duration(seconds: 4));
            return http.Response('xx', 206, headers: {'content-type': 'video/mp4'});
          }),
        ),
      );
      final sw = Stopwatch()..start();
      final plan = await p.resolve('movie', 'tt1', mode: AudioMode.legendado);
      expect(sw.elapsed, lessThan(const Duration(milliseconds: 1000)));
      expect(plan.sources.first.url, 'https://slow.test/1080');
      expect(calls, isEmpty);
    });

    test('o plano da página do título é reaproveitado no play', () async {
      final calls = <String, int>{};
      final p = make(calls);
      p.prefetch('movie', 'tt1');
      await Future<void>.delayed(const Duration(milliseconds: 2000));
      final sw = Stopwatch()..start();
      final plan = await p.resolve('movie', 'tt1');
      expect(sw.elapsed, lessThan(const Duration(milliseconds: 50)));
      expect(plan.sources.first.url, 'https://fast.test/720');
      expect(calls['fast.test'], 1); // testado uma vez só

      p.forget('movie', 'tt1');
      final again = p.resolve('movie', 'tt1');
      expect(identical(again, p.resolve('movie', 'tt1')), isTrue); // pedidos juntos dividem o mesmo plano
    });
  });
}
