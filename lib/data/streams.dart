// Fontes de vídeo e legendas no formato de addons do Stremio, já interpretadas
// (qualidade, tamanho, idioma) e com uma nota para a escolha automática.

/// Como o usuário quer assistir: áudio original com legenda em português, ou dublado.
/// Para onde vai o vídeo quando é transmitido: cada TV toca formatos diferentes.
enum TvTarget { roku, googleCast, dlna }

enum AudioMode {
  legendado,
  dublado;

  String get label => switch (this) {
    AudioMode.legendado => 'Legendado',
    AudioMode.dublado => 'Dublado',
  };
}

String? _str(dynamic v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}

/// Legenda externa (addon de legendas ou a própria fonte).
class SubtitleSource {
  const SubtitleSource({
    required this.url,
    required this.lang,
    this.id,
    this.release,
    this.trusted = false,
    this.aiTranslated = false,
  });
  final String url;

  /// Idioma normalizado: "pob" (português do Brasil), "por" (de Portugal), "eng"…
  final String lang;
  final String? id;

  /// De qual lançamento é a legenda ("Pulp.Fiction.1994.1080p.BluRay.x264-RARBG").
  final String? release;

  /// Enviada por quem o OpenSubtitles marca como confiável.
  final bool trusted;
  final bool aiTranslated;

  bool get isBrazilian => lang == 'pob';
  bool get isPortuguese => lang == 'pob' || lang == 'por';
  bool get isEnglish => lang == 'eng';

  static SubtitleSource? fromJson(dynamic j) {
    if (j is! Map) return null;
    final url = _str(j['url']);
    if (url == null || !url.startsWith('http')) return null;
    return SubtitleSource(
      url: url,
      lang: normalizeSubtitleLang(_str(j['lang']), _str(j['lang_code'])),
      id: _str(j['id']),
      release: _str(j['title']) ?? _str(j['release']),
      trusted: j['from_trusted'] == true,
      aiTranslated: j['ai_translated'] == true,
    );
  }
}

/// Os addons escrevem o idioma de jeitos diferentes: "pob", "pt-br",
/// "Portuguese (BR)", "por", "pt-pt", "eng", "en"…
String normalizeSubtitleLang(String? lang, [String? code]) {
  final l = (lang ?? '').toLowerCase().trim();
  final c = (code ?? '').toLowerCase().trim();
  bool any(Set<String> values) => values.contains(l) || values.contains(c);
  if (any(const {'pob', 'pt-br', 'ptbr', 'pt_br', 'pb', 'pt-br.'}) || l.contains('(br)') || l.contains('brazil')) {
    return 'pob';
  }
  if (any(const {'por', 'pt', 'pt-pt', 'pt_pt', 'portuguese', 'português'})) return 'por';
  if (any(const {'eng', 'en', 'english', 'en-us', 'en-gb'})) return 'eng';
  return l.isEmpty ? (c.isEmpty ? 'und' : c) : l;
}

/// Uma fonte de vídeo tocável (só links HTTP diretos: nada de torrent ou página externa).
class StreamSource {
  StreamSource({
    required this.url,
    required this.addonId,
    required this.fromDubbedAddon,
    this.name = '',
    this.description = '',
    this.sizeBytes,
    this.headers = const {},
    this.subtitles = const [],
    this.bingeGroup,
    this.filename,
  }) : _text = '$name\n$description\n${filename ?? ''}';

  final String url;
  final String addonId;
  final bool fromDubbedAddon;
  final String name;
  final String description;
  final int? sizeBytes;
  final Map<String, String> headers;
  final List<SubtitleSource> subtitles;
  final String? bingeGroup;

  /// Nome do arquivo, quando o addon informa (ajuda a achar a legenda do mesmo lançamento).
  final String? filename;
  final String _text;

  /// Texto com nome, descrição e arquivo da fonte.
  String get releaseText => _text;

