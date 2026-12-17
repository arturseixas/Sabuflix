import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../data/streams.dart';

/// Ponte no celular entre a fonte e a TV.
///
/// A TV não sabe mandar os cabeçalhos que algumas fontes exigem (Referer, Cookie,
/// User-Agent), muitas TVs DLNA não lidam bem com HTTPS, e a legenda precisa vir
/// de um endereço que a TV alcance. Então a TV pede ao celular, e o celular busca
/// na fonte, repassando pedaços (Range) sem guardar o vídeo.
class CastRelay {
  CastRelay({this.bindAddress});
  static final instance = CastRelay();

  /// Para testes: escuta só nesse endereço (ex.: loopback).
  final InternetAddress? bindAddress;

  static const _agent =
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36';

  HttpServer? _server;
  final _media = <String, _Media>{};
  final _subtitles = <String, String>{}; // token → WEBVTT limpo
  final _upstream = HttpClient()
    ..idleTimeout = const Duration(seconds: 30)
    ..connectionTimeout = const Duration(seconds: 10)
    ..autoUncompress = false;
  final _random = Random.secure();

  bool get running => _server != null;

  Future<void> _ensure() async {
    if (_server != null) return;
    final server = await HttpServer.bind(bindAddress ?? InternetAddress.anyIPv4, 0, shared: true);
    server.autoCompress = false;
    server.idleTimeout = const Duration(seconds: 60);
    server.listen(_handle, onError: (_) {});
    _server = server;
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
    _media.clear();
    _subtitles.clear();
  }

  String _token() => List.generate(12, (_) => _random.nextInt(36).toRadixString(36)).join();

  /// Endereço do celular na mesma rede da TV.
  Future<String> _hostFor(String tvHost) async {
    final bind = bindAddress;
    if (bind != null) return bind.address;
    return await localAddressFor(tvHost) ?? InternetAddress.loopbackIPv4.address;
  }

  /// Link do vídeo pela ponte. [captionUrl] vai no cabeçalho que as Samsung leem.
  Future<String> mediaUrl(StreamSource source, {required String tvHost, String? captionUrl, String? mime}) async {
    await _ensure();
    final token = _token();
    _media[token] = _Media(
      Uri.parse(source.url),
      {'User-Agent': _agent, ...source.headers},
      captionUrl,
      _mimeFor(containerOf(source)),
      forcedMime: mime,
    );
    final host = await _hostFor(tvHost);
    final base = 'http://$host:${_server!.port}';
    if (source.isHls) return '$base/h/$token/index.m3u8';
    return '$base/v/$token/video.${containerOf(source)}';
  }

  /// Legenda pela ponte. Devolve (vtt, srt): Google Cast usa VTT; TVs DLNA, SRT.
  Future<(String, String)> subtitleUrls(String vtt, {required String tvHost}) async {
    await _ensure();
    final token = _token();
    _subtitles[token] = vtt;
    final base = 'http://${await _hostFor(tvHost)}:${_server!.port}/s/$token';
    return ('$base.vtt', '$base.srt');
  }

