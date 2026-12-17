import 'dart:async';
import 'dart:math';

import 'models.dart';

// ============================================================================
// Recomendação do Sabuflix: híbrida.
//
//  1. Sinais de gosto (o que a pessoa fez) viram pesos por título:
//       terminou 3 · assistiu 20%+ 2 · começou 0,6 · largou no começo -0,5
//       gostei 3,5 · não é pra mim -4 · Minha Lista 1,5 · baixou 2 · abriu a página 0,3
//     Séries com vários episódios vistos pesam mais. Sinais antigos perdem
//     força (meia-vida de 90 dias, nunca abaixo de 35%).
//  2. Cada título vira um vetor de características: gêneros, década, tipo e,
//     quando há detalhes, direção, elenco e país. O perfil de gosto é a soma
//     ponderada desses vetores (normalizada).
//  3. Candidatos: catálogos dos gêneros preferidos, títulos parecidos com o
//     último que a pessoa curtiu e, da nuvem, a filtragem colaborativa ("quem
//     tem gosto parecido curtiu").
//  4. Nota = semelhança com o gosto (cosseno) + qualidade (nota IMDb) + força
//     colaborativa. Fora: o que já viu, está vendo, não gostou ou já está na lista.
//  5. Variedade (MMR): cada próximo título da fileira perde pontos se for
//     parecido demais com os que já entraram.
// ============================================================================

/// O que a pessoa fez com um título (já somado por título).
class TasteSignal {
  const TasteSignal({required this.meta, required this.weight, required this.at, this.detail});
  final MetaPreview meta;
  final double weight;
  final DateTime at;
  final MetaDetail? detail;

  TasteSignal withDetail(MetaDetail d) => TasteSignal(meta: meta, weight: weight, at: at, detail: d);
}

/// Entradas brutas, de onde saem os sinais.
class TasteInputs {
  const TasteInputs({
    this.history = const [],
    this.myList = const [],
    this.ratings = const [],
    this.recent = const [],
    this.downloads = const [],
  });

  /// (título, fração vista 0–1, terminou, quando, é episódio)
  final List<({MetaPreview meta, double fraction, bool finished, DateTime at, bool episode})> history;
  final List<MetaPreview> myList;

  /// (título, 1 ou -1, quando)
  final List<({MetaPreview meta, int value, DateTime at})> ratings;
  final List<MetaPreview> recent;
  final List<MetaPreview> downloads;
}

/// Junta tudo em um sinal por título.
List<TasteSignal> collectSignals(TasteInputs i, {DateTime? now}) {
  final clock = now ?? DateTime.now();
  final weights = <String, double>{};
  final metas = <String, MetaPreview>{};
  final when = <String, DateTime>{};
  final episodes = <String, int>{};

  void add(MetaPreview m, double w, DateTime at) {
    if (m.id.isEmpty) return;
    metas.putIfAbsent(m.id, () => m);
    weights[m.id] = (weights[m.id] ?? 0) + w;
    final prev = when[m.id];
    if (prev == null || at.isAfter(prev)) when[m.id] = at;
  }

  // Histórico: o melhor episódio vale; cada episódio a mais soma um pouco.
  final bestWatch = <String, double>{};
  for (final h in i.history) {
    final days = clock.difference(h.at).inHours / 24;
    final w = h.finished
        ? 3.0
        : h.fraction >= 0.2
        ? 2.0
        : (h.fraction < 0.1 && days > 2)
        ? -0.5
        : 0.6;
    metas.putIfAbsent(h.meta.id, () => h.meta);
    final prev = when[h.meta.id];
    if (prev == null || h.at.isAfter(prev)) when[h.meta.id] = h.at;
    bestWatch[h.meta.id] = max(bestWatch[h.meta.id] ?? -1, w);
    if (h.episode && w > 0) episodes[h.meta.id] = (episodes[h.meta.id] ?? 0) + 1;
  }
  bestWatch.forEach((id, w) {
    final extra = min(0.3 * max((episodes[id] ?? 1) - 1, 0), 1.5);
    weights[id] = (weights[id] ?? 0) + w + extra;
  });

  for (final m in i.myList) {
    add(m, 1.5, when[m.id] ?? clock);
  }
  for (final r in i.ratings) {
    add(r.meta, r.value > 0 ? 3.5 : -4.0, r.at);
  }
  for (final m in i.downloads) {
    add(m, 2.0, when[m.id] ?? clock);
  }
  for (final m in i.recent.take(30)) {
    add(m, 0.3, when[m.id] ?? clock);
  }

  final out = <TasteSignal>[];
  weights.forEach((id, w) {
    final at = when[id] ?? clock;
    final days = clock.difference(at).inHours / 24;
    final decay = max(pow(0.5, days / 90).toDouble(), 0.35);
    out.add(TasteSignal(meta: metas[id]!, weight: w * decay, at: at));
  });
  out.sort((a, b) => b.weight.abs().compareTo(a.weight.abs()));
  return out;
}

