import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sabuflix/data/addons.dart';
import 'package:sabuflix/data/downloads.dart';
import 'package:sabuflix/data/models.dart';
import 'package:sabuflix/data/playback.dart';
import 'package:sabuflix/data/streams.dart';

const _original = Addon(id: 'hdhub', role: AddonRole.original, manifestUrl: 'https://orig.test/manifest.json');
const _dubbed = Addon(id: 'frost', role: AddonRole.dubbed, manifestUrl: 'https://dub.test/manifest.json');

const gb = 1 << 30;
const _json = {'content-type': 'application/json; charset=utf-8'};

Map<String, dynamic> stream(String url, String name, {int? size, String desc = ''}) => {
  'name': name,
  'description': desc,
  'url': url,
  if (size != null) 'behaviorHints': {'videoSize': size},
};

/// Servidor de mentira: addons + links de vídeo com tamanho real no Content-Range.
Playback fakePlayback({
  required List<Map<String, dynamic>> original,
  List<Map<String, dynamic>> dubbed = const [],
  Map<String, Future<void>> waits = const {},
}) {
  final files = <String, int>{
    'https://cdn.test/a.mkv': 4 * gb, // addon diz 4 GB
    'https://cdn.test/b.mkv': (1.5 * gb).round(),
    'https://cdn.test/c.mkv': 900 << 20,
    'https://mirror.test/c.mkv': 900 << 20, // mesmo arquivo em outro site
    'https://cdn.test/real-size.mkv': 2 * gb, // addon não diz o tamanho
    'https://dub.test/d1': (1.2 * gb).round(),
    'https://dub.test/d2': 700 << 20,
  };
  final client = MockClient((req) async {
    final url = req.url.toString();
    if (url.endsWith('manifest.json')) return http.Response('{}', 404); // sem manifesto: pergunta mesmo assim
    if (url.startsWith('https://orig.test/stream/')) {
      return http.Response(jsonEncode({'streams': original}), 200, headers: _json);
    }
    if (url.startsWith('https://dub.test/stream/')) {
      return http.Response(jsonEncode({'streams': dubbed}), 200, headers: _json);
    }
    if (url == 'https://cdn.test/expired.mkv') return http.Response('<Error/>', 403);
    if (url == 'https://cdn.test/page') return http.Response('<html>', 200, headers: {'content-type': 'text/html'});
    if (waits[url] case final wait?) await wait;
    final size = files[url];
    if (size != null) {
      return http.Response(
        'xx',
        206,
        headers: {'content-type': 'video/x-matroska', 'content-range': 'bytes 0-1/$size'},
      );
    }
    return http.Response('nope', 404);
  });
  return Playback(
    client: AddonClient(client: client, addons: const [_original, _dubbed]),
  );
}