  // ------------------------------------------------------------------ pedidos da TV

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      res.headers
        ..set('Access-Control-Allow-Origin', '*') // Google Cast exige CORS
        ..set('Access-Control-Allow-Headers', 'Range, Content-Type')
        ..set('Access-Control-Expose-Headers', 'Content-Length, Content-Range, Accept-Ranges');
      if (req.method == 'OPTIONS') {
        res.statusCode = HttpStatus.noContent;
        await res.close();
        return;
      }
      final seg = req.uri.pathSegments;
      if (seg.length >= 2 && seg[0] == 's') return await _subtitle(req, seg[1]);
      if (seg.length >= 2 && seg[0] == 'v') {
        final m = _media[seg[1]];
        if (m == null) return await _notFound(res);
        return await _proxy(req, m.url, m);
      }
      if (seg.length >= 3 && seg[0] == 'h') {
        final m = _media[seg[1]];
        if (m == null) return await _notFound(res);
        final target = seg[2] == 'index.m3u8' ? m.url : Uri.tryParse(req.uri.queryParameters['u'] ?? '');
        if (target == null) return await _notFound(res);
        if (seg[2] == 'index.m3u8' || seg[2] == 'p') return await _playlist(req, seg[1], target, m);
        return await _proxy(req, target, m, fallbackMime: 'video/mp2t'); // pedaço HLS
      }
      await _notFound(res);
    } catch (_) {
      try {
        res.statusCode = HttpStatus.badGateway;
        await res.close();
      } catch (_) {}
    }
  }

  Future<void> _notFound(HttpResponse res) async {
    res.statusCode = HttpStatus.notFound;
    await res.close();
  }

  Future<void> _subtitle(HttpRequest req, String file) async {
    final dot = file.lastIndexOf('.');
    final token = dot < 0 ? file : file.substring(0, dot);
    final vtt = _subtitles[token];
    if (vtt == null) return _notFound(req.response);
    final srt = file.endsWith('.srt');
    final body = utf8.encode(srt ? vttToSrt(vtt) : vtt);
    req.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.parse(srt ? 'application/x-subrip; charset=utf-8' : 'text/vtt; charset=utf-8')
      ..headers.contentLength = body.length;
    if (req.method != 'HEAD') req.response.add(body);
    await req.response.close();
  }

  /// Repassa o vídeo (ou um pedaço HLS) da fonte para a TV, com Range.
  ///
  /// HEAD (a TV perguntando tipo e tamanho antes de tocar) vira um GET de 1 byte
  /// na fonte: links assinados (Cloudflare R2/S3) valem só para GET e recusariam
  /// o HEAD — e a TV entenderia que o arquivo não existe.
  Future<void> _proxy(HttpRequest req, Uri target, _Media m, {String? fallbackMime}) async {
    final head = req.method == 'HEAD';
    final up = await _upstream.openUrl('GET', target);
    m.headers.forEach(up.headers.set);
    final range = req.headers.value(HttpHeaders.rangeHeader);
    if (head) {
      up.headers.set(HttpHeaders.rangeHeader, 'bytes=0-0');
    } else if (range != null) {
      up.headers.set(HttpHeaders.rangeHeader, range);
    }
    final upRes = await up.close();

    final res = req.response;
    final total = _totalSize(upRes);
    if (head && (upRes.statusCode == 200 || upRes.statusCode == 206)) {
      // Responde como se fosse o arquivo inteiro.
      res.statusCode = HttpStatus.ok;
      if (total != null) res.headers.contentLength = total;
    } else {
      res.statusCode = upRes.statusCode;
      for (final h in const [
        HttpHeaders.contentLengthHeader,
        HttpHeaders.contentRangeHeader,
        HttpHeaders.lastModifiedHeader,
      ]) {
        final v = upRes.headers.value(h);
        if (v != null) res.headers.set(h, v);
      }
    }
    res.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    res.headers.set(
      HttpHeaders.contentTypeHeader,
      // O nome exato que a TV aceita (DLNA) vale para o vídeo; os pedaços HLS seguem o próprio tipo.
      (fallbackMime == null ? m.forcedMime : null) ??
          _mime(target, upRes.headers.contentType?.mimeType, fallbackMime ?? m.mime),
    );
    // DLNA: as TVs Samsung/LG querem estes para tocar e avançar.
    res.headers
      ..set('transferMode.dlna.org', 'Streaming')
      ..set('contentFeatures.dlna.org', 'DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000');
    if (m.captionUrl != null) res.headers.set('CaptionInfo.sec', m.captionUrl!);
    if (head) {
      unawaited(upRes.drain<void>().catchError((_) {}));
      await res.close();
      return;
    }
    try {
      await upRes.pipe(res); // a TV fecha a conexão ao avançar: tudo bem
    } catch (_) {}
  }

  /// Tamanho total do arquivo: do Content-Range ("bytes 0-0/12345") ou do Content-Length.
  static int? _totalSize(HttpClientResponse r) {
    final range = r.headers.value(HttpHeaders.contentRangeHeader);
    if (range != null) {
      final total = int.tryParse(range.split('/').last.trim());
      if (total != null) return total;
    }
    return r.contentLength >= 0 && r.statusCode == 200 ? r.contentLength : null;
  }

  /// Baixa a playlist HLS e reescreve cada endereço para passar pela ponte.
  Future<void> _playlist(HttpRequest req, String token, Uri target, _Media m) async {
    final up = await _upstream.getUrl(target);
    m.headers.forEach(up.headers.set);
    final upRes = await up.close();
    final text = await upRes.transform(utf8.decoder).join();
    final res = req.response;
    if (upRes.statusCode != 200) {
      res.statusCode = upRes.statusCode;
      await res.close();
      return;
    }
    final base = 'http://${req.requestedUri.host}:${_server!.port}/h/$token';
    final body = utf8.encode(
      rewritePlaylist(text, upRes.redirects.isNotEmpty ? target.resolveUri(upRes.redirects.last.location) : target, (
        uri,
        playlist,
      ) {
        return '$base/${playlist ? 'p' : 'seg'}?u=${Uri.encodeComponent(uri.toString())}';
      }),
    );
    res
      ..statusCode = HttpStatus.ok
      ..headers.set(HttpHeaders.contentTypeHeader, 'application/vnd.apple.mpegurl')
      ..headers.contentLength = body.length
      ..add(body);
    await res.close();
  }

  /// Tipo do vídeo para a TV: pela extensão; senão o que a fonte diz, se for
  /// de vídeo; senão o que sabemos da fonte (MP4/MKV pelo nome). Errar o tipo
  /// faz a LG dizer "arquivo não reconhecido".
  static String _mime(Uri target, String? upstream, String fallback) {
    final path = target.path.toLowerCase();
    if (path.endsWith('.m3u8')) return 'application/vnd.apple.mpegurl';
    if (path.endsWith('.ts')) return 'video/mp2t';
    if (path.endsWith('.mkv')) return 'video/x-matroska';
    if (path.endsWith('.mp4') || path.endsWith('.m4v')) return 'video/mp4';
    if (path.endsWith('.webm')) return 'video/webm';
    if (path.endsWith('.avi')) return 'video/x-msvideo';
    if (upstream != null && (upstream.startsWith('video/') || upstream.contains('mpegurl'))) return upstream;
    return fallback;
  }
}

