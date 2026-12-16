// Modelos do protocolo de addons do Stremio, como servidos pelo Cinemeta.
// O Cinemeta nem sempre preenche os mesmos campos, então tudo é lido de forma defensiva.

String? _str(dynamic v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}

List<String> _strList(dynamic v) {
  if (v is List) return v.map(_str).whereType<String>().toList();
  if (v is String && v.trim().isNotEmpty) return v.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  return const [];
}

int? _int(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');

/// Troca imagens "small" do metahub por "medium" para ficarem nítidas no celular.
String? _sharpen(String? url) => url?.replaceFirst('/poster/small/', '/poster/medium/');

const _metahub = 'https://images.metahub.space';

class CatalogExtra {
  const CatalogExtra({required this.name, this.options = const [], this.isRequired = false});
  final String name;
  final List<String> options;
  final bool isRequired;

  factory CatalogExtra.fromJson(Map<String, dynamic> j) =>
      CatalogExtra(name: _str(j['name']) ?? '', options: _strList(j['options']), isRequired: j['isRequired'] == true);
}

class CatalogDef {
  const CatalogDef({required this.type, required this.id, required this.name, this.extra = const []});
  final String type; // movie | series
  final String id; // top | year | imdbRating
  final String name;
  final List<CatalogExtra> extra;

  factory CatalogDef.fromJson(Map<String, dynamic> j) {
    final extra = (j['extra'] is List)
        ? (j['extra'] as List).whereType<Map<String, dynamic>>().map(CatalogExtra.fromJson).toList()
        : <CatalogExtra>[];
    // Manifestos antigos usam "genres" + "extraSupported".
    if (extra.every((e) => e.name != 'genre') && j['genres'] is List) {
      extra.add(CatalogExtra(name: 'genre', options: _strList(j['genres'])));
    }
    return CatalogDef(
      type: _str(j['type']) ?? 'movie',
      id: _str(j['id']) ?? 'top',
      name: _str(j['name']) ?? '',
      extra: extra,
    );
  }

  CatalogExtra? _extra(String name) {
    for (final e in extra) {
      if (e.name == name) return e;
    }
    return null;
  }

  List<String> get genres => _extra('genre')?.options ?? const [];
  bool get genreRequired => _extra('genre')?.isRequired ?? false;
  bool get searchable => _extra('search') != null;

  /// Nome amigável em PT-BR para os catálogos conhecidos do Cinemeta.
  String get label => switch (id) {
    'top' => 'Populares',
    'year' => 'Por ano',
    'imdbRating' => 'Aclamados',
    _ => name,
  };
}

class Manifest {
  const Manifest({required this.name, required this.version, required this.catalogs});
  final String name;
  final String version;
  final List<CatalogDef> catalogs;

  factory Manifest.fromJson(Map<String, dynamic> j) => Manifest(
    name: _str(j['name']) ?? 'Cinemeta',
    version: _str(j['version']) ?? '',
    catalogs: (j['catalogs'] is List)
        ? (j['catalogs'] as List).whereType<Map<String, dynamic>>().map(CatalogDef.fromJson).toList()
        : const [],
  );

  CatalogDef? catalog(String type, String id) {
    for (final c in catalogs) {
      if (c.type == type && c.id == id) return c;
    }
    return null;
  }

  List<CatalogDef> ofType(String type) => catalogs.where((c) => c.type == type).toList();

  /// Usado quando o manifesto não pode ser baixado.
  static const fallback = Manifest(
    name: 'Cinemeta',
    version: '',
    catalogs: [
      CatalogDef(
        type: 'movie',
        id: 'top',
        name: 'Popular',
        extra: [
          CatalogExtra(name: 'genre', options: _fallbackGenres),
          CatalogExtra(name: 'search'),
          CatalogExtra(name: 'skip'),
        ],
      ),
      CatalogDef(
        type: 'movie',
        id: 'imdbRating',
        name: 'Featured',
        extra: [
          CatalogExtra(name: 'genre', options: _fallbackGenres),
          CatalogExtra(name: 'skip'),
        ],
      ),
      CatalogDef(
        type: 'series',
        id: 'top',
        name: 'Popular',
        extra: [
          CatalogExtra(name: 'genre', options: _fallbackGenres),
          CatalogExtra(name: 'search'),
          CatalogExtra(name: 'skip'),
        ],
      ),
      CatalogDef(
        type: 'series',
        id: 'imdbRating',
        name: 'Featured',
        extra: [
          CatalogExtra(name: 'genre', options: _fallbackGenres),
          CatalogExtra(name: 'skip'),
        ],
      ),
    ],
  );

  static const _fallbackGenres = [
    'Action', 'Adventure', 'Animation', 'Biography', 'Comedy', 'Crime', 'Documentary', 'Drama', 'Family', //
    'Fantasy', 'History', 'Horror', 'Mystery', 'Romance', 'Sci-Fi', 'Sport', 'Thriller', 'War', 'Western',
  ];
}

/// Item de catálogo (o "meta preview" do protocolo).
class MetaPreview {
  const MetaPreview({
    required this.id,
    required this.type,
    required this.name,
    this.poster,
    this.background,
    this.logo,
    this.description,
    this.releaseInfo,
    this.imdbRating,
    this.genres = const [],
  });

  final String id;
  final String type;
  final String name;
  final String? poster;
  final String? background;
  final String? logo;
  final String? description;
  final String? releaseInfo;
  final String? imdbRating;
  final List<String> genres;

  bool get isSeries => type == 'series';

  String get posterUrl => _sharpen(poster) ?? '$_metahub/poster/medium/$id/img';
  String get backgroundUrl => background ?? '$_metahub/background/medium/$id/img';

  /// Ano de lançamento (ou "2008–2013" para séries).
  String? get yearLabel => releaseInfo?.replaceAll('-', '–');

  double? get rating => double.tryParse(imdbRating ?? '');

  factory MetaPreview.fromJson(Map<String, dynamic> j) => MetaPreview(
    id: _str(j['imdb_id']) ?? _str(j['id']) ?? '',
    type: _str(j['type']) ?? 'movie',
    name: _str(j['name']) ?? 'Sem título',
    poster: _str(j['poster']),
    background: _str(j['background']),
    logo: _str(j['logo']),
    description: _str(j['description']),
    releaseInfo: _str(j['releaseInfo']) ?? _str(j['year']),
    imdbRating: _str(j['imdbRating']),
    genres: _strList(j['genres'] ?? j['genre']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type,
    'name': name,
    'poster': poster,
    'background': background,
    'logo': logo,
    'description': description,
    'releaseInfo': releaseInfo,
    'imdbRating': imdbRating,
    'genres': genres,
  };

  @override
  bool operator ==(Object other) => other is MetaPreview && other.id == id && other.type == type;

  @override
  int get hashCode => Object.hash(id, type);
}

class Trailer {
  const Trailer({required this.youtubeId, required this.title});
  final String youtubeId;
  final String title;

  Uri get url => Uri.parse('https://www.youtube.com/watch?v=$youtubeId');
  String get thumbnail => 'https://img.youtube.com/vi/$youtubeId/hqdefault.jpg';
}

class Episode {
  const Episode({
    required this.id,
    required this.season,
    required this.number,
    required this.title,
    this.thumbnail,
    this.overview,
    this.released,
  });

  final String id;
  final int season;
  final int number;
  final String title;
  final String? thumbnail;
  final String? overview;
  final DateTime? released;

  factory Episode.fromJson(Map<String, dynamic> j) => Episode(
    id: _str(j['id']) ?? '',
    season: _int(j['season']) ?? 0,
    number: _int(j['episode']) ?? _int(j['number']) ?? 0,
    title: _str(j['name']) ?? _str(j['title']) ?? 'Episódio',
    thumbnail: _str(j['thumbnail']),
    overview: _str(j['overview']) ?? _str(j['description']),
    released: DateTime.tryParse(_str(j['released']) ?? _str(j['firstAired']) ?? ''),
  );
}

/// Metadados completos de um filme ou série.
class MetaDetail {
  const MetaDetail({
    required this.preview,
    this.runtime,
    this.country,
    this.awards,
    this.released,
    this.director = const [],
    this.writer = const [],
    this.cast = const [],
    this.trailers = const [],
    this.episodes = const [],
  });

  final MetaPreview preview;
  final String? runtime;
  final String? country;
  final String? awards;
  final DateTime? released;
  final List<String> director;
  final List<String> writer;
  final List<String> cast;
  final List<Trailer> trailers;
  final List<Episode> episodes;

  /// Temporadas em ordem, com os especiais (temporada 0) no fim.
  List<int> get seasons {
    final s = episodes.map((e) => e.season).toSet().toList()..sort();
    if (s.remove(0)) s.add(0);
    return s;
  }

  factory MetaDetail.fromJson(Map<String, dynamic> j) {
    final links = (j['links'] is List) ? (j['links'] as List).whereType<Map<String, dynamic>>().toList() : const [];
    List<String> fromLinks(String category) =>
        links.where((l) => l['category'] == category).map((l) => _str(l['name'])).whereType<String>().toList();

    final trailers = <Trailer>[];
    final seen = <String>{};
    if (j['trailerStreams'] is List) {
      for (final t in (j['trailerStreams'] as List).whereType<Map<String, dynamic>>()) {
        final yt = _str(t['ytId']);
        if (yt != null && seen.add(yt)) trailers.add(Trailer(youtubeId: yt, title: _str(t['title']) ?? 'Trailer'));
      }
    }
    if (j['trailers'] is List) {
      for (final t in (j['trailers'] as List).whereType<Map<String, dynamic>>()) {
        final yt = _str(t['source']);
        if (yt != null && seen.add(yt)) trailers.add(Trailer(youtubeId: yt, title: _str(t['type']) ?? 'Trailer'));
      }
    }

    final episodes = (j['videos'] is List)
        ? (j['videos'] as List).whereType<Map<String, dynamic>>().map(Episode.fromJson).toList()
        : <Episode>[];
    // Temporadas em ordem e especiais (temporada 0) no fim.
    int seasonKey(Episode e) => e.season == 0 ? 1 << 20 : e.season;
    episodes.sort((a, b) => a.season != b.season ? seasonKey(a).compareTo(seasonKey(b)) : a.number.compareTo(b.number));

    var director = _strList(j['director']);
    if (director.isEmpty) director = fromLinks('Directors');
    var writer = _strList(j['writer']);
    if (writer.isEmpty) writer = fromLinks('Writers');
    var cast = _strList(j['cast']);
    if (cast.isEmpty) cast = fromLinks('Cast');
    final preview = MetaPreview.fromJson(j);

    return MetaDetail(
      preview: preview.genres.isEmpty && fromLinks('Genres').isNotEmpty
          ? MetaPreview.fromJson({...j, 'genres': fromLinks('Genres')})
          : preview,
      runtime: _str(j['runtime']),
      country: _str(j['country']),
      awards: _str(j['awards']),
      released: DateTime.tryParse(_str(j['released']) ?? ''),
      director: director,
      writer: writer,
      cast: cast,
      trailers: trailers,
      episodes: episodes,
    );
  }
}
