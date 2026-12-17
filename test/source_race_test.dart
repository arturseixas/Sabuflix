import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sabuflix/data/addons.dart';
import 'package:sabuflix/data/playback.dart';
import 'package:sabuflix/data/streams.dart';

const _json = {'content-type': 'application/json; charset=utf-8'};
const fast = Addon(id: 'fast', role: AddonRole.original, manifestUrl: 'https://fast.test/manifest.json');
const slow = Addon(id: 'slow', role: AddonRole.original, manifestUrl: 'https://slow.test/manifest.json');
const dub = Addon(id: 'dub', role: AddonRole.dubbed, manifestUrl: 'https://dub.test/manifest.json');
const subs = Addon(id: 'subs', role: AddonRole.subtitles, manifestUrl: 'https://subs.test/manifest.json');

Map<String, dynamic> s(String name, String url, {String desc = ''}) => {'name': name, 'url': url, 'description': desc};

/// Addons de mentira com atrasos por servidor. Links de vídeo respondem 206.
class Fake {
  Fake({this.streams = const {}, this.delays = const {}, this.dead = const {}, this.manifestDelay = Duration.zero});
  final Map<String, List<Map<String, dynamic>>> streams; // host do addon → fontes
  final Map<String, Duration> delays; // host → atraso
  final Set<String> dead;
  final Duration manifestDelay;
  final requests = <String>[];

  AddonClient client({List<Addon> addons = const [fast, slow], ResponseCache? disk}) => AddonClient(
    addons: addons,
    disk: disk,
    client: MockClient((req) async {
      requests.add(req.url.toString());
      final host = req.url.host;
      if (req.url.path.endsWith('manifest.json')) {
        await Future<void>.delayed(manifestDelay);
        return http.Response(
          jsonEncode({
            'resources': ['stream', 'subtitles'],
            'types': ['movie', 'series'],
          }),
          200,
        );
      }
      final delay = delays[host];
      if (delay != null) await Future<void>.delayed(delay);
      if (req.url.path.contains('/subtitles/')) {
        return http.Response(
          jsonEncode({
            'subtitles': [
              {'url': 'https://subs.test/pt.srt', 'lang': 'pob'},
            ],
          }),
          200,
          headers: _json,
        );
      }
      if (req.url.path.contains('/stream/')) {
        return http.Response(jsonEncode({'streams': streams[host] ?? []}), 200, headers: _json);
      }
      if (dead.contains(req.url.toString())) return http.Response('gone', 403);
      return http.Response('xx', 206, headers: {'content-type': 'video/mp4', 'content-range': 'bytes 0-1/1000000000'});
    }),
  );
}

Future<(PlaybackPlan, Duration)> timed(SourceRace race) async {
  final sw = Stopwatch()..start();
  final plan = await race.run();
  return (plan, sw.elapsed);
}

