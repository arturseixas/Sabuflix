import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'cinemeta.dart';
import 'streams.dart';

/// Papel de cada addon no app. O usuário não vê addons: vê "Legendado" e "Dublado".
enum AddonRole { original, dubbed, subtitles }

/// Um addon no formato do Stremio, identificado pela URL do manifesto.
class Addon {
  const Addon({required this.id, required this.manifestUrl, required this.role});
  final String id;
  final String manifestUrl;
  final AddonRole role;

  String get baseUrl => manifestUrl.replaceFirst(RegExp(r'/manifest\.json$'), '');

  /// Addons usados pelo app.
  static const _animeManifest = 'https://animesfhd.org/stremio/manifest.json';

  static const defaults = [
    // Fontes no idioma original (configurado para 2160p, 1080p e 720p, do maior para o menor).
    Addon(
      id: 'hdhub',
      role: AddonRole.original,
      manifestUrl: 'https://hdhub.thevolecitor.qzz.io/eyJ0b3Jib3giOiJ1bnNldCIsInF1YWxpdGllcyI6IjIxNjBwLDEwODBwLDcyMHAiLCJzb3J0IjoiZGVzYyJ9/manifest.json',
    ),
    // Mais fontes no idioma original (PenguPlay: vários provedores, inclusive HLS).
    Addon(id: 'penguplay', role: AddonRole.original, manifestUrl: _pengu),
    // PlavioHD: vários provedores por título, com idioma em cada fonte.
    Addon(id: 'plavio', role: AddonRole.original, manifestUrl: _plavio),
    // Nuvibox (qualidades 2160p a 480p, maior taxa de bits primeiro).
    Addon(
      id: 'nuvibox',
      role: AddonRole.original,
      manifestUrl: 'https://m.nuvibox.workers.dev/c/qualities=1080p,2160p,480p,720p|sort=bitrate_desc/manifest.json',
    ),
    // Archive.org: filmes em domínio público (clássicos). Extras como trailers são filtrados.
    Addon(
      id: 'archive',
      role: AddonRole.original,
      manifestUrl: 'https://dev.nebulawp.org/stremio/archive.org-addon/manifest.json',
    ),
    Addon(id: 'showbox', role: AddonRole.original, manifestUrl: 'https://showbox.codiv.dpdns.org/manifest.json'),
    Addon(id: 'omnistream', role: AddonRole.original, manifestUrl: 'https://omnistream.rolbol.workers.dev/manifest.json'),
    // A busca é compartilhada, mas as duas edições têm IDs e áudios distintos.
    Addon(id: 'animesfhd-sub', role: AddonRole.original, manifestUrl: _animeManifest),
    // Fontes dubladas em português.
    Addon(id: 'animesfhd', role: AddonRole.dubbed, manifestUrl: _animeManifest),
    Addon(
      id: 'froststream',
      role: AddonRole.dubbed,
      manifestUrl: 'https://froststream.cc/usr_f61423de104107a1ef57/manifest.json',
    ),
    // Legendas: OpenSubtitles PRO (pt-BR, pt-PT e inglês; sem IA; diz o lançamento de
    // cada legenda) e, de reserva, as do PenguPlay.
    Addon(
      id: 'opensubtitles-pro',
      role: AddonRole.subtitles,
      manifestUrl: 'https://opensubtitlesv3-pro.dexter21767.com/eyJsYW5ncyI6WyJwb3J0dWd1ZXNlLWJyIiwicG9ydHVndWVzZSIsImVuZ2xpc2giXSwic291cmNlIjoiYWxsIiwiYWlUcmFuc2xhdGVkIjpmYWxzZSwiYXV0b0FkanVzdG1lbnQiOnRydWV9/manifest.json',
    ),
    Addon(id: 'penguplay-subs', role: AddonRole.subtitles, manifestUrl: _pengu),
    Addon(id: 'plavio-subs', role: AddonRole.subtitles, manifestUrl: _plavio),
  ];

  static const _plavio = 'https://hd.plavio.site/u/6ht-ln3govQJW58MMHgqLg/manifest.json';