void main() {
  test('downloads: do menor para o maior, sem links mortos, páginas, HLS ou repetidos', () async {
    final p = fakePlayback(
      original: [
        stream('https://cdn.test/a.mkv', 'HdHub 1080p', size: 4 * gb),
        stream('https://cdn.test/expired.mkv', 'HdHub 720p', size: 500 << 20),
        stream('https://cdn.test/b.mkv', 'HdHub 720p', desc: '[1.5GB]'),
        stream('https://cdn.test/page', 'HdHub 480p', size: 100 << 20),
        stream('https://cdn.test/v.m3u8', 'HdHub 1080p HLS'),
        stream('https://cdn.test/c.mkv', 'HdHub 720p', desc: '900MB'),
        stream('https://mirror.test/c.mkv', 'HdHub 720p', desc: '900MB'),
        stream('https://cdn.test/real-size.mkv', 'HdHub 1080p'),
      ],
    );
    final (list, dubbedMissing) = await downloadOptions(p, 'movie', 'tt1', AudioMode.legendado);
    expect(dubbedMissing, isFalse);
    expect(list.map((o) => o.source.url), [
      'https://cdn.test/c.mkv',
      'https://cdn.test/b.mkv',
      'https://cdn.test/real-size.mkv',
      'https://cdn.test/a.mkv',
    ]);
    expect(list.map((o) => o.sizeLabel), ['900 MB', '1,5 GB', '2,0 GB', '4,0 GB']);
  });

  test('exibe a versão confirmada enquanto outra ainda está sendo verificada', () async {
    const fast = 'https://cdn.test/a.mkv';
    const slow = 'https://cdn.test/c.mkv';
    final pending = Completer<void>();
    addTearDown(() {
      if (!pending.isCompleted) pending.complete();
    });
    final first = Completer<List<DownloadOption>>();
    final playback = fakePlayback(
      original: [stream(fast, 'HdHub 1080p'), stream(slow, 'HdHub 720p')],
      waits: {slow: pending.future},
    );
    final options = downloadOptions(playback, 'movie', 'tt1', AudioMode.legendado, onOptions: (list, _) {
      if (!first.isCompleted) first.complete(list);
    });
    expect((await first.future).map((o) => o.source.url), [fast]);
    pending.complete();
    expect((await options).$1.map((o) => o.source.url), [slow, fast]);
  });

  test('downloads dublados: só as versões dubladas, da menor para a maior', () async {
    final p = fakePlayback(
      original: [stream('https://cdn.test/c.mkv', 'HdHub 720p')],
      dubbed: [
        stream('https://dub.test/d1', 'FrostStream 1080p', desc: '🌎 Português'),
        stream('https://dub.test/d2', 'FrostStream 720p', desc: '🌎 Português'),
      ],
    );
    final (list, dubbedMissing) = await downloadOptions(p, 'movie', 'tt1', AudioMode.dublado);
    expect(dubbedMissing, isFalse);
    expect(list.map((o) => o.source.url), ['https://dub.test/d2', 'https://dub.test/d1']);
    expect(list.first.source.audioLabel, 'Dublado');
  });

  test('dublado sem dublagem oferece as legendadas e avisa', () async {
    final p = fakePlayback(original: [stream('https://cdn.test/c.mkv', 'HdHub 720p')]);
    final (list, dubbedMissing) = await downloadOptions(p, 'movie', 'tt1', AudioMode.dublado);
    expect(dubbedMissing, isTrue);
    expect(list.single.source.url, 'https://cdn.test/c.mkv');
  });

  test('item de download sobrevive a salvar e abrir o app de novo', () {
    final item = DownloadItem(
      taskId: 'sx1',
      videoId: 'tt0903747:1:2',
      meta: const MetaPreview(id: 'tt0903747', type: 'series', name: 'Breaking Bad'),
      mode: AudioMode.dublado,
      url: 'https://dub.test/d1',
      headers: const {'Referer': 'https://x.test/'},
      fileName: 'sx1.mkv',
      quality: '720p',
      audioLabel: 'Dublado',
      created: DateTime(2026, 12, 16),
      season: 1,
      episode: 2,
      episodeTitle: 'Cat’s in the Bag...',
      sizeBytes: 700 << 20,
      subtitleFile: 'sx1.pob.srt',
      state: DownloadState.done,
      progress: 1,
    );
    final back = DownloadItem.fromJson(jsonDecode(jsonEncode(item.toJson())))!;
    expect(back.title, 'Breaking Bad · T1:E2');
    expect(back.asEpisode!.id, 'tt0903747:1:2');
    expect(back.mode, AudioMode.dublado);
    expect(back.headers['Referer'], 'https://x.test/');
    expect(back.isDone, isTrue);
    expect(formatBytes(back.sizeBytes), '700 MB');
    expect(DownloadItem.fromJson({'taskId': 1}), isNull);
  });

  test('LinkCheck lê o tamanho do Content-Range e marca HLS', () async {
    final c = AddonClient(
      client: MockClient((req) async {
        if (req.url.path.endsWith('.m3u8')) {
          return http.Response('#EXTM3U', 200, headers: {'content-type': 'application/vnd.apple.mpegurl'});
        }
        return http.Response('xx', 206, headers: {'content-range': 'bytes 0-15/123456789'});
      }),
      addons: const [],
    );
    StreamSource s(String url) => StreamSource.fromJson({'url': url}, addonId: 'x', dubbed: false)!;
    final file = await c.inspect(s('https://a.test/f.mkv'));
    expect(file.ok, isTrue);
    expect(file.sizeBytes, 123456789);
    expect(file.acceptsRanges, isTrue);
    expect(file.hls, isFalse);
    final hls = await c.inspect(s('https://a.test/p.m3u8'));
    expect(hls.ok && hls.hls, isTrue);
  });
}