/// Características de um título, com peso. Com [detail], entram direção, elenco e país.
Map<String, double> featuresOf(MetaPreview m, [MetaDetail? detail]) {
  final f = <String, double>{};
  final genres = (detail?.preview.genres.isNotEmpty == true ? detail!.preview.genres : m.genres).take(4).toList();
  for (final g in genres) {
    f['g:${g.toLowerCase()}'] = 1 / sqrt(genres.length);
  }
  final year = int.tryParse((m.releaseInfo ?? '').split(RegExp(r'[^0-9]')).first);
  if (year != null && year > 1880) f['y:${year ~/ 10 * 10}'] = 0.5;
  f['t:${m.type}'] = 0.3;
  if (detail != null) {
    for (final d in detail.director.take(2)) {
      f['d:${d.toLowerCase()}'] = 2.0; // em cinema de autor, o diretor é o sinal mais forte
    }
    for (final c in detail.cast.take(4)) {
      f['c:${c.toLowerCase()}'] = 0.5;
    }
    final country = detail.country?.split(',').first.trim().toLowerCase();
    if (country != null && country.isNotEmpty) f['p:$country'] = 0.3;
  }
  return f;
}

Map<String, double> _normalized(Map<String, double> v) {
  final norm = sqrt(v.values.fold<double>(0, (s, x) => s + x * x));
  if (norm == 0) return const {};
  return v.map((k, x) => MapEntry(k, x / norm));
}

double cosine(Map<String, double> a, Map<String, double> b) {
  if (a.isEmpty || b.isEmpty) return 0;
  final (small, big) = a.length < b.length ? (a, b) : (b, a);
  var dot = 0.0;
  small.forEach((k, x) {
    final y = big[k];
    if (y != null) dot += x * y;
  });
  return dot; // os dois já vêm normalizados
}

/// Perfil de gosto: soma ponderada das características dos sinais.
class TasteProfile {
  TasteProfile._(this.vector, this.signals);

  factory TasteProfile.from(List<TasteSignal> signals) {
    final v = <String, double>{};
    for (final s in signals) {
      featuresOf(s.meta, s.detail).forEach((k, x) => v[k] = (v[k] ?? 0) + s.weight * x);
    }
    return TasteProfile._(_normalized(v), signals);
  }

  final Map<String, double> vector;
  final List<TasteSignal> signals;

  bool get isEmpty => signals.where((s) => s.weight > 0).isEmpty;

  /// Gêneros preferidos (nomes como no catálogo do Cinemeta).
  List<String> topGenres({int n = 3}) {
    final names = <String, String>{};
    for (final s in signals) {
      for (final g in s.detail?.preview.genres ?? s.meta.genres) {
        names['g:${g.toLowerCase()}'] = g;
      }
    }
    final entries = vector.entries.where((e) => e.key.startsWith('g:') && e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return entries.take(n).map((e) => names[e.key]).whereType<String>().toList();
  }

  /// Fração do gosto que é série (decide se busca séries também).
  double get seriesShare {
    final pos = signals.where((s) => s.weight > 0);
    final total = pos.fold<double>(0, (a, s) => a + s.weight);
    if (total == 0) return 0;
    return pos.where((s) => s.meta.isSeries).fold<double>(0, (a, s) => a + s.weight) / total;
  }

  double similarity(MetaPreview m, [MetaDetail? d]) => cosine(vector, _normalized(featuresOf(m, d)));

  /// Títulos a não recomendar: já vistos, sendo vistos, não curtidos.
  Set<String> get seen => {for (final s in signals) s.meta.id};
}

/// Um título candidato, de onde veio e com que força colaborativa (0–1).
class Candidate {
  Candidate(this.meta, {this.cf = 0, this.rank = 0, this.detail});
  final MetaPreview meta;
  double cf;