  static const _pengu =
      'https://pengu.uk/zbdBBSwMxEAXg_5JzpbullNqbWtEVLEIpiJcwm4zdabKZ7WSzWMX_Lgotkvb4vuG9w3ypyEkM6qlrbJNqtVAc1Oiokw6N85jpgFtoeSCM2eEPa_64xNEKDecNkiSc70Pn4YCSM1lPwZ3rO8Q-U0MBd3w4qmDUk3JW_M9lMT9lSxFqj9qSoDltQeob3bPDoBZqXYXizktbbavXp_lytVk9Dt2yvN88TPe7faXfdPd868L1VclqpHpq8ZPD7-duWhQyMF4D6xdIntX3Dw/manifest.json';
}

/// O que o manifesto de um addon diz que ele atende.
class AddonManifest {
  const AddonManifest({this.resources = const {}, this.types = const {}, this.idPrefixes});

  /// recurso → (tipos, prefixos) quando o manifesto detalha por recurso.
  final Map<String, (Set<String>?, List<String>?)> resources;
  final Set<String> types;
  final List<String>? idPrefixes;

  factory AddonManifest.fromJson(Map<String, dynamic> j) {
    Set<String> strSet(dynamic v) => v is List ? v.map((e) => '$e').toSet() : <String>{};
    List<String>? strList(dynamic v) => v is List ? v.map((e) => '$e').toList() : null;
    final resources = <String, (Set<String>?, List<String>?)>{};
    if (j['resources'] is List) {
      for (final r in j['resources'] as List) {
        if (r is String) {
          resources[r] = (null, null);
        } else if (r is Map && r['name'] is String) {
          resources[r['name'] as String] = (r['types'] is List ? strSet(r['types']) : null, strList(r['idPrefixes']));
        }
      }
    }
    return AddonManifest(resources: resources, types: strSet(j['types']), idPrefixes: strList(j['idPrefixes']));
  }

  bool supports(String resource, String type, String id) {
    final r = resources[resource];
    if (r == null) return false;
    final types = r.$1 ?? this.types;
    if (types.isNotEmpty && !types.contains(type)) return false;
    final prefixes = r.$2 ?? idPrefixes;
    if (prefixes != null && prefixes.isNotEmpty && !prefixes.any(id.startsWith)) return false;
    return true;
  }
}

/// Cliente dos addons de fontes e legendas.
///
/// Endpoints do protocolo:
///   /manifest.json
///   /stream/{type}/{id}.json      → { streams: [...] }
///   /subtitles/{type}/{id}.json   → { subtitles: [...] }
/// Para episódios, o id é "tt0903747:1:1" (série:temporada:episódio).
class AddonClient {
  AddonClient({http.Client? client, this.addons = Addon.defaults, this.disk, this.catalog}) : _client = client ?? _fastClient();

  final Cinemeta? catalog;
  static final instance = AddonClient();

  /// Conexões ficam abertas por 2 min: o pedido do play reaproveita o TLS já
  /// negociado ao abrir o app/página (economiza 1-2 idas e voltas por servidor).
  static http.Client _fastClient() => IOClient(
    HttpClient()
      ..idleTimeout = const Duration(seconds: 120)
      // Sem limite de conexões por servidor: atrás de proxy/VPN todas contam como
      // um só servidor, e conexões ociosas travariam os pedidos seguintes.
      ..connectionTimeout = const Duration(seconds: 8),
  );

  final List<Addon> addons;
  final http.Client _client;

  /// Respostas guardadas no aparelho (sobrevivem a fechar o app).
  ResponseCache? disk;
  final _manifests = <String, AddonManifest?>{};
  final _manifestLoads = <String, Future<AddonManifest?>>{};
  final _cache = <String, (DateTime, Future<dynamic>)>{};

  /// Links assinados das fontes expiram em poucas horas; a lista vale por pouco tempo.
  static const _ttl = Duration(minutes: 20);

  /// Esperas entre novas tentativas quando o addon responde 502/503/504.
  List<Duration> retryDelays = const [Duration(milliseconds: 600), Duration(milliseconds: 1500), Duration(seconds: 3)];

  /// Lista guardada no aparelho ainda serve para começar (os links são testados antes).
  static const diskTtl = Duration(hours: 6);

  Iterable<Addon> byRole(AddonRole role) => addons.where((a) => a.role == role);

