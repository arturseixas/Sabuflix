import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sabuflix/data/cinemeta.dart';
import 'package:sabuflix/data/models.dart';

String fixture(String name) => File('test/fixtures/$name').readAsStringSync();

void main() {
  late List<Uri> requested;

  Cinemeta client({int status = 200}) {
    requested = [];
    return Cinemeta(
      client: MockClient((req) async {
        requested.add(req.url);
        if (status != 200) return http.Response('nope', status);
        final path = req.url.path;
        if (path == '/manifest.json') return http.Response(fixture('manifest.json'), 200);
        if (path.startsWith('/catalog/movie/top')) return http.Response(fixture('catalog_movie_top.json'), 200);
        if (path == '/meta/series/tt0903747.json') return http.Response(fixture('meta_series.json'), 200);
        return http.Response('{}', 404);
      }),
    );
  }

  test('lê o manifesto e os catálogos', () async {
    final m = await client().loadManifest();
    expect(m.name, 'Cinemeta');
    expect(m.catalog('movie', 'top')!.genres, ['Action', 'Drama', 'Sci-Fi']);
    expect(m.catalog('movie', 'top')!.searchable, isTrue);
    expect(m.catalog('movie', 'year')!.genreRequired, isTrue);
    expect(m.catalog('movie', 'imdbRating')!.label, 'Aclamados');
    expect(m.ofType('series'), hasLength(1));
  });

  test('cai no manifesto embutido quando a rede falha', () async {
    final m = await client(status: 500).loadManifest();
    expect(m.catalog('movie', 'top'), isNotNull);
  });

  test('monta a URL do catálogo com extras e descarta itens sem id', () async {
    final c = client();
    final items = await c.catalog('movie', 'top', genre: 'Sci-Fi', skip: 100);
    expect(requested.single.toString(), 'https://v3-cinemeta.strem.io/catalog/movie/top/genre=Sci-Fi&skip=100.json');
    expect(items, hasLength(2));
    final stalker = items.first;
    expect(stalker.name, 'Stalker');
    expect(stalker.rating, 8.0);
    expect(stalker.posterUrl, contains('/poster/medium/'));
    expect(items[1].rating, 7.9);
    expect(items[1].posterUrl, 'https://images.metahub.space/poster/medium/tt0060827/img');
  });

  test('busca usa o extra search codificado', () async {
    final c = client();
    await c.search('movie', 'paris, texas');
    expect(requested.single.path, '/catalog/movie/top/search=paris%2C%20texas.json');
  });

  test('lê detalhes de série com episódios, trailers e créditos', () async {
    final d = await client().meta('series', 'tt0903747');
    expect(d.preview.name, 'Breaking Bad');
    expect(d.preview.yearLabel, '2008–2013');
    expect(d.preview.genres, ['Drama']);
    expect(d.cast, ['Bryan Cranston']);
    expect(d.writer, ['Vince Gilligan']);
    expect(d.trailers.map((t) => t.youtubeId), ['HhesaQXLuRY', 'abc123']);
    expect(d.seasons, [1, 2, 0]);
    expect(d.episodes.first.title, 'Pilot');
    expect(d.episodes[1].number, 2);
    expect(d.episodes.firstWhere((e) => e.season == 2).released!.year, 2009);
  });

  test('erro HTTP vira mensagem amigável e não fica em cache', () async {
    final c = client(status: 503);
    await expectLater(c.catalog('movie', 'top'), throwsA(isA<CinemetaException>()));
    await expectLater(c.catalog('movie', 'top'), throwsA(isA<CinemetaException>()));
    expect(requested, hasLength(2));
  });

  test('MetaPreview sobrevive a ida e volta em JSON (Minha Lista)', () {
    const m = MetaPreview(id: 'tt1', type: 'movie', name: 'X', genres: ['Drama'], imdbRating: '7.1');
    final back = MetaPreview.fromJson(m.toJson());
    expect(back, m);
    expect(back.genres, ['Drama']);
    expect(back.rating, 7.1);
  });
}