  /// Lê um item de `streams` do protocolo. Retorna null para o que o app não toca
  /// (torrents, links externos, vídeos do YouTube, avisos e doações dos addons).
  static StreamSource? fromJson(Map<String, dynamic> j, {required String addonId, required bool dubbed}) {
    final url = _str(j['url']);
    if (url == null) return null;
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https')) || uri.host.isEmpty) return null;

    final hints = j['behaviorHints'] is Map ? j['behaviorHints'] as Map : const {};
    // Cabeçalhos exigidos pelo servidor do vídeo: o padrão do protocolo é
    // behaviorHints.proxyHeaders.request; alguns addons mandam "headers" direto.
    final headers = <String, String>{};
    void addHeaders(dynamic map) {
      if (map is! Map) return;
      map.forEach((k, v) {
        final key = _str(k), value = _str(v);
        if (key != null && value != null) headers[key] = value;
      });
    }

    final proxy = hints['proxyHeaders'];
    if (proxy is Map) addHeaders(proxy['request']);
    addHeaders(j['headers']);
    final name = _str(j['name']) ?? '';
    final description = [_str(j['title']), _str(j['description'])].whereType<String>().join('\n');
    final videoSize = hints['videoSize'];
    final size = videoSize is num && videoSize > 0 ? videoSize.toInt() : _parseSize('$name\n$description');

    return StreamSource(
      url: url,
      addonId: addonId,
      fromDubbedAddon: dubbed,
      name: name,
      description: description,
      sizeBytes: size,
      headers: headers,
      subtitles: (j['subtitles'] is List)
          ? (j['subtitles'] as List).map(SubtitleSource.fromJson).whereType<SubtitleSource>().toList()
          : const [],
      bingeGroup: _str(hints['bingeGroup']),
      filename: _str(hints['filename'])?.split('|^|').first,
    );
  }

  // ---------------------------------------------------------------- leitura do texto

  static final _resRe = RegExp(r'(?<![0-9])(\d{3,4})p(?![a-z])', caseSensitive: false);
  static final _uhdRe = RegExp(r'\b(4k|uhd)\b', caseSensitive: false);
  static final _sizeRe = RegExp(r'(\d+(?:[.,]\d+)?)\s*(TB|GB|GiB|MB|MiB)\b', caseSensitive: false);

  static int? _parseSize(String text) {
    final m = _sizeRe.firstMatch(text);
    if (m == null) return null;
    final n = double.tryParse(m.group(1)!.replaceAll(',', '.'));
    if (n == null) return null;
    final unit = m.group(2)!.toUpperCase();
    final mult = unit.startsWith('T') ? 1 << 40 : (unit.startsWith('G') ? 1 << 30 : 1 << 20);
    return (n * mult).round();
  }

  bool _has(String pattern) => RegExp(pattern, caseSensitive: false).hasMatch(_text);

  /// Altura da imagem (2160, 1080, 720...), ou null se o addon não disser.
  late final int? height = () {
    // Alturas fora do padrão (4K recortado vira "1632p") vão para a faixa mais próxima.
    for (final m in _resRe.allMatches(_text)) {
      final h = int.parse(m.group(1)!);
      if (h < 240 || h > 4400) continue;
      return h >=
              1500 // 4K recortado (3840×1632) ainda é 4K
          ? 2160
          : h >= 1260
          ? 1440
          : h >= 900
          ? 1080
          : h >= 650
          ? 720
          : h >= 540
          ? 576
          : h >= 420
          ? 480
          : 360;
    }
    return _uhdRe.hasMatch(_text) ? 2160 : null;
  }();

  late final bool hevc = _has(r'hevc|x265|h\.?265');
  late final bool tenBit = _has(r'10\s?bit');
  late final bool hdr = _has(r'\bhdr|dolby\s?vision|\bdv\b');
  late final bool remux = _has(r'remux');
  late final bool camRip = _has(r'\b(cam|camrip|hdcam|hdts|telesync|\bts\b|tc)\b');
  late final bool downloadOnly = _has(r'download\s*only');
  late final bool isHls = Uri.parse(url).path.toLowerCase().endsWith('.m3u8') || _has(r'\bhls\b');
  late final bool isDash = Uri.parse(url).path.toLowerCase().endsWith('.mpd') || _has(r'\bdash\b');

  static final _extraRe = RegExp(
    r'\b(trailer|teaser|tv spot|spot|promo|preview|deleted|outtakes?|bloopers|featurette|behind the scenes|'
    r'making of|interview|review|reaction|clip|scene|soundtrack|ost|songs?|instrumental|commercial|'
    r'music video|karaoke|audiobook|radio|premiere|nominations?)\b',
    caseSensitive: false,
  );

  /// Parece extra (trailer, comercial, cena cortada), não o filme. O Archive.org
  /// devolve isso para filmes que não são de domínio público.
  bool get looksLikeExtra => _extraRe.hasMatch(_text);

  /// Taxa de bits em Mbps, quando o addon informa ("~3.5 Mbps").
  late final double? mbps = () {
    final m = RegExp(r'(\d+(?:[.,]\d+)?)\s*mbps', caseSensitive: false).firstMatch(_text);
    return m == null ? null : double.tryParse(m.group(1)!.replaceAll(',', '.'));
  }();

