import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sabuflix/cast/devices.dart';
import 'package:sabuflix/cast/receiver.dart';
import 'package:sabuflix/cast/relay.dart';
import 'package:sabuflix/cast/session.dart';
import 'package:sabuflix/data/addons.dart';
import 'package:sabuflix/data/models.dart';
import 'package:sabuflix/data/playback.dart';
import 'package:sabuflix/data/streams.dart';
import 'package:sabuflix/data/subtitles.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _json = {'content-type': 'application/json; charset=utf-8'};
const orig = Addon(id: 'orig', role: AddonRole.original, manifestUrl: 'https://orig.test/manifest.json');
const subsAddon = Addon(id: 'subs', role: AddonRole.subtitles, manifestUrl: 'https://subs.test/manifest.json');

class FakeTv extends CastReceiver {
  FakeTv(
    this.device, {
    this.seekable = true,
    this.subs = true,
    this.reject = const {},
    this.rejectAll,
    this.formats = const {'mkv', 'mp4', 'm3u8'},
    this.live = false,
  });
  final Set<String> formats;
  final bool live;
  final textSwitches = <int?>[];
  @override
  bool get liveSubtitleSwitch => live;
  @override
  Future<void> setTextTrack(int? id) async => textSwitches.add(id);
  @override
  Future<String?> mimeFor(String container) async =>
      formats.contains(container) ? CastMedia.standardMime(container) : null;
  @override
  final CastDevice device;
  final bool seekable;
  final bool subs;
  final Set<String> reject; // URLs que a TV recusa
  final CastException? rejectAll;
  final loads = <CastMedia>[];
  final actions = <String>[];
  CastStatus next = const CastStatus(CastState.playing, position: Duration(minutes: 3), duration: Duration(hours: 2));

  @override
  bool get canSeek => seekable;
  @override
  bool get canSubtitle => subs;
  @override
  Future<void> load(CastMedia media) async {
    loads.add(media);
    if (rejectAll != null) throw rejectAll!;
    if (reject.any(media.url.contains)) throw CastException('não toca');
  }

  @override
  Future<void> play() async => actions.add('play');
  @override
  Future<void> pause() async => actions.add('pause');
  @override
  Future<void> seek(Duration position) async => actions.add('seek ${position.inSeconds}');
  @override
  Future<void> replay(Duration amount) async => actions.add('replay');
  @override
  Future<void> stop() async => actions.add('stop');
  @override
  Future<CastStatus> status() async => next;
  @override
  Future<void> close() async => actions.add('close');
}

Playback fakePlayback(List<Map<String, dynamic>> streams) => Playback(
  client: AddonClient(
    addons: const [orig, subsAddon],
    client: MockClient((req) async {
      if (req.url.path.endsWith('manifest.json')) return http.Response('{}', 404);
      if (req.url.host == 'subs.test' && req.url.path.contains('/subtitles/')) {
        return http.Response(
          jsonEncode({
            'subtitles': [
              {
                'url': 'https://subs.test/a.vtt',
                'lang': 'Portuguese (BR)',
                'lang_code': 'pt-br',
                'title': 'Filme.1080p.BluRay.x264',
              },
            ],
          }),
          200,
          headers: _json,
        );
      }
      if (req.url.path.contains('/stream/')) {
        return http.Response(jsonEncode({'streams': streams}), 200, headers: _json);
      }
      return http.Response('xx', 206, headers: {'content-type': 'video/mp4'}); // teste de link
    }),
  ),
);

CastDevice tv(CastKind kind) =>
    CastDevice(id: kind.name, name: 'TV ${kind.name}', kind: kind, host: '127.0.0.1', port: 1);