void main() {
  lateVerification();
  retryTests();
  test('fonte boa decide na hora, sem esperar o addon lento', () async {
    final f = Fake(
      streams: {
        'fast.test': [s('A 1080p', 'https://cdn.test/a', desc: '2 GB')],
        'slow.test': [s('B 1080p', 'https://cdn.test/b', desc: '2 GB')],
      },
      delays: {'slow.test': const Duration(seconds: 3)},
    );
    final (plan, took) = await timed(
      SourceRace(client: f.client(), type: 'movie', id: 'tt1', requested: AudioMode.legendado),
    );
    expect(took, lessThan(const Duration(milliseconds: 400)));
    expect(plan.sources.first.url, 'https://cdn.test/a');
    expect(plan.verified, {'https://cdn.test/a'});

    // O lento chega depois e vira reserva no mesmo plano.
    await Future<void>.delayed(const Duration(milliseconds: 3200));
    expect(plan.sources.map((s) => s.url), ['https://cdn.test/a', 'https://cdn.test/b']);
  });

  test('só fonte mediana: espera um pouco por uma melhor e fica com ela', () async {
    final f = Fake(
      streams: {
        'fast.test': [s('A 480p', 'https://cdn.test/sd', desc: '700 MB')],
        'slow.test': [s('B 1080p', 'https://cdn.test/hd', desc: '2 GB')],
      },
      delays: {'slow.test': const Duration(milliseconds: 300)},
    );
    final race = SourceRace(
      client: f.client(),
      type: 'movie',
      id: 'tt1',
      requested: AudioMode.legendado,
      settle: const Duration(milliseconds: 800),
    );
    final (plan, took) = await timed(race);
    expect(plan.sources.first.url, 'https://cdn.test/hd');
    expect(took, lessThan(const Duration(milliseconds: 700))); // decidiu quando a boa respondeu
  });

  test('sem nada melhor, a mediana sai no fim da espera curta', () async {
    final f = Fake(
      streams: {
        'fast.test': [s('A 480p', 'https://cdn.test/sd', desc: '700 MB')],
      },
      delays: {'slow.test': const Duration(seconds: 5)},
    );
    final race = SourceRace(
      client: f.client(),
      type: 'movie',
      id: 'tt1',
      requested: AudioMode.legendado,
      settle: const Duration(milliseconds: 500),
    );
    final (plan, took) = await timed(race);
    expect(plan.sources.first.url, 'https://cdn.test/sd');
    expect(took.inMilliseconds, inInclusiveRange(450, 1200));
  });

  test('link expirado é pulado sem atrasar', () async {
    final f = Fake(
      streams: {
        'fast.test': [
          s('A 1080p', 'https://cdn.test/expired', desc: '2 GB'),
          s('B 1080p', 'https://cdn.test/ok', desc: '3 GB'),
        ],
      },
      dead: {'https://cdn.test/expired'},
    );
    final (plan, took) = await timed(
      SourceRace(client: f.client(), type: 'movie', id: 'tt1', requested: AudioMode.legendado),
    );
    expect(took, lessThan(const Duration(milliseconds: 400)));
    expect(plan.sources.first.url, 'https://cdn.test/ok');
    expect(plan.sources.last.url, 'https://cdn.test/expired');
  });

  test('manifesto lento não segura o pedido de fontes', () async {
    final f = Fake(
      streams: {
        'fast.test': [s('A 1080p', 'https://cdn.test/a', desc: '2 GB')],
      },
      manifestDelay: const Duration(seconds: 3),
    );
    final (plan, took) = await timed(
      SourceRace(
        client: f.client(addons: const [fast]),
        type: 'movie',
        id: 'tt1',
        requested: AudioMode.legendado,
      ),
    );
    expect(took, lessThan(const Duration(milliseconds: 400)));
    expect(plan.sources.first.url, 'https://cdn.test/a');
  });

  test('lista guardada no aparelho começa antes da rede responder', () async {
    final disk = ResponseCache.memory()
      ..put(
        'https://slow.test/stream/movie/tt1.json',
        jsonEncode({
          'streams': [s('Guardada 1080p', 'https://cdn.test/cached', desc: '2 GB')],
        }),
      );
    final f = Fake(
      streams: {
        'slow.test': [s('Nova 1080p', 'https://cdn.test/fresh', desc: '2 GB')],
      },
      delays: {'slow.test': const Duration(seconds: 3)},
    );
    final (plan, took) = await timed(
      SourceRace(
        client: f.client(addons: const [slow], disk: disk),
        type: 'movie',
        id: 'tt1',
        requested: AudioMode.legendado,
      ),
    );
    expect(took, lessThan(const Duration(milliseconds: 400)));
    expect(plan.sources.first.url, 'https://cdn.test/cached');
  });

  test('resposta da rede é guardada no aparelho', () async {
    final disk = ResponseCache.memory();
    final f = Fake(
      streams: {
        'fast.test': [s('A 1080p', 'https://cdn.test/a')],
      },
    );
    await SourceRace(
      client: f.client(addons: const [fast], disk: disk),
      type: 'movie',
      id: 'tt1',
      requested: AudioMode.legendado,
    ).run();
    expect(disk.get('https://fast.test/stream/movie/tt1.json', const Duration(hours: 1)), isNotNull);
  });

  test('dublado: espera o addon dublado; sem dublagem, cai no legendado', () async {
    final f = Fake(
      streams: {
        'fast.test': [s('A 1080p', 'https://cdn.test/a', desc: '2 GB')],
        'dub.test': [],
      },
      delays: {'dub.test': const Duration(milliseconds: 300)},
    );
    final (plan, took) = await timed(
      SourceRace(
        client: f.client(addons: const [fast, dub]),
        type: 'movie',
        id: 'tt1',
        requested: AudioMode.dublado,
      ),
    );
    expect(took, greaterThanOrEqualTo(const Duration(milliseconds: 280)));
    expect(plan.dubbedUnavailable, isTrue);
    expect(plan.sources.first.url, 'https://cdn.test/a');
  });

  test('dublado: fonte dublada ganha assim que responde', () async {
    final f = Fake(
      streams: {
        'fast.test': [s('A 1080p', 'https://cdn.test/a', desc: '2 GB')],
        'dub.test': [s('D 720p', 'https://dub.test/d', desc: 'Português')],
      },
    );
    final (plan, _) = await timed(
      SourceRace(
        client: f.client(addons: const [fast, dub]),
        type: 'movie',
        id: 'tt1',
        requested: AudioMode.dublado,
      ),
    );
    expect(plan.effective, AudioMode.dublado);
    expect(plan.sources.first.url, 'https://dub.test/d');
  });

  test('legendas que chegam depois entram no plano', () async {
    final f = Fake(
      streams: {
        'fast.test': [s('A 1080p', 'https://cdn.test/a', desc: '2 GB')],
      },
      delays: {'subs.test': const Duration(milliseconds: 300)},
    );
    final plan = await SourceRace(
      client: f.client(addons: const [fast, subs]),
      type: 'movie',
      id: 'tt1',
      requested: AudioMode.legendado,
    ).run();
    expect(plan.subtitles, isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(plan.subtitles.single.isBrazilian, isTrue);
  });

  test('nenhum addon responde nada: plano vazio sem travar', () async {
    final f = Fake();
    final (plan, took) = await timed(
      SourceRace(
        client: f.client(addons: const [fast]),
        type: 'movie',
        id: 'tt1',
        requested: AudioMode.legendado,
      ),
    );
    expect(plan.isEmpty, isTrue);
    expect(took, lessThan(const Duration(milliseconds: 400)));
  });
}

void lateVerification() {
  test('decidido sem nenhuma confirmada: segue testando e marca as que respondem', () async {
    final f = Fake(
      streams: {
        'fast.test': [s('A 1080p', 'https://slowcdn.test/a', desc: '2 GB')],
      },
      delays: {'slowcdn.test': const Duration(milliseconds: 600)},
    );
    final plan = await SourceRace(
      client: f.client(addons: const [fast]),
      type: 'movie',
      id: 'tt1',
      requested: AudioMode.legendado,
      deadline: const Duration(milliseconds: 200),
    ).run();
    expect(plan.verified, isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(plan.verified, {'https://slowcdn.test/a'});
  });
}

void retryTests() {
  test('addon que responde 502 na primeira vez é consultado de novo', () async {
    var calls = 0;
    final client = AddonClient(
      addons: const [subs],
      client: MockClient((req) async {
        if (req.url.path.endsWith('manifest.json')) return http.Response('{}', 404);
        calls++;
        if (calls < 3) return http.Response('<html>502 Bad Gateway</html>', 502);
        return http.Response(
          jsonEncode({
            'subtitles': [
              {'url': 'https://subs.test/pt.vtt', 'lang': 'Portuguese (BR)', 'lang_code': 'pt-br'},
            ],
          }),
          200,
          headers: _json,
        );
      }),
    )..retryDelays = const [Duration(milliseconds: 10), Duration(milliseconds: 10), Duration(milliseconds: 10)];
    final list = await client.subtitles(subs, 'movie', 'tt1');
    expect(calls, 3);
    expect(list.single.isBrazilian, isTrue);
  });
}