  Future<AddonManifest?> manifest(Addon addon) => _manifestLoads.putIfAbsent(addon.id, () async {
    try {
      final json = await _getJson(addon.manifestUrl, cache: false);
      if (json is Map<String, dynamic> && json['resources'] != null) {
        return _manifests[addon.id] = AddonManifest.fromJson(json);
      }
    } catch (_) {}
    _manifestLoads.remove(addon.id); // tenta de novo na próxima vez
    return null;
  });

  /// Abre as conexões com todos os addons (e lê os manifestos) antes de precisar.
  void warmUp() {
    for (final a in addons) {
      unawaited(manifest(a));
    }
  }

  /// O manifesto evita pedidos inúteis, mas nunca segura o pedido: se ainda não
  /// chegou, pergunta mesmo assim (e ele carrega em paralelo).
  bool _supports(Addon addon, String resource, String type, String id) {
    final m = _manifests[addon.id];
    if (m == null) {
      unawaited(manifest(addon));
      return true;
    }
    return m.supports(resource, type, id);
  }

  String _streamUrl(Addon a, String type, String id) => '${a.baseUrl}/stream/$type/${Uri.encodeComponent(id)}.json';
  String _subsUrl(Addon a, String type, String id) => '${a.baseUrl}/subtitles/$type/${Uri.encodeComponent(id)}.json';

  List<StreamSource> _parseStreams(dynamic json, Addon addon) {
    final list = json is Map && json['streams'] is List ? json['streams'] as List : const [];
    return list
        .whereType<Map<String, dynamic>>()
        .where((j) {
          if (addon.manifestUrl != Addon._animeManifest) return true;
          final label = (j['title'] ?? '').toString().toLowerCase();
          return !label.contains(addon.role == AddonRole.dubbed ? 'legendad' : 'dublad');
        })
        .map((j) => StreamSource.fromJson(j, addonId: addon.id, dubbed: addon.role == AddonRole.dubbed))
        .whereType<StreamSource>()
        .toList();
  }

  List<SubtitleSource> _parseSubs(dynamic json) {
    final list = json is Map && json['subtitles'] is List ? json['subtitles'] as List : const [];
    return list.map(SubtitleSource.fromJson).whereType<SubtitleSource>().toList();
  }

  /// Fontes guardadas no aparelho (até [diskTtl]), para começar sem esperar a rede.
  List<StreamSource>? cachedStreams(Addon addon, String type, String id) {
    final hit = disk?.get(_streamUrl(addon, type, id), diskTtl);
    return hit == null
        ? null
        : _parseStreams(
            hit,
            addon,
          ).where((s) => s.matchesEpisode(id) && !(addon.id == 'archive' && s.looksLikeExtra)).toList();
  }

  List<SubtitleSource>? cachedSubtitles(Addon addon, String type, String id) {
    final hit = disk?.get(_subsUrl(addon, type, id), const Duration(days: 3));
    return hit == null ? null : _parseSubs(hit);
  }

  // O catálogo do AnimesFHD usa IDs próprios até para episódios.
  Future<String?> _animeId(Addon addon, String type, String id) async {
    final parts = id.split(':');
    if (!parts.first.startsWith('tt') || (type == 'series' && parts.length != 3)) return null;
    final title = (await (catalog ?? Cinemeta.instance).meta(type, parts.first)).preview;
    if (!title.genres.any((g) => const {'animation', 'anime', 'animação'}.contains(g.toLowerCase()))) return null;
    final category = type == 'series' ? 'afhd-populares' : 'afhd-filmes';
    final query = Uri.encodeComponent(title.name);
    final result = await _getJson('${addon.baseUrl}/catalog/$type/$category/search=$query.json');
    String key(String name) => name.toLowerCase().replaceAll(RegExp(r'[\s:.-]+'), '');
    final dubbed = RegExp(r'\s*\(dublad[oa]\)$', caseSensitive: false);
    final subbed = RegExp(r'\s*\(legendad[oa]\)$', caseSensitive: false);
    final matches = (result['metas'] as List).whereType<Map>().where((m) {
      final name = m['name'] as String? ?? '';
      if (m['type'] != type || dubbed.hasMatch(name) != (addon.role == AddonRole.dubbed)) return false;
      return key(name.replaceFirst(dubbed, '').replaceFirst(subbed, '')) == key(title.name);
    });
    if (matches.length != 1) return null;
    final ref = matches.single['id'] as String;
    if (!ref.startsWith('afhd:')) return null;
    if (type == 'movie') return ref;
    final detail = await _getJson('${addon.baseUrl}/meta/series/${Uri.encodeComponent(ref)}.json');
    for (final video in (detail['meta']['videos'] as List).whereType<Map>()) {
      if (video['season'].toString() == parts[1] && video['episode'].toString() == parts[2]) {
        return video['id'] as String?;
      }
    }
    return null;
  }