  static final _episodeRe = RegExp(r'\bS(\d{1,2})[ ._-]?E(\d{1,3})\b', caseSensitive: false);

  /// Temporada e episódio escritos no nome ("S03.E11"), se houver.
  late final (int, int)? episodeTag = () {
    final m = _episodeRe.firstMatch(_text);
    return m == null ? null : (int.parse(m.group(1)!), int.parse(m.group(2)!));
  }();

  /// Falso se o nome diz que é outro episódio (alguns addons erram o episódio do pacote).
  bool matchesEpisode(String videoId) {
    final parts = videoId.split(':');
    final tag = episodeTag;
    if (parts.length < 3 || tag == null) return true;
    return tag == (int.tryParse(parts[1]), int.tryParse(parts[2]));
  }

  /// Streaming em pedaços (HLS/DASH): toca, mas não vira um arquivo para baixar.
  bool get isAdaptive => isHls || isDash;

  static const _langCodes = {
    'english': 'en', 'hindi': 'hi', 'portuguese': 'pt', 'português': 'pt', 'brazilian': 'pt', //
    'spanish': 'es', 'latino': 'es', 'castellano': 'es', 'french': 'fr', 'russian': 'ru', 'arabic': 'ar',
    'kurdish': 'ku', 'turkish': 'tr', 'indonesian': 'id', 'japanese': 'ja', 'korean': 'ko', 'chinese': 'zh',
    'mandarin': 'zh', 'cantonese': 'zh', 'german': 'de', 'italian': 'it', 'tamil': 'ta', 'telugu': 'te',
    'malayalam': 'ml', 'kannada': 'kn', 'bengali': 'bn', 'urdu': 'ur', 'punjabi': 'pa', 'persian': 'fa',
    'thai': 'th', 'vietnamese': 'vi', 'filipino': 'tl', 'tagalog': 'tl', 'malay': 'ms', 'polish': 'pl',
    'ukrainian': 'uk',
  };

  static String? _code(String? word) => word == null ? null : _langCodes[word.toLowerCase()];

  static final _dubRe = RegExp(r'([a-zà-ú]+)\s+dub(?:bed)?\b', caseSensitive: false);
  static final _hardsubRe = RegExp(r'([a-zà-ú]+)\s+(?:sub(?:bed|s)?\s+audio|hard\s?subs?)\b', caseSensitive: false);
  static final _audioTagRe = RegExp(r'audio:\s*([^\n•|]+)', caseSensitive: false);

  /// Idioma da dublagem quando a fonte diz ("Russian dub", "Hindi Dubbed").
  late final String? dubLanguage = _code(_dubRe.firstMatch(_text)?.group(1));

  /// Legenda gravada na imagem ("Arabic sub audio"): não dá para desligar.
  late final String? hardsubLanguage = _code(_hardsubRe.firstMatch(_text)?.group(1));

  /// A fonte diz que o áudio é o original ("Original Audio").
  late final bool originalAudio = _has(r'original\s+audio');

  /// Idiomas listados em "Audio: English, Hindi".
  late final Set<String> _taggedAudio = {
    for (final word in (_audioTagRe.firstMatch(_text)?.group(1) ?? '').split(RegExp(r'[,/+&]|\band\b')))
      ?_code(word.trim().split(' ').first),
  };

  /// Idiomas de áudio da fonte ("hi", "en", "pt"...). O que a fonte declara
  /// (dublagem, "Audio:", "Original Audio") vale mais que palavras soltas no título.
  late final Set<String> audioLanguages = () {
    if (fromDubbedAddon) return {'pt'};
    if (dubLanguage case final dub?) return {dub};
    if (_taggedAudio.isNotEmpty) return _taggedAudio;
    if (originalAudio || hardsubLanguage != null) return <String>{};
    return {
      if (_has(r'hindi')) 'hi',
      if (_has(r'english|\beng\b')) 'en',
      if (_has(r'portugu|dublad|pt-?br|\bdual\s?[aá]udio\b|nacional')) 'pt',
      if (_has(r'spanish|espa[nñ]ol|latino|castellano')) 'es',
      if (_has(r'french|fran[cç]ais|\bvff\b')) 'fr',
      if (_has(r'japanese|\bjap\b')) 'ja',
      if (_has(r'korean')) 'ko',
      if (_has(r'tamil')) 'ta',
      if (_has(r'telugu')) 'te',
      if (_has(r'italian')) 'it',
      if (_has(r'german|deutsch')) 'de',
    };
  }();

  bool get hasPortugueseAudio => audioLanguages.contains('pt');

