import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../lib/data/addons.dart';
import '../lib/data/cinemeta.dart';

Future<void> main() async {
  final requests = <String>[];
  final mock = MockClient((request) async {
    final path = request.url.pathSegments.join('/');
    if (request.url.host == 'v3-cinemeta.strem.io') {
      return http.Response('{"meta":{"id":"tt123","name":"Naruto","genres":["Animation"]}}', 200);
    }
    if (path.endsWith('manifest.json')) {
      final prefix = request.url.host == 'animesfhd.org' ? 'afhd:' : 'tt';
      return http.Response('{"resources":["stream"],"types":["series"],"idPrefixes":["$prefix"]}', 200);
    }
    if (path == 'stremio/catalog/series/afhd-populares/search=Naruto.json') {
      return http.Response('{"metas":[{"type":"series","name":"Naruto","id":"afhd:1"},'
          '{"type":"series","name":"Naruto (Dublado)","id":"afhd:2"}]}', 200);
    }
    if (path == 'stremio/meta/series/afhd:1.json') {
      return http.Response('{"meta":{"videos":[{"season":1,"episode":3,"id":"afhd:1:654"}]}}', 200);
    }
    if (path == 'stremio/meta/series/afhd:2.json') {
      return http.Response('{"meta":{"videos":[{"season":1,"episode":3,"id":"afhd:2:987"}]}}', 200);
    }
    requests.add(path);
    return http.Response('{"streams":[{"url":"https://example.org/video.mp4"}]}', 200);
  });
  final client = AddonClient(client: mock, catalog: Cinemeta(client: mock));
  for (final id in ['showbox', 'omnistream', 'animesfhd', 'animesfhd-sub']) {
    final addon = Addon.defaults.singleWhere((a) => a.id == id);
    await client.manifest(addon);
    final sources = await client.streams(addon, 'series', 'tt123:1:3');
    final anime = id.startsWith('animesfhd');
    final dubbed = id == 'animesfhd';
    final ref = dubbed ? '2:987' : '1:654';
    final expected = anime ? 'stremio/stream/series/afhd:$ref.json' : 'stream/series/tt123:1:3.json';
    if (requests.removeLast() != expected || sources.single.fromDubbedAddon != dubbed) {
      throw StateError('Falha na seleção de áudio ou episódio de $id');
    }
    if (anime && (await client.streams(addon, 'series', 'tt123:2:3')).isNotEmpty) {
      throw StateError('Temporada incorreta');
    }
    print('$id OK');
  }
}
