import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sabuflix/data/addons.dart';
import 'package:sabuflix/data/streams.dart';

StreamSource s(Map<String, dynamic> j, {String addon = 'x'}) =>
    StreamSource.fromJson(j, addonId: addon, dubbed: false)!;

void main() {
  test('Archive.org: trailer, comercial e cena cortada não passam por filme', () {
    expect(
      s({'url': 'https://archive.org/download/a', 'title': 'Pulp Fiction (1994) Academy Award Nominations TV Spot'})
          .looksLikeExtra,
      isTrue,
    );
    expect(
      s({'url': 'https://archive.org/download/b', 'title': 'Wizard of Oz Instrumental or Deleted Songs Pal'})
          .looksLikeExtra,
      isTrue,
    );
    expect(s({'url': 'https://archive.org/download/c', 'title': 'Nosferatu (1922)'}).looksLikeExtra, isFalse);
    expect(s({'url': 'https://archive.org/download/d', 'title': 'Metropolis 1927 restored'}).looksLikeExtra, isFalse);
  });

  test('PlavioHD: cabeçalhos, idioma e resolução fora do padrão', () {
    final cinejoy = s({
      'url': 'https://fast.ferb.st/8591652.txt',
      'name': 'Pulp Fiction 1994 Cinejoy 1080p',
      'title': 'Pulp Fiction 1994 Cinejoy Lisbon 1632p\nEnglish',
      'behaviorHints': {
        'notWebReady': false,
        'filename': 'Pulp Fiction 1994 Cinejoy Lisbon 1632p',
        'proxyHeaders': {
          'request': {'Referer': 'https://cinejoy.pk/', 'Origin': 'https://cinejoy.pk'},
        },
      },
    }, addon: 'plavio');
    expect(cinejoy.headers['Referer'], 'https://cinejoy.pk/');
    expect(cinejoy.height, 1080); // o nome diz 1080p (vem antes)
    expect(cinejoy.audioLanguages, {'en'});
    expect(s({'url': 'https://a.test/x', 'name': 'Filme Lisbon 1632p'}).height, 2160);
    expect(s({'url': 'https://a.test/x', 'name': 'Filme 1994'}).height, isNull); // ano não é resolução

    final hindi = s({
      'url': 'https://img1.hscow.com/hls_mps',
      'name': 'BB 720p',
      'title': 'Breaking Bad (2008) S01E01\n720p · Hindi',
    });
    expect(hindi.indianDubOnly, isTrue);
    expect(s({'url': 'https://proxy.yenime.net/manifest.mpd'}).isDash, isTrue);
  });

  test('teste de link lê os primeiros bytes: HLS disfarçado de .txt e página no lugar do vídeo', () async {
    final client = AddonClient(
      addons: const [],
      client: MockClient((req) async {
        expect(req.headers['Range'], 'bytes=0-15');
        return switch (req.url.path) {
          '/8591652.txt' => http.Response('#EXTM3U\n#EXT-X-VERSION:3\n', 200, headers: {'content-type': 'text/plain'}),
          '/pagina' => http.Response(
            '<!DOCTYPE html><html>',
            200,
            headers: {'content-type': 'application/octet-stream'},
          ),
          _ => http.Response(
            '\x1aE\xdf\xa3',
            206,
            headers: {'content-type': 'video/x-matroska', 'content-range': 'bytes 0-15/5000'},
          ),
        };
      }),
    );
    final txt = await client.inspect(s({'url': 'https://fast.ferb.st/8591652.txt'}));
    expect(txt.ok, isTrue);
    expect(txt.hls, isTrue);
    expect(txt.sizeBytes, isNull);
    expect((await client.inspect(s({'url': 'https://a.test/pagina'}))).ok, isFalse);
    final mkv = await client.inspect(s({'url': 'https://a.test/f.mkv'}));
    expect(mkv.ok && !mkv.hls, isTrue);
    expect(mkv.sizeBytes, 5000);
  });

  test('Legendado não escolhe dublagem em português de addon de áudio original', () {
    final ptDub = s({
      'url': 'https://a.test/1',
      'name': 'X 1080p',
      'description': '1080p • MP4 • Portuguese dub audio',
    });
    final original = s({'url': 'https://a.test/2', 'name': 'X 720p', 'description': '720p • MP4 • Original Audio'});
    final dual = s({'url': 'https://a.test/3', 'name': 'X 1080p', 'description': 'Dual Áudio Português + English'});
    expect(ptDub.portugueseOnly, isTrue);
    expect(dual.portugueseOnly, isFalse);
    expect(rankSources([ptDub, original], AudioMode.legendado).first, original);
    expect(rankSources([ptDub, original], AudioMode.dublado).first, ptDub);
    expect(ptDub.suitsSubbed(), isFalse);
    expect(dual.suitsSubbed(), isTrue);
  });

  test('os novos addons estão na lista', () {
    final ids = Addon.defaults.map((a) => a.id).toSet();
    expect(ids, containsAll(['plavio', 'nuvibox', 'archive', 'plavio-subs']));
    expect(Addon.defaults.firstWhere((a) => a.id == 'nuvibox').baseUrl, endsWith('sort=bitrate_desc'));
  });
}