  /// Posição no catálogo de origem (0 = primeiro).
  int rank;
  MetaDetail? detail;
}

/// Nota final de um candidato para [taste] (ou para um título-semente [seed]).
double scoreCandidate(Candidate c, {TasteProfile? taste, Map<String, double>? seed}) {
  final features = _normalized(featuresOf(c.meta, c.detail));
  final content = seed != null
      ? cosine(seed, features) * 0.8 + (taste == null ? 0 : cosine(taste.vector, features) * 0.4)
      : (taste == null ? 0 : cosine(taste.vector, features));
  final rating = c.meta.rating;
  final quality = rating == null ? 0.0 : ((rating - 6.0) / 3.0).clamp(-0.5, 1.0);
  final popularity = 0.1 / (1 + c.rank / 10);
  return content + 0.25 * quality + 0.6 * c.cf + popularity;
}

double _genreOverlap(MetaPreview a, MetaPreview b) {
  final x = a.genres.map((g) => g.toLowerCase()).toSet(), y = b.genres.map((g) => g.toLowerCase()).toSet();
  if (x.isEmpty || y.isEmpty) return 0;
  return x.intersection(y).length / x.union(y).length;
}

/// Ordena com variedade (MMR): cada escolha perde pontos pela semelhança com as já escolhidas.
List<MetaPreview> diversify(Map<MetaPreview, double> scored, {int take = 20, double lambda = 0.78}) {
  final pool = scored.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  final picked = <MetaPreview>[];
  while (picked.length < take && pool.isNotEmpty) {
    var bestIndex = 0;
    var best = double.negativeInfinity;
    for (var i = 0; i < pool.length && i < 60; i++) {
      final m = pool[i].key;
      final redundancy = picked.isEmpty ? 0.0 : picked.map((p) => _genreOverlap(m, p)).reduce(max);
      final v = lambda * pool[i].value - (1 - lambda) * redundancy;
      if (v > best) {
        best = v;
        bestIndex = i;
      }
    }
    picked.add(pool.removeAt(bestIndex).key);
  }
  return picked;
}

/// Fileira pronta para a tela.
class RecoRow {
  const RecoRow({required this.title, required this.items, this.seed});
  final String title;
  final List<MetaPreview> items;
  final MetaPreview? seed;
}

typedef CatalogFetcher = Future<List<MetaPreview>> Function(String type, String catalogId, {String? genre});
typedef DetailFetcher = Future<MetaDetail?> Function(String type, String id);

/// Recomendação colaborativa vinda da nuvem (Supabase). Vazia sem conta/rede.
abstract class CollaborativeSource {
  /// Títulos que os fãs de [metaId] também curtem, com nota 0–1.
  Future<List<(MetaPreview, double)>> alsoWatched(String metaId);

  /// Títulos curtidos por quem tem gosto parecido com o da pessoa logada.
  Future<List<(MetaPreview, double)>> forMe();
}

/// Monta as fileiras de recomendação.
class Recommender {
  Recommender({required this.catalog, required this.details, this.collaborative});

  final CatalogFetcher catalog;
  final DetailFetcher details;
  final CollaborativeSource? collaborative;

  /// Detalhes (direção, elenco) dos sinais mais fortes, para o perfil ficar fino.
  Future<List<TasteSignal>> enrich(List<TasteSignal> signals, {int top = 12}) async {
    final out = [...signals];
    final targets = out.indexed.where((e) => e.$2.weight.abs() >= 1).take(top).toList();
    await Future.wait(
      targets.map((e) async {
        try {
          final d = await details(e.$2.meta.type, e.$2.meta.id).timeout(const Duration(seconds: 8));
          if (d != null) out[e.$1] = e.$2.withDetail(d);
        } catch (_) {}
      }),
    );
    return out;
  }

  Future<List<Candidate>> _safeCatalog(String type, String id, {String? genre}) async {
    try {
      final list = await catalog(type, id, genre: genre).timeout(const Duration(seconds: 10));
      return [for (final (i, m) in list.indexed) Candidate(m, rank: i)];
    } catch (_) {
      return const [];
    }
  }

  Future<List<Candidate>> _safeCf(Future<List<(MetaPreview, double)>> Function() f) async {
    try {
      final list = await f().timeout(const Duration(seconds: 8));
      final top = list.fold<double>(0, (m, e) => max(m, e.$2));
      return [for (final (m, s) in list) Candidate(m, cf: top == 0 ? 0 : s / top)];
    } catch (_) {
      return const [];
    }
  }