Future<void> settle(CastController c) async {
  for (var i = 0; i < 60 && (c.phase == CastPhase.connecting || c.phase == CastPhase.loading); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

void main() {
  const meta = MetaPreview(id: 'tt1', type: 'movie', name: 'Filme');
  late CastRelay relay;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    relay = CastRelay(bindAddress: InternetAddress.loopbackIPv4);
    SubtitleTexts.client = MockClient(
      (req) async => http.Response('WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nOi\n', 200),
    );
  });
  tearDown(() => relay.stop());

  test('Google TV: fonte sem cabeçalho vai direto, com legenda pela ponte; TV recusou → próxima', () async {
    final fake = FakeTv(tv(CastKind.chromecast), reject: {'cdn.test/a'});
    final c = CastController(
      receiverFactory: (_) => fake,
      relay: relay,
      playback: fakePlayback([
        {'name': 'A 1080p', 'description': 'Filme.1080p.BluRay.x264 MP4 2 GB', 'url': 'https://cdn.test/a.mp4'},
        {'name': 'B 1080p', 'description': 'Filme.1080p.WEB.x264 MP4 2 GB', 'url': 'https://cdn.test/b.mp4'},
      ]),
      pollEvery: const Duration(milliseconds: 30),
    );
    await c.start(tv(CastKind.chromecast), meta);
    await settle(c);
    expect(fake.loads.map((m) => m.url), ['https://cdn.test/a.mp4', 'https://cdn.test/b.mp4']);
    expect(c.relayed, isFalse);
    expect(fake.loads.last.vttUrl, startsWith('http://127.0.0.1:'));
    expect(fake.loads.last.container, 'mp4');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(c.phase, CastPhase.playing);
    expect(c.subtitle!.isBrazilian, isTrue);
    await c.togglePlay();
    expect(fake.actions.last, 'pause');
    await c.stop();
    expect(fake.actions, containsAll(['stop', 'close']));
    expect(c.active, isFalse);
  });

  test('DLNA: sempre pela ponte, com SRT; começa do ponto salvo', () async {
    final fake = FakeTv(tv(CastKind.dlna));
    final p = fakePlayback([
      {'name': 'A 1080p', 'description': 'Filme.1080p.BluRay.x264 2 GB', 'url': 'https://cdn.test/a.mkv'},
    ]);
    await p.load();
    p.saveProgress('tt1', const Duration(minutes: 20), const Duration(hours: 2));
    final c = CastController(
      receiverFactory: (_) => fake,
      relay: relay,
      playback: p,
      pollEvery: const Duration(milliseconds: 30),
    );
    await c.start(tv(CastKind.dlna), meta);
    await settle(c);
    final media = fake.loads.single;
    expect(c.relayed, isTrue);
    expect(media.url, contains('/v/'));
    expect(media.srtUrl, endsWith('.srt'));
    expect(media.start, const Duration(minutes: 20));
    await c.stop();
  });

  test('Roku: não começa do meio (não dá) e sem legenda; progresso da TV é salvo', () async {
    final fake = FakeTv(tv(CastKind.roku), seekable: false, subs: false);
    final p = fakePlayback([
      {'name': 'A 1080p', 'description': '2 GB', 'url': 'https://cdn.test/a.mkv'},
    ]);
    await p.load();
    p.saveProgress('tt1', const Duration(minutes: 20), const Duration(hours: 2));
    final c = CastController(
      receiverFactory: (_) => fake,
      relay: relay,
      playback: p,
      pollEvery: const Duration(milliseconds: 30),
    );
    await c.start(tv(CastKind.roku), meta);
    await settle(c);
    expect(fake.loads.single.start, Duration.zero);
    expect(fake.loads.single.vttUrl, isNull);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(p.progress('tt1')!.position, const Duration(minutes: 3));
    await c.stop();
  });

  test('Roku bloqueado: avisa na hora, sem tentar as outras fontes', () async {
    final fake = FakeTv(tv(CastKind.roku), rejectAll: CastException('Ative em Controle por aplicativos móveis.'));
    final c = CastController(
      receiverFactory: (_) => fake,
      relay: relay,
      playback: fakePlayback([
        {'name': 'A 1080p', 'url': 'https://cdn.test/a.mkv'},
        {'name': 'B 1080p', 'url': 'https://cdn.test/b.mkv'},
      ]),
    );
    await c.start(tv(CastKind.roku), meta);
    await settle(c);
    expect(c.phase, CastPhase.failed);
    expect(c.message, contains('Controle por aplicativos'));
    expect(fake.loads, hasLength(1));
    await c.stop();
  });

  test('TV aceita mas não começa a tocar: troca de fonte sozinha', () async {
    final fake = FakeTv(tv(CastKind.chromecast))..next = const CastStatus(CastState.loading);
    final c = CastController(
      receiverFactory: (_) => fake,
      relay: relay,
      playback: fakePlayback([
        {'name': 'A 1080p', 'url': 'https://cdn.test/a.mp4'},
        {'name': 'B 1080p', 'url': 'https://cdn.test/b.mp4'},
      ]),
      pollEvery: const Duration(milliseconds: 20),
      startTimeout: const Duration(milliseconds: 100),
    );
    await c.start(tv(CastKind.chromecast), meta);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(fake.loads.map((m) => m.url), containsAllInOrder(['https://cdn.test/a.mp4', 'https://cdn.test/b.mp4']));
    await c.stop();
  });

  test('TV recusou o arquivo e ficou parada: troca rápido e diz o que tentou', () async {
    final fake = FakeTv(tv(CastKind.dlna))..next = const CastStatus(CastState.idle);
    final c = CastController(
      receiverFactory: (_) => fake,
      relay: relay,
      playback: fakePlayback([
        {'name': 'A 1080p', 'description': '2 GB', 'url': 'https://cdn.test/a.mkv'},
        {'name': 'B 720p', 'description': 'MP4 1 GB', 'url': 'https://cdn.test/b.mp4'},
      ]),
      pollEvery: const Duration(milliseconds: 20),
      idleTimeout: const Duration(milliseconds: 60),
      startTimeout: const Duration(seconds: 30),
    );
    await c.start(tv(CastKind.dlna), meta);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(fake.loads, hasLength(2));
    expect(c.phase, CastPhase.failed);
    expect(c.message, contains('2 versões tentadas'));
    expect(c.message, contains('1080p MKV'));
    await c.stop();
  });

  test('TV que não toca MKV: pula direto para a versão MP4, sem tentar mandar', () async {
    final fake = FakeTv(tv(CastKind.dlna), formats: {'mp4'});
    final c = CastController(
      receiverFactory: (_) => fake,
      relay: relay,
      playback: fakePlayback([
        {'name': 'A 1080p', 'description': '2 GB', 'url': 'https://cdn.test/a.mkv'},
        {'name': 'B 720p', 'description': 'MP4 1 GB', 'url': 'https://cdn.test/b.mp4'},
      ]),
      pollEvery: const Duration(milliseconds: 30),
    );
    await c.start(tv(CastKind.dlna), meta);
    await settle(c);
    expect(fake.loads, hasLength(1));
    expect(fake.loads.single.container, 'mp4');
    expect(fake.loads.single.mime, 'video/mp4');
    await c.stop();
  });

  group('trocar na TV', () {
    Playback twoSubs(List<Map<String, dynamic>> streams) => Playback(
      client: AddonClient(
        addons: const [orig, subsAddon],
        client: MockClient((req) async {
          if (req.url.path.endsWith('manifest.json')) return http.Response('{}', 404);
          if (req.url.host == 'subs.test' && req.url.path.contains('/subtitles/')) {
            return http.Response(
              jsonEncode({
                'subtitles': [
                  {
                    'url': 'https://subs.test/a.vtt',
                    'lang_code': 'pt-br',
                    'lang': 'Portuguese (BR)',
                    'title': 'Filme.1080p.BluRay.x264',
                  },
                  {
                    'url': 'https://subs.test/b.vtt',
                    'lang_code': 'pt-br',
                    'lang': 'Portuguese (BR)',
                    'title': 'Filme.720p.WEB',
                  },
                  {'url': 'https://subs.test/c.vtt', 'lang': 'eng', 'title': 'Filme.1080p.BluRay.x264'},
                ],
              }),
              200,
              headers: _json,
            );
          }
          if (req.url.path.contains('/stream/')) {
            return http.Response(jsonEncode({'streams': streams}), 200, headers: _json);
          }
          return http.Response('xx', 206, headers: {'content-type': 'video/mp4'});
        }),
      ),
    );
    final two = [
      {'name': 'A 1080p', 'description': 'Filme.1080p.BluRay.x264 MP4 2 GB', 'url': 'https://cdn.test/a.mp4'},
      {'name': 'B 720p', 'description': 'MP4 1 GB', 'url': 'https://cdn.test/b.mp4'},
    ];

    test('Google TV: todas as legendas vão na carga; trocar é na hora, sem recarregar', () async {
      final fake = FakeTv(tv(CastKind.chromecast), live: true);
      final c = CastController(
        receiverFactory: (_) => fake,
        relay: relay,
        playback: twoSubs(two),
        pollEvery: const Duration(milliseconds: 30),
      );
      await c.start(tv(CastKind.chromecast), meta);
      await settle(c);
      final load = fake.loads.single;
      expect(load.textTracks.map((t) => t.name), ['Português (Brasil)', 'Português (Brasil)', 'English']);
      expect(load.activeTextTrack, 1);
      expect(c.subtitle!.url, 'https://subs.test/a.vtt'); // a do mesmo lançamento
      expect(c.subtitleChoices, hasLength(3));

      await c.selectSubtitle(c.subtitleChoices[2]);
      expect(fake.textSwitches, [3]);
      await c.selectSubtitle(null);
      expect(fake.textSwitches, [3, null]);
      expect(fake.loads, hasLength(1)); // nada recarregou
      await c.stop();
    });

    test('LG/Samsung: trocar legenda reenvia do mesmo ponto; trocar versão também', () async {
      final fake = FakeTv(tv(CastKind.dlna))
        ..next = const CastStatus(CastState.playing, position: Duration(minutes: 7), duration: Duration(hours: 2));
      final c = CastController(
        receiverFactory: (_) => fake,
        relay: relay,
        playback: twoSubs(two),
        pollEvery: const Duration(milliseconds: 30),
      );
      await c.start(tv(CastKind.dlna), meta);
      await settle(c);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(fake.loads.single.srtUrl, isNotNull);

      await c.selectSubtitle(c.subtitleChoices.last); // inglês
      await settle(c);
      expect(fake.loads, hasLength(2));
      expect(fake.loads.last.start, const Duration(minutes: 7));
      expect(c.subtitle!.lang, 'eng');

      c.selectVersion(1);
      await settle(c);
      expect(fake.loads.last.url, isNot(fake.loads.first.url));
      expect(fake.loads.last.start, const Duration(minutes: 7));
      expect(c.currentVersion, 1);
      await c.stop();
    });
  });

  test('Roku só com MKV: avisa na hora (sem tentativas) e indica o Web Video Caster', () async {
    final fake = FakeTv(tv(CastKind.roku), seekable: false, subs: false, formats: {'mp4', 'm3u8'});
    final roku = CastDevice(
      id: 'r',
      name: 'Home TV',
      kind: CastKind.roku,
      host: '127.0.0.1',
      port: 1,
      manufacturer: 'Roku',
    );
    final c = CastController(
      receiverFactory: (_) => fake,
      relay: relay,
      playback: fakePlayback([
        {'name': 'A 1080p', 'description': '6 GB', 'url': 'https://cdn.test/a.mkv'},
        {'name': 'B 1080p', 'description': '14 GB', 'url': 'https://cdn.test/b.mkv'},
      ]),
    );
    final sw = Stopwatch()..start();
    await c.start(roku, meta);
    await settle(c);
    expect(sw.elapsed, lessThan(const Duration(seconds: 2)));
    expect(fake.loads, isEmpty);
    expect(c.phase, CastPhase.failed);
    expect(c.message, contains('Este Roku não toca o formato deste título (MKV)'));
    expect(c.message, contains('Web Video Caster'));
    await c.stop();
  });

  test('Roku: vai direto na versão MP4, mesmo com MKVs melhores na lista', () async {
    final fake = FakeTv(tv(CastKind.roku), seekable: false, subs: false, formats: {'mp4', 'm3u8'});
    final c = CastController(
      receiverFactory: (_) => fake,
      relay: relay,
      playback: fakePlayback([
        {'name': 'A 1080p', 'description': '6 GB', 'url': 'https://cdn.test/a.mkv'},
        {'name': 'B 720p', 'description': 'MP4 Original Audio 1 GB', 'url': 'https://cdn.test/b.mp4'},
      ]),
      pollEvery: const Duration(milliseconds: 30),
    );
    await c.start(tv(CastKind.roku), meta);
    await settle(c);
    expect(fake.loads.single.url, 'https://cdn.test/b.mp4');
    await c.stop();
  });

  test('DLNA nunca recebe HLS', () {
    final hls = StreamSource.fromJson(
      {'name': 'X 1080p', 'description': 'HLS', 'url': 'https://a.test/x.m3u8'},
      addonId: 'x',
      dubbed: false,
    )!;
    final mkv = StreamSource.fromJson({'name': 'X 480p', 'url': 'https://a.test/y.mkv'}, addonId: 'x', dubbed: false)!;
    expect(rankSources([hls, mkv], AudioMode.legendado, tv: TvTarget.dlna).first, mkv);
  });

  group('escolha de fonte para a TV', () {
    StreamSource s(String desc, {String url = 'https://a.test/x.mkv', Map<String, String> headers = const {}}) =>
        StreamSource.fromJson(
          {
            'name': 'X 1080p',
            'description': desc,
            'url': url,
            'behaviorHints': {
              'proxyHeaders': {'request': headers},
            },
          },
          addonId: 'x',
          dubbed: false,
        )!;

    test('legendado na TV evita arquivo com hindi + original (a TV tocaria o hindi)', () {
      final dual = s('Hindi + English 2 GB');
      final single = s('Original Audio 2 GB', url: 'https://a.test/y.mp4');
      // No celular o app escolhe a faixa; na TV, não: o arquivo com hindi perde pontos.
      expect(dual.tvAdjustment(TvTarget.roku, AudioMode.legendado), lessThanOrEqualTo(-45));
      expect(single.tvAdjustment(TvTarget.roku, AudioMode.legendado), 0);
      expect(rankSources([dual, single], AudioMode.legendado, tv: TvTarget.roku).first, single);
    });

    test('Google TV prefere MP4/HLS H.264; DLNA evita HLS', () {
      final mkvHevc = s('x265 10bit 2 GB');
      final mp4 = s('MP4 x264 2 GB', url: 'https://a.test/y.mp4');
      final hls = s('HLS 1080p', url: 'https://a.test/z.m3u8');
      expect(rankSources([mkvHevc, mp4], AudioMode.legendado, tv: TvTarget.googleCast).first, mp4);
      expect(rankSources([hls, mkvHevc], AudioMode.legendado, tv: TvTarget.dlna).first, mkvHevc);
      expect(s('DTS-HD 2 GB').tvAdjustment(TvTarget.dlna, AudioMode.legendado), lessThan(0));
    });
  });
}