  /// Dublagem em outra língua (nem a original, nem português).
  bool get foreignDub => dubLanguage != null && dubLanguage != 'pt' && dubLanguage != 'en';

  /// Legenda fixa em outra língua que não o português.
  bool get foreignHardsub => hardsubLanguage != null && hardsubLanguage != 'pt';

  /// Só áudio indiano (sem a faixa original) — ruim para "legendado" de um filme estrangeiro.
  bool get indianDubOnly =>
      audioLanguages.isNotEmpty && audioLanguages.every((l) => l == 'hi' || l == 'ta' || l == 'te');

  /// Serve para o modo Legendado: áudio original e sem legenda fixa estrangeira.
  /// Só áudio em português (dublado), sem a faixa original.
  bool get portugueseOnly => dubLanguage == 'pt' || (audioLanguages.length == 1 && hasPortugueseAudio);

  bool suitsSubbed({bool indianTitle = false}) =>
      !fromDubbedAddon &&
      !portugueseOnly &&
      !foreignHardsub &&
      (indianTitle ? dubLanguage == null || dubLanguage == 'hi' : !foreignDub && !indianDubOnly);

  // ---------------------------------------------------------------- apresentação

  String get qualityLabel => switch (height) {
    2160 => '4K',
    null => 'HD',
    final h => '${h}p',
  };

  String? get sizeLabel {
    final s = sizeBytes;
    if (s == null) return null;
    final gb = s / (1 << 30);
    if (gb >= 1) return '${gb.toStringAsFixed(gb >= 10 ? 0 : 1).replaceAll('.', ',')} GB';
    return '${(s / (1 << 20)).round()} MB';
  }

  /// Detalhes curtos para a lista de versões: "3,6 GB · HEVC · HDR".
  String get detailLabel => [
    sizeLabel,
    if (remux) 'Remux',
    if (hdr) 'HDR',
    if (hevc) 'HEVC',
    if (isAdaptive) 'Streaming',
  ].whereType<String>().join(' · ');

  static const _ptNames = {
    'en': 'inglês', 'hi': 'hindi', 'es': 'espanhol', 'fr': 'francês', 'ru': 'russo', 'ar': 'árabe', //
    'ku': 'curdo', 'tr': 'turco', 'id': 'indonésio', 'ja': 'japonês', 'ko': 'coreano', 'zh': 'chinês',
    'de': 'alemão', 'it': 'italiano', 'ta': 'tâmil', 'te': 'télugo', 'ml': 'malaiala', 'kn': 'canarês',
    'bn': 'bengali', 'ur': 'urdu', 'pa': 'punjabi', 'fa': 'persa', 'th': 'tailandês', 'vi': 'vietnamita',
    'tl': 'filipino', 'ms': 'malaio', 'pl': 'polonês', 'uk': 'ucraniano',
  };

  /// Áudio em palavras, para a lista de versões.
  String get audioLabel {
    if (addonId == 'animesfhd-sub') return 'Legendado';
    if (fromDubbedAddon || dubLanguage == 'pt') return 'Dublado';
    if (foreignDub) return 'Dublado em ${_ptNames[dubLanguage] ?? 'outra língua'}';
    if (foreignHardsub) return 'Original · legenda fixa em ${_ptNames[hardsubLanguage] ?? 'outra língua'}';
    if (hasPortugueseAudio) return audioLanguages.length == 1 ? 'Dublado' : 'Dublado e original';
    final others = audioLanguages.difference({'hi', 'ta', 'te'});
    if (indianDubOnly) return 'Áudio em hindi';
    if (others.isNotEmpty && audioLanguages.contains('hi')) return 'Original + hindi';
    return 'Original';
  }

  // ---------------------------------------------------------------- escolha automática