class _Media {
  _Media(this.url, this.headers, this.captionUrl, this.mime, {this.forcedMime});
  final Uri url;
  final Map<String, String> headers;
  final String? captionUrl;

  /// Tipo deduzido da fonte, para quando o servidor não diz.
  final String mime;

  /// Tipo com o nome exato que a TV aceita (DLNA): sempre ele, para bater com o DIDL.
  final String? forcedMime;
}

String _mimeFor(String container) => switch (container) {
  'mp4' => 'video/mp4',
  'm3u8' => 'application/vnd.apple.mpegurl',
  'webm' => 'video/webm',
  _ => 'video/x-matroska',
};

/// "mkv", "mp4" ou "m3u8", pelo link ou pelo nome do arquivo.
String containerOf(StreamSource s) {
  if (s.isHls) return 'm3u8';
  final path = Uri.parse(s.url).path.toLowerCase();
  final text = s.releaseText.toLowerCase();
  if (path.endsWith('.mp4') || path.endsWith('.m4v') || RegExp(r'\.mp4\b|\bmp4\b').hasMatch(text)) return 'mp4';
  if (path.endsWith('.webm')) return 'webm';
  return 'mkv';
}

/// Reescreve os endereços de uma playlist HLS (linhas e atributos URI="...")
/// com [proxy]. O segundo argumento diz se o endereço é outra playlist.
String rewritePlaylist(String text, Uri base, String Function(Uri uri, bool playlist) proxy) {
  final out = <String>[];
  var nextIsPlaylist = false;
  for (final raw in text.split(RegExp(r'\r?\n'))) {
    final line = raw.trimRight();
    if (line.startsWith('#')) {
      if (line.startsWith('#EXT-X-STREAM-INF')) nextIsPlaylist = true;
      out.add(
        line.replaceAllMapped(RegExp(r'URI="([^"]+)"'), (m) {
          final uri = base.resolve(m[1]!);
          final isPlaylist = line.startsWith('#EXT-X-MEDIA') || line.startsWith('#EXT-X-I-FRAME-STREAM-INF');
          return 'URI="${proxy(uri, isPlaylist || uri.path.toLowerCase().endsWith('.m3u8'))}"';
        }),
      );
      continue;
    }
    if (line.trim().isEmpty) {
      out.add(line);
      continue;
    }
    final uri = base.resolve(line.trim());
    out.add(proxy(uri, nextIsPlaylist || uri.path.toLowerCase().endsWith('.m3u8')));
    nextIsPlaylist = false;
  }
  return out.join('\n');
}

/// WEBVTT → SRT (TVs DLNA leem SRT).
String vttToSrt(String vtt) {
  final cues = <String>[];
  for (final block in vtt.split(RegExp(r'\n\s*\n'))) {
    final lines = block.split('\n').where((l) => l.trim().isNotEmpty).toList();
    final t = lines.indexWhere((l) => l.contains('-->'));
    if (t < 0 || t + 1 >= lines.length) continue;
    final timing = lines[t]
        .split(RegExp(r'\s+'))
        .where((p) => p == '-->' || RegExp(r'^\d{1,2}(:\d{2}){1,2}[.,]\d{1,3}$').hasMatch(p))
        .map((p) => p == '-->' ? p : _srtTime(p))
        .join(' ');
    cues.add('${cues.length + 1}\n$timing\n${lines.sublist(t + 1).join('\n')}');
  }
  return '${cues.join('\n\n')}\n';
}

String _srtTime(String t) {
  final parts = t.split(':');
  final withHours = parts.length == 2 ? ['00', ...parts] : parts;
  return withHours.join(':').replaceAll('.', ',').padLeft(12, '0');
}

/// IPv4 do celular na rede da TV (mesma faixa /24), ou o primeiro endereço local.
Future<String?> localAddressFor(String tvHost) async {
  try {
    final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false);
    final prefix = tvHost.split('.').take(3).join('.');
    String? fallback;
    for (final i in interfaces) {
      for (final a in i.addresses) {
        if (a.address.startsWith('$prefix.')) return a.address;
        final private =
            a.address.startsWith('192.168.') ||
            a.address.startsWith('10.') ||
            RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(a.address);
        if (private) fallback ??= a.address;
      }
    }
    return fallback;
  } catch (_) {
    return null;
  }
}