  /// Junta candidatos repetidos (o mesmo título de várias fontes soma força).
  static Map<String, Candidate> _merge(Iterable<List<Candidate>> lists) {
    final out = <String, Candidate>{};
    for (final list in lists) {
      for (final c in list) {
        final cur = out[c.meta.id];
        if (cur == null) {
          out[c.meta.id] = c;
        } else {
          cur
            ..cf = max(cur.cf, c.cf)
            ..rank = min(cur.rank, c.rank);
        }
      }
    }
    return out;
  }

  Future<void> _detailTop(List<Candidate> cands, double Function(Candidate) score, {int n = 24}) async {
    final top = [...cands]..sort((a, b) => score(b).compareTo(score(a)));
    await Future.wait(
      top.take(n).map((c) async {
        try {
          c.detail = await details(c.meta.type, c.meta.id).timeout(const Duration(seconds: 8));
        } catch (_) {}
      }),
    );
  }

  /// "Para você": gosto geral.
  Future<List<MetaPreview>> forYou(TasteProfile taste, {Set<String> exclude = const {}, int take = 20}) async {
    if (taste.isEmpty) return const [];
    final genres = taste.topGenres();
    final types = ['movie', if (taste.seriesShare >= 0.3) 'series'];
    final lists = await Future.wait([
      for (final t in types)
        for (final g in genres.take(t == 'series' ? 2 : 3)) ...[
          _safeCatalog(t, 'top', genre: g),
          if (t == 'movie') _safeCatalog(t, 'imdbRating', genre: g),
        ],
      if (collaborative != null) _safeCf(collaborative!.forMe),
    ]);
    final blocked = {...taste.seen, ...exclude};
    final cands = _merge(lists).values.where((c) => !blocked.contains(c.meta.id)).toList();
    await _detailTop(cands, (c) => scoreCandidate(c, taste: taste));
    return diversify({for (final c in cands) c.meta: scoreCandidate(c, taste: taste)}, take: take);
  }

  /// "Porque você viu X" e "Quem viu X também viu" para o título-semente [seed].
  Future<(List<MetaPreview>, List<MetaPreview>)> becauseYouWatched(
    MetaPreview seed, {
    MetaDetail? seedDetail,
    TasteProfile? taste,
    Set<String> exclude = const {},
    int take = 20,
  }) async {
    final d = seedDetail ?? await details(seed.type, seed.id).catchError((_) => null);
    // Gêneros do pôster e dos detalhes juntos (às vezes um tem o que o outro não tem).
    final genres = {...seed.genres, ...?d?.preview.genres}.take(3).toList();
    final seedVector = _normalized(featuresOf(seed, d));
    final results = await Future.wait([
      for (final g in genres) _safeCatalog(seed.type, 'top', genre: g),
      if (seed.type == 'movie')
        for (final g in genres.take(2)) _safeCatalog('movie', 'imdbRating', genre: g),
      if (collaborative != null) _safeCf(() => collaborative!.alsoWatched(seed.id)),
    ]);
    final blocked = {seed.id, ...?taste?.seen, ...exclude};
    final cf = (collaborative != null ? results.last : const <Candidate>[])
        .where((c) => !blocked.contains(c.meta.id))
        .toList();
    // "Porque você viu" é só por semelhança; o colaborativo tem a fileira dele.
    final catalogs = collaborative != null ? results.sublist(0, results.length - 1) : results;
    final cands = _merge(catalogs).values.where((c) => !blocked.contains(c.meta.id)).toList();
    await _detailTop(cands, (c) => scoreCandidate(c, taste: taste, seed: seedVector));
    final similar = diversify({
      for (final c in cands) c.meta: scoreCandidate(c, taste: taste, seed: seedVector),
    }, take: take);
    final alsoWatched = (cf..sort((a, b) => b.cf.compareTo(a.cf))).map((c) => c.meta).take(take).toList();
    return (similar, alsoWatched);
  }

  /// Último título curtido de verdade (para "Porque você viu X").
  static MetaPreview? seedOf(TasteProfile taste) {
    final strong = taste.signals.where((s) => s.weight >= 2).toList()..sort((a, b) => b.at.compareTo(a.at));
    return strong.isEmpty ? null : strong.first.meta;
  }
}
