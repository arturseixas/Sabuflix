// Fontes de vídeo e legendas no formato de addons do Stremio, já interpretadas
// (qualidade, tamanho, idioma) e com uma nota para a escolha automática.

/// Como o usuário quer assistir: áudio original com legenda em português, ou dublado.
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
  const SubtitleSource({required this.url, required this.lang, this.id});
  final String url;

  /// Código como vem do addon: "pob" (português do Brasil), "por", "eng"...
  final String lang;
  final String? id;

  bool get isBrazilian => const {'pob', 'pt-br', 'ptbr', 'pt_br', 'pb'}.contains(lang.toLowerCase());
  bool get isPortuguese => isBrazilian || const {'por', 'pt', 'pt-pt'}.contains(lang.toLowerCase());

  static SubtitleSource? fromJson(dynamic j) {
    if (j is! Map) return null;
    final url = _str(j['url']);
    if (url == null || !url.startsWith('http')) return null;
    return SubtitleSource(url: url, lang: _str(j['lang']) ?? 'und', id: _str(j['id']));
  }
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
  }) : _text = '$name\n$description';

  final String url;
  final String addonId;
  final bool fromDubbedAddon;
  final String name;
  final String description;
  final int? sizeBytes;
  final Map<String, String> headers;
  final List<SubtitleSource> subtitles;
  final String? bingeGroup;
  final String _text;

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
    );
  }

  // ---------------------------------------------------------------- leitura do texto

  static final _resRe = RegExp(r'(?<![0-9])(2160|1440|1080|720|576|480|360)p', caseSensitive: false);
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
    final m = _resRe.firstMatch(_text);
    if (m != null) return int.parse(m.group(1)!);
    return _uhdRe.hasMatch(_text) ? 2160 : null;
  }();

  late final bool hevc = _has(r'hevc|x265|h\.?265');
  late final bool tenBit = _has(r'10\s?bit');
  late final bool hdr = _has(r'\bhdr|dolby\s?vision|\bdv\b');
  late final bool remux = _has(r'remux');
  late final bool camRip = _has(r'\b(cam|camrip|hdcam|hdts|telesync|\bts\b|tc)\b');
  late final bool downloadOnly = _has(r'download\s*only');
  late final bool isHls = Uri.parse(url).path.toLowerCase().endsWith('.m3u8') || _has(r'\bhls\b');

  /// Idiomas de áudio citados no nome do arquivo ou na descrição ("hi", "en", "pt"...).
  late final Set<String> audioLanguages = {
    if (_has(r'hindi')) 'hi',
    if (_has(r'english|\beng\b')) 'en',
    if (fromDubbedAddon || _has(r'portugu|dublad|pt-?br|\bdual\s?[aá]udio\b|nacional')) 'pt',
    if (_has(r'spanish|espa[nñ]ol|latino|castellano')) 'es',
    if (_has(r'french|fran[cç]ais|\bvff\b')) 'fr',
    if (_has(r'japanese|\bjap\b')) 'ja',
    if (_has(r'korean')) 'ko',
    if (_has(r'tamil')) 'ta',
    if (_has(r'telugu')) 'te',
    if (_has(r'italian')) 'it',
    if (_has(r'german|deutsch')) 'de',
  };

  bool get hasPortugueseAudio => audioLanguages.contains('pt');

  /// Só áudio indiano (sem a faixa original) — ruim para "legendado" de um filme estrangeiro.
  bool get indianDubOnly =>
      audioLanguages.isNotEmpty && audioLanguages.every((l) => l == 'hi' || l == 'ta' || l == 'te');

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
    if (isHls) 'Streaming',
  ].whereType<String>().join(' · ');

  /// Áudio em palavras, para a lista de versões.
  String get audioLabel {
    if (fromDubbedAddon) return 'Dublado';
    if (hasPortugueseAudio) return 'Dublado e original';
    final others = audioLanguages.difference({'hi', 'ta', 'te'});
    if (indianDubOnly) return 'Áudio em hindi';
    if (others.isNotEmpty && audioLanguages.contains('hi')) return 'Original + hindi';
    return 'Original';
  }

  // ---------------------------------------------------------------- escolha automática

  /// Nota para ordenar as fontes. Pensada para celular: 1080p leve na frente,
  /// 4K pesado e "remux" atrás, e áudio coerente com o modo escolhido.
  double score(AudioMode mode, {bool indianTitle = false}) {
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

    switch (mode) {
      case AudioMode.dublado:
        if (fromDubbedAddon) s += 200;
        if (hasPortugueseAudio) s += 150;
      case AudioMode.legendado:
        if (fromDubbedAddon) s -= 200; // só como último recurso
        if (!indianTitle && indianDubOnly) s -= 60;
    }
    return s;
  }

  @override
  bool operator ==(Object other) => other is StreamSource && other.url == url;

  @override
  int get hashCode => url.hashCode;
}

/// Ordena as fontes da melhor para a pior, sem repetir links.
List<StreamSource> rankSources(Iterable<StreamSource> sources, AudioMode mode, {bool indianTitle = false}) {
  final unique = <String, StreamSource>{};
  for (final s in sources) {
    unique.putIfAbsent(s.url, () => s);
  }
  final list = unique.values.toList();
  final scores = {for (final s in list) s: s.score(mode, indianTitle: indianTitle)};
  // Ordenação estável: em empate, mantém a ordem do addon (que já vem por qualidade).
  final indexed = list.asMap().entries.toList()
    ..sort((a, b) {
      final c = scores[b.value]!.compareTo(scores[a.value]!);
      return c != 0 ? c : a.key.compareTo(b.key);
    });
  return indexed.map((e) => e.value).toList();
}
