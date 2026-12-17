import 'package:flutter_test/flutter_test.dart';
import 'package:sabuflix/data/models.dart';
import 'package:sabuflix/data/recommend.dart';

MetaPreview m(String id, List<String> genres, {String year = '1979', String rating = '8.0', String type = 'movie'}) =>
    MetaPreview(id: id, type: type, name: id, genres: genres, releaseInfo: year, imdbRating: rating);

MetaDetail detail(MetaPreview p, {List<String> director = const [], List<String> cast = const [], String? country}) =>
    MetaDetail(preview: p, director: director, cast: cast, country: country);

final now = DateTime(2026, 12, 17);

void main() {
  group('sinais', () {
    test('pesos: terminou > assistiu parte > lista; não gostei é negativo; largou no começo pesa contra', () {
      final s = collectSignals(
        TasteInputs(
          history: [
            (meta: m('fim', ['Drama']), fraction: 1, finished: true, at: now, episode: false),
            (meta: m('meio', ['Drama']), fraction: 0.4, finished: false, at: now, episode: false),
            (
              meta: m('largou', ['Horror']),
              fraction: 0.05,
              finished: false,
              at: now.subtract(const Duration(days: 5)),
              episode: false,
            ),
          ],
          myList: [
            m('lista', ['Comedy']),
          ],
          ratings: [
            (meta: m('ruim', ['Horror']), value: -1, at: now),
          ],
        ),
        now: now,
      );
      double w(String id) => s.firstWhere((x) => x.meta.id == id).weight;
      expect(w('fim'), greaterThan(w('meio')));
      expect(w('meio'), greaterThan(w('lista')));
      expect(w('ruim'), lessThan(0));
      expect(w('largou'), lessThan(0));
    });

    test('série com vários episódios pesa mais; sinal antigo perde força (mas não some)', () {
      final eps = [
        for (var e = 1; e <= 6; e++)
          (meta: m('serie', ['Crime'], type: 'series'), fraction: 1.0, finished: true, at: now, episode: true),
      ];
      final s = collectSignals(
        TasteInputs(
          history: [
            ...eps,
            (meta: m('filme', ['Crime']), fraction: 1.0, finished: true, at: now, episode: false),
            (
              meta: m('velho', ['Crime']),
              fraction: 1.0,
              finished: true,
              at: now.subtract(const Duration(days: 365)),
              episode: false,
            ),
          ],
        ),
        now: now,
      );
      double w(String id) => s.firstWhere((x) => x.meta.id == id).weight;
      expect(w('serie'), greaterThan(w('filme')));
      expect(w('velho'), closeTo(3.0 * 0.35, 0.01));
    });
  });

  group('perfil de gosto', () {
    test('gêneros preferidos, semelhança e o que não recomendar', () {
      final taste = TasteProfile.from([
        TasteSignal(meta: m('a', ['Drama', 'Sci-Fi']), weight: 3, at: now),
        TasteSignal(meta: m('b', ['Sci-Fi']), weight: 2, at: now),
        TasteSignal(meta: m('c', ['Horror']), weight: -4, at: now),
      ]);
      expect(taste.topGenres(), ['Sci-Fi', 'Drama']);
      expect(taste.similarity(m('x', ['Sci-Fi'])), greaterThan(taste.similarity(m('y', ['Comedy']))));
      expect(taste.similarity(m('z', ['Horror'])), lessThan(0));
      expect(taste.seen, {'a', 'b', 'c'});
    });

    test('direção pesa: mesmo diretor sobe mesmo em outro gênero', () {
      final seed = m('stalker', ['Sci-Fi', 'Drama']);
      final taste = TasteProfile.from([
        TasteSignal(
          meta: seed,
          weight: 3,
          at: now,
          detail: detail(seed, director: ['Andrei Tarkovsky']),
        ),
      ]);
      final mirror = m('mirror', ['Biography']);
      final random = m('random', ['Biography']);
      expect(
        taste.similarity(mirror, detail(mirror, director: ['Andrei Tarkovsky'])),
        greaterThan(taste.similarity(random, detail(random, director: ['Outro'])) + 0.3),
      );
    });
  });

  test('variedade: não enfileira tudo do mesmo gênero', () {
    final scored = {
      for (var i = 0; i < 6; i++) m('drama$i', ['Drama']): 1.0 - i * 0.01,
      m('scifi', ['Sci-Fi']): 0.9,
      m('comedy', ['Comedy']): 0.85,
    };
    final out = diversify(scored, take: 5);
    expect(out.first.id, 'drama0');
    expect(out.take(4).map((x) => x.id), containsAll(['scifi', 'comedy']));
  });

  group('Recommender', () {
    final catalog = <String, List<MetaPreview>>{
      'movie/top/Sci-Fi': [
        m('visto', ['Sci-Fi']),
        m('scifi1', ['Sci-Fi']),
        m('scifi2', ['Sci-Fi'], rating: '6.0'),
      ],
      'movie/imdbRating/Sci-Fi': [
        m('classico', ['Sci-Fi'], rating: '8.6'),
      ],
      'movie/top/Drama': [
        m('drama1', ['Drama']),
      ],
      'movie/imdbRating/Drama': [
        m('mirror', ['Drama', 'Biography'], rating: '8.0'),
      ],
    };
    final details = {
      'mirror': ['Andrei Tarkovsky'],
      'visto': ['Andrei Tarkovsky'],
    };

    Recommender make({CollaborativeSource? cf}) => Recommender(
      catalog: (type, id, {genre}) async => catalog['$type/$id/$genre'] ?? const [],
      details: (type, id) async => MetaDetail(
        preview: (catalog.values.expand((e) => e).where((x) => x.id == id).firstOrNull) ?? m(id, const []),
        director: details[id] ?? const [],
      ),
      collaborative: cf,
    );

    test('"Para você": usa os gêneros preferidos, tira o já visto, colaborativo dá força', () async {
      final taste = TasteProfile.from([
        TasteSignal(meta: m('visto', ['Sci-Fi']), weight: 3, at: now),
        TasteSignal(meta: m('outro', ['Drama']), weight: 1, at: now),
      ]);
      final plain = await make().forYou(taste);
      expect(plain.map((x) => x.id), isNot(contains('visto')));
      expect(plain.map((x) => x.id), containsAll(['scifi1', 'classico', 'drama1']));
      expect(plain.indexWhere((x) => x.id == 'classico'), lessThan(plain.indexWhere((x) => x.id == 'scifi2')));

      final boosted = await make(
        cf: _FakeCf(
          forMeList: [
            (m('drama1', ['Drama']), 1.0),
          ],
        ),
      ).forYou(taste);
      expect(boosted.first.id, 'drama1');
    });

    test('"Porque você viu X": mesmo diretor sobe; "quem viu também viu" vem do colaborativo', () async {
      final seed = m('visto', ['Sci-Fi', 'Drama']);
      final (similar, also) = await make(
        cf: _FakeCf(
          also: [
            (m('fan1', ['Western']), 0.9),
            (m('visto', ['Sci-Fi']), 1),
          ],
        ),
      ).becauseYouWatched(seed);
      expect(similar.map((x) => x.id), isNot(contains('visto')));
      expect(similar.first.id, 'mirror'); // Tarkovsky, como o "visto"
      expect(also.map((x) => x.id), ['fan1']);
    });

    test('sem histórico não recomenda nada (a tela mostra os catálogos normais)', () async {
      expect(await make().forYou(TasteProfile.from(const [])), isEmpty);
    });

    test('semente: o último título curtido de verdade', () {
      final taste = TasteProfile.from([
        TasteSignal(meta: m('antigo', ['Drama']), weight: 3, at: now.subtract(const Duration(days: 3))),
        TasteSignal(meta: m('recente', ['Drama']), weight: 2.5, at: now),
        TasteSignal(meta: m('fraco', ['Drama']), weight: 0.3, at: now.add(const Duration(hours: 1))),
      ]);
      expect(Recommender.seedOf(taste)!.id, 'recente');
    });
  });
}

class _FakeCf implements CollaborativeSource {
  _FakeCf({this.also = const [], this.forMeList = const []});
  final List<(MetaPreview, double)> also;
  final List<(MetaPreview, double)> forMeList;
  @override
  Future<List<(MetaPreview, double)>> alsoWatched(String metaId) async => also;
  @override
  Future<List<(MetaPreview, double)>> forMe() async => forMeList;
}