  /// Nota para ordenar as fontes. Pensada para celular: 1080p leve na frente,
  /// 4K pesado e "remux" atrás, e áudio coerente com o modo escolhido.
  double score(AudioMode mode, {bool indianTitle = false, TvTarget? tv}) {
    var s = switch (height) {
      1080 => 100.0,
      1440 => 90.0,
      720 => 82.0,
      2160 => 72.0,
      576 || 480 => 45.0,
      360 => 25.0,
      _ => 55.0,
    };

    final gb = (sizeBytes ?? 0) / (1 << 30);
    if (gb > 25) {
      s -= 70;
    } else if (gb > 15) {
      s -= 40;
    } else if (gb > 8) {
      s -= 12;
    } else if (sizeBytes != null && gb < 0.35) {
      s -= 25;
    }

    if (remux) s -= 30;
    if (camRip) s -= 90;
    if (downloadOnly) s -= 45;
    if (hevc || tenBit) s -= 4; // H.264 decodifica em qualquer aparelho
    if (Uri.parse(url).queryParameters.containsKey('id') && url.contains('hubcloud')) s -= 15;

    if (foreignDub) s -= 150; // "Russian dub" não serve nem para legendado nem para dublado
    if (foreignHardsub) s -= 60; // legenda árabe gravada na imagem
    if (originalAudio) s += 5;
    // Para celular: acima de ~12 Mbps engasga em 4G; abaixo de 1 Mbps a imagem sofre.
    if (mbps case final r?) {
      if (r > 20) {
        s -= 30;
      } else if (r > 12) {
        s -= 12;
      } else if (r < 1) {
        s -= 8;
      }
    }
    if (isDash) s -= 10; // nem todo aparelho/decodificador lida bem com DASH

    switch (mode) {
      case AudioMode.dublado:
        if (fromDubbedAddon) s += 200;
        if (hasPortugueseAudio) s += 150;
      case AudioMode.legendado:
        if (fromDubbedAddon) s -= 200; // só como último recurso
        if (!indianTitle && indianDubOnly) s -= 60;
        // Dublagem em português sem o áudio original: no Legendado é como dublagem estrangeira.
        if (!fromDubbedAddon && portugueseOnly) s -= 150;
    }
    if (tv != null) s += tvAdjustment(tv, mode, indianTitle: indianTitle);
    return s;
  }

  late final bool _dtsAudio = _has(r'\bdts\b|dts-hd|truehd|atmos');

  /// Na TV não dá para escolher a faixa de áudio nem o formato: o arquivo tem que
  /// tocar como está. Ajuste da nota para cada tipo de TV.
  double tvAdjustment(TvTarget tv, AudioMode mode, {bool indianTitle = false}) {
    var s = 0.0;
    if (isDash) s -= 80;
    // Arquivo com hindi + original: a TV toca a faixa principal, quase sempre o hindi.
    final multiAudio = audioLanguages.length > 1;
    if (mode == AudioMode.legendado && !indianTitle && multiAudio && audioLanguages.contains('hi')) s -= 45;
    if (mode == AudioMode.dublado && multiAudio && hasPortugueseAudio && !fromDubbedAddon) s -= 20;
    final mkv = !isAdaptive && !RegExp(r'\.mp4\b|\bmp4\b', caseSensitive: false).hasMatch('$url\n$_text');
    switch (tv) {
      case TvTarget.googleCast:
        // O player padrão do Google toca bem HLS e MP4 H.264; MKV, HEVC e DTS, nem sempre.
        if (mkv) s -= 35;
        if (hevc || tenBit) s -= 25;
        if (_dtsAudio) s -= 30;
        if (isHls) s += 10;
      case TvTarget.roku:
        // "Play on Roku" só toca MP4 e HLS; MKV nem chega a abrir.
        if (mkv) s -= 300;
        if (isDash) s -= 300;
        if (_dtsAudio) s -= 20; // Roku não decodifica DTS
        if (hevc || tenBit) s -= 15; // Rokus sem 4K não decodificam HEVC
      case TvTarget.dlna:
        if (isAdaptive) s -= 300; // HLS/DASH por DLNA: as TVs não tocam ("arquivo não reconhecido")
        if (_dtsAudio) s -= 25; // Samsung e LG novas tiraram o DTS
    }
    if (headers.isNotEmpty) s -= 5; // precisa da ponte no celular
    return s;
  }

  @override
  bool operator ==(Object other) => other is StreamSource && other.url == url;

  @override
  int get hashCode => url.hashCode;
}

/// Ordena as fontes da melhor para a pior, sem repetir links.
List<StreamSource> rankSources(
  Iterable<StreamSource> sources,
  AudioMode mode, {
  bool indianTitle = false,
  TvTarget? tv,
}) {
  final unique = <String, StreamSource>{};
  for (final s in sources) {
    unique.putIfAbsent(s.url, () => s);
  }
  final list = unique.values.toList();
  final scores = {for (final s in list) s: s.score(mode, indianTitle: indianTitle, tv: tv)};
  // Ordenação estável: em empate, mantém a ordem do addon (que já vem por qualidade).
  final indexed = list.asMap().entries.toList()
    ..sort((a, b) {
      final c = scores[b.value]!.compareTo(scores[a.value]!);
      return c != 0 ? c : a.key.compareTo(b.key);
    });
  return indexed.map((e) => e.value).toList();
}
