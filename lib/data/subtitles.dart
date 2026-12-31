import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'streams.dart';

/// Ordem de preferência por idioma: pt-BR, pt-PT, inglês. Outros: fora.
int subtitleTier(SubtitleSource s) => switch (s.lang) {
  'pob' => 0,
  'por' => 1,
  'eng' => 2,
  _ => 9,
};

/// Palavras de nome de lançamento que dizem algo sobre a sincronia
/// (resolução, origem, codec, grupo conhecido).
const _strongTokens = {
  '2160p', '1080p', '720p', '576p', '480p', 'uhd', 'bluray', 'blu', 'brrip', 'bdrip', 'bdremux', 'remux', //
  'webrip', 'webdl', 'web', 'dl', 'hdtv', 'dvdrip', 'dvd', 'hdrip', 'imax', 'criterion', 'cc', 'extended',
  'unrated', 'directors', 'cut', 'remastered', 'x264', 'x265', 'h264', 'h265', 'hevc', 'avc', 'yify', 'yts',
  'rarbg', 'psa', 'lumix', 'sparks', 'amiable', 'fgt', 'ntb', 'tgx', 'galaxyrg', 'qxr', 'tigole', 'ettv', 'eztv',
};

Set<String> _tokens(String text) => text
    .toLowerCase()
    .replaceAll('web-dl', 'webdl')
    .replaceAll('blu-ray', 'bluray')
    .split(RegExp(r'[^a-z0-9]+'))
    .where((t) => t.length >= 2)
    .toSet();

/// Quanto o nome do lançamento da legenda combina com o do vídeo.
double releaseMatch(SubtitleSource sub, StreamSource? video) {
  final release = sub.release;
  if (video == null || release == null) return 0;
  final a = _tokens(release), b = _tokens(video.releaseText);
  var score = 0.0;
  for (final t in a.intersection(b)) {
    if (_strongTokens.contains(t)) {
      score += 1;
    } else if (!RegExp(r'^\d+$').hasMatch(t)) {
      score += 0.25; // palavras do título e do grupo
    }
  }
  return score;
}

/// A melhor legenda para [video]: primeiro o idioma (pt-BR > pt-PT > inglês),
/// depois a do mesmo lançamento (mesma sincronia), depois as de enviadores confiáveis.
SubtitleSource? pickSubtitle(Iterable<SubtitleSource> subs, StreamSource? video, {int maxTier = 2}) {
  SubtitleSource? best;
  var bestKey = (99, -1.0);
  for (final s in subs) {
    if (s.aiTranslated) continue;
    final tier = subtitleTier(s);
    if (tier > maxTier) continue;
    final match = releaseMatch(s, video) + (s.trusted ? 0.5 : 0);
    // Primeiro critério: idioma (menor é melhor); segundo: combinação (maior é melhor).
    if (tier < bestKey.$1 || (tier == bestKey.$1 && match > bestKey.$2)) {
      best = s;
      bestKey = (tier, match);
    }
  }
  return best;
}

final _adRe = RegExp(
  r'opensubtitles|osdb\.link|subscene|addic7ed|podnapisi|advertise your product|vip member|'
  r'www\.|https?://|\b[a-z0-9-]+\.(?:com|org|net|tv|io)\b',
  caseSensitive: false,
);
final _timingRe = RegExp(r'^\s*(\d{1,2}:)?\d{1,2}:\d{2}[.,]\d{1,3}\s*-->\s*(\d{1,2}:)?\d{1,2}:\d{2}[.,]\d{1,3}');

/// Deixa a legenda pronta para o player: um único WEBVTT, sem o cabeçalho que
/// o addon põe no começo, sem propaganda e com SRT convertido.
String cleanSubtitle(String raw) {
  final text = raw.replaceAll('\uFEFF', '').replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  // O provedor também devolve erros como um VTT válido com HTTP 200.
  if (RegExp(r'error\s+getting\s+sub(?:title)?\b', caseSensitive: false).hasMatch(text) &&
      RegExp(r'opensubtitles|sub\s*id\s*:', caseSensitive: false).hasMatch(text)) {
    return 'WEBVTT\n\n';
  }
  final blocks = text.split(RegExp(r'\n\s*\n'));
  final cues = <String>[];
  for (final block in blocks) {
    final lines = block.split('\n').where((l) => l.trim().isNotEmpty).toList();
    final t = lines.indexWhere(_timingRe.hasMatch);
    if (t < 0) continue; // "WEBVTT", "header", NOTE, números soltos
    final timing = lines[t].replaceAllMapped(RegExp(r'(\d{2}),(\d{1,3})'), (m) => '${m[1]}.${m[2]}');
    final body = lines.sublist(t + 1);
    if (body.isEmpty) continue;
    final plain = body.join(' ').replaceAll('&gt;', '>').replaceAll('&lt;', '<');
    if (_adRe.hasMatch(plain)) continue;
    cues.add([timing.trim(), ...body].join('\n'));
  }
  return 'WEBVTT\n\n${cues.join('\n\n')}\n';
}

/// Baixa (ou lê do aparelho) e limpa legendas, guardando as últimas em memória.
/// O leitor de fontes já pede a legenda certa antes do vídeo abrir.
class SubtitleTexts {
  SubtitleTexts._();

  static http.Client client = http.Client();
  static final _cache = <String, Future<String?>>{};

  static Future<String?> load(String urlOrPath) {
    final hit = _cache[urlOrPath];
    if (hit != null) return hit;
    if (_cache.length > 12) _cache.remove(_cache.keys.first);
    final future = _load(urlOrPath);
    _cache[urlOrPath] = future;
    future.then((t) {
      if (t == null) _cache.remove(urlOrPath); // falhou: tenta de novo na próxima
    });
    return future;
  }

  /// Tenta outra origem no mesmo idioma antes de repetir o provedor.
  static Future<(SubtitleSource, String)?> loadWithFallback(
    SubtitleSource first,
    Iterable<SubtitleSource> choices,
    StreamSource? video,
  ) async {
    final remaining = choices.where((s) => s.lang == first.lang ||
        (first.isPortuguese && s.isPortuguese)).toList();
    final hosts = <String>{};
    String host(SubtitleSource s) => Uri.tryParse(s.url)?.host ?? '';
    SubtitleSource? next = first;
    for (var i = 0; i < 5 && next != null; i++) {
      final sub = next;
      final text = await load(sub.url).timeout(const Duration(seconds: 6), onTimeout: () => null);
      if (text != null) return (sub, text);
      remaining.removeWhere((s) => s.url == sub.url);
      hosts.add(host(sub));
      next = pickSubtitle(remaining.where((s) => !hosts.contains(host(s))), video) ??
          pickSubtitle(remaining, video);
    }
    return null;
  }

  static void prefetch(String? urlOrPath) {
    if (urlOrPath != null) unawaited(load(urlOrPath));
  }

  static Future<String?> _load(String urlOrPath) async {
    try {
      List<int> bytes;
      if (urlOrPath.startsWith('http')) {
        final res = await client.get(Uri.parse(urlOrPath)).timeout(const Duration(seconds: 20));
        if (res.statusCode != 200) return null;
        bytes = res.bodyBytes;
      } else {
        bytes = await File(urlOrPath).readAsBytes();
      }
      String raw;
      try {
        raw = utf8.decode(bytes);
      } on FormatException {
        raw = latin1.decode(bytes); // legendas antigas em ISO-8859-1
      }
      final clean = cleanSubtitle(raw);
      return clean.contains('-->') ? clean : null;
    } catch (_) {
      return null;
    }
  }
}