  /// Fontes tocáveis de um addon. Nunca lança: addon fora do ar vira lista vazia.
  Future<List<StreamSource>> streams(Addon addon, String type, String id) async {
    try {
      final ref = addon.manifestUrl == Addon._animeManifest
          ? await _animeId(addon, type, id).timeout(const Duration(seconds: 6))
          : id;
      if (ref == null || !_supports(addon, 'stream', type, ref)) return const [];
      final list = _parseStreams(await _getJson(_streamUrl(addon, type, ref), persist: true), addon);
      return list.where((s) => s.matchesEpisode(id) && !(addon.id == 'archive' && s.looksLikeExtra)).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<SubtitleSource>> subtitles(Addon addon, String type, String id) async {
    try {
      if (!_supports(addon, 'subtitles', type, id)) return const [];
      return _parseSubs(await _getJson(_subsUrl(addon, type, id), persist: true));
    } catch (_) {
      return const [];
    }
  }

  Future<dynamic> _getJson(String url, {bool cache = true, bool persist = false}) {
    final hit = _cache[url];
    if (cache && hit != null && DateTime.now().difference(hit.$1) < _ttl) return hit.$2;
    final future = () async {
      // Alguns addons demoram (o PenguPlay leva até ~40 s em séries); quem decide
      // quanto esperar é o leitor de fontes, não este pedido.
      var res = await _client.get(Uri.parse(url)).timeout(const Duration(seconds: 60));
      // 502/503/504: o addon (ou o servidor por trás dele) ainda está buscando; o
      // OpenSubtitles PRO faz isso na primeira consulta de cada título. Tenta de novo.
      for (final wait in retryDelays) {
        if (res.statusCode < 502 || res.statusCode > 504) break;
        await Future<void>.delayed(wait);
        res = await _client.get(Uri.parse(url)).timeout(const Duration(seconds: 60));
      }
      if (res.statusCode != 200) throw http.ClientException('HTTP ${res.statusCode}', Uri.parse(url));
      final body = utf8.decode(res.bodyBytes);
      final json = jsonDecode(body);
      if (persist) disk?.put(url, body);
      return json;
    }();
    if (cache) {
      _cache[url] = (DateTime.now(), future);
      future.catchError((_) {
        _cache.remove(url);
        return null;
      });
    }
    return future;
  }

  /// Confere se o link responde com vídeo, pedindo só o primeiro byte.
  /// Pega links expirados (403), removidos (404) e páginas HTML no lugar do arquivo.
  Future<bool> probe(StreamSource s, {Duration timeout = const Duration(seconds: 6)}) async =>
      (await inspect(s, timeout: timeout)).ok;

  final _checks = <String, (DateTime, Future<LinkCheck>)>{};
  static const _checkTtl = Duration(minutes: 5);

  /// Como [probe], mas também devolve o tamanho real do arquivo (do Content-Range),
  /// se o link é streaming em pedaços (HLS/DASH) e quanto o servidor demorou a
  /// responder. O resultado fica guardado por alguns minutos: o teste feito ao
  /// abrir a página do título é reaproveitado no play e nos downloads.
  Future<LinkCheck> inspect(StreamSource s, {Duration timeout = const Duration(seconds: 6)}) {
    final hit = _checks[s.url];
    if (hit != null && DateTime.now().difference(hit.$1) < _checkTtl) return hit.$2;
    final future = _inspect(s, timeout);
    _checks[s.url] = (DateTime.now(), future);
    return future;
  }

  Future<LinkCheck> _inspect(StreamSource s, Duration timeout) async {
    final sw = Stopwatch()..start();
    try {
      final req = http.Request('GET', Uri.parse(s.url))
        ..followRedirects = true
        ..maxRedirects = 8
        ..headers.addAll({'Range': 'bytes=0-15', ...s.headers});
      final res = await _client.send(req).timeout(timeout);
      if (res.statusCode != 200 && res.statusCode != 206) {
        unawaited(res.stream.listen(null, onError: (_) {}).cancel());
        return const LinkCheck.dead();
      }
      // Os primeiros bytes dizem o que é de verdade (playlist HLS servida como .txt, página HTML…).
      List<int> head;
      try {
        final remaining = timeout - sw.elapsed;
        // O mesmo prazo vale para os cabeçalhos e o primeiro bloco do corpo.
        head = await res.stream.first.timeout(remaining);
      } catch (_) {
        return const LinkCheck.dead();
      }
      final start = String.fromCharCodes(head.take(16)).trimLeft();
      final type = (res.headers['content-type'] ?? '').toLowerCase();
      final hls = s.isAdaptive || type.contains('mpegurl') || type.contains('dash') || start.startsWith('#EXTM3U');
      final htmlBody = start.startsWith('<!DOCTYPE') || start.startsWith('<html') || start.startsWith('{');
      if (type.contains('text/html') || type.contains('application/json') || (type.contains('xml') && !hls)) {
        return const LinkCheck.dead();
      }
      if (htmlBody && !hls) return const LinkCheck.dead();
      int? size;
      final range = res.headers['content-range'];
      if (res.statusCode == 206 && range != null) {
        size = int.tryParse(range.split('/').last.trim());
      } else if (res.statusCode == 200) {
        size = int.tryParse(res.headers['content-length'] ?? '');
      }
      return LinkCheck(
        ok: true,
        sizeBytes: !hls && size != null && size > 1024 ? size : null,
        hls: hls,
        acceptsRanges: !hls &&
            res.statusCode == 206 &&
            range != null &&
            RegExp(r'^bytes 0-15/[0-9]+$', caseSensitive: false).hasMatch(range.trim()) &&
            const {null, 'identity'}.contains(res.headers['content-encoding']),
        latency: sw.elapsed,
      );
    } catch (_) {
      return const LinkCheck.dead();
    }
  }
}

/// Resultado do teste de um link.
class LinkCheck {
  const LinkCheck({required this.ok, this.sizeBytes, this.hls = false, this.acceptsRanges = false, this.latency = Duration.zero});
  const LinkCheck.dead() : ok = false, sizeBytes = null, hls = false, acceptsRanges = false, latency = Duration.zero;
  final bool ok;
  final int? sizeBytes;
  final bool hls;
  final bool acceptsRanges;

  /// Tempo até o servidor começar a responder.
  final Duration latency;
}

/// Respostas dos addons guardadas num arquivo do app, com as mais recentes no fim.
class ResponseCache {
  ResponseCache._(this._file, this._entries);

  /// Para testes: só em memória.
  ResponseCache.memory() : _file = null, _entries = LinkedHashMap();

  static const _max = 150;
  final File? _file;
  final LinkedHashMap<String, (int, String)> _entries;
  Timer? _write;

  static Future<ResponseCache> open(String path) async {
    final LinkedHashMap<String, (int, String)> entries = LinkedHashMap();
    final file = File(path);
    try {
      if (file.existsSync()) {
        final raw = jsonDecode(await file.readAsString());
        if (raw is Map) {
          raw.forEach((k, v) {
            if (v is List && v.length == 2 && v[0] is int && v[1] is String) {
              entries['$k'] = (v[0] as int, v[1] as String);
            }
          });
        }
      }
    } catch (_) {}
    return ResponseCache._(file, entries);
  }

  /// O JSON guardado para [url], se tiver menos de [maxAge].
  dynamic get(String url, Duration maxAge) {
    final e = _entries[url];
    if (e == null) return null;
    if (DateTime.now().millisecondsSinceEpoch - e.$1 > maxAge.inMilliseconds) return null;
    try {
      return jsonDecode(e.$2);
    } catch (_) {
      return null;
    }
  }

  void put(String url, String body) {
    _entries.remove(url);
    _entries[url] = (DateTime.now().millisecondsSinceEpoch, body);
    while (_entries.length > _max) {
      _entries.remove(_entries.keys.first);
    }
    final file = _file;
    if (file == null) return;
    _write?.cancel();
    _write = Timer(const Duration(seconds: 2), () {
      final json = jsonEncode({
        for (final e in _entries.entries) e.key: [e.value.$1, e.value.$2],
      });
      file.writeAsString(json).catchError((_) => file);
    });
  }
}
