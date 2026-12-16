import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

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
  static const defaults = [
    // Fontes no idioma original (configurado para 2160p, 1080p e 720p, do maior para o menor).
    Addon(
      id: 'hdhub',
      role: AddonRole.original,
      manifestUrl: 'https://hdhub.thevolecitor.qzz.io/eyJ0b3Jib3giOiJ1bnNldCIsInF1YWxpdGllcyI6IjIxNjBwLDEwODBwLDcyMHAiLCJzb3J0IjoiZGVzYyJ9/manifest.json',
    ),
    // Mais fontes no idioma original (PenguPlay: vários provedores, inclusive HLS).
    Addon(id: 'penguplay', role: AddonRole.original, manifestUrl: _pengu),
    // Fontes dubladas em português.
    Addon(
      id: 'froststream',
      role: AddonRole.dubbed,
      manifestUrl: 'https://froststream.cc/usr_f61423de104107a1ef57/manifest.json',
    ),
    // Legendas: OpenSubtitles (oficial do Stremio) e as do PenguPlay.
    Addon(
      id: 'opensubtitles',
      role: AddonRole.subtitles,
      manifestUrl: 'https://opensubtitles-v3.strem.io/manifest.json',
    ),
    Addon(id: 'penguplay-subs', role: AddonRole.subtitles, manifestUrl: _pengu),
  ];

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
  AddonClient({http.Client? client, this.addons = Addon.defaults}) : _client = client ?? http.Client();

  static final instance = AddonClient();

  final List<Addon> addons;
  final http.Client _client;
  final _manifests = <String, Future<AddonManifest?>>{};
  final _cache = <String, (DateTime, Future<dynamic>)>{};

  /// Links assinados das fontes expiram em poucas horas; a lista vale por pouco tempo.
  static const _ttl = Duration(minutes: 20);

  Iterable<Addon> byRole(AddonRole role) => addons.where((a) => a.role == role);

  Future<AddonManifest?> manifest(Addon addon) => _manifests.putIfAbsent(addon.id, () async {
    try {
      final json = await _getJson(addon.manifestUrl, cache: false);
      if (json is Map<String, dynamic> && json['resources'] != null) return AddonManifest.fromJson(json);
    } catch (_) {}
    _manifests.remove(addon.id); // tenta de novo na próxima vez
    return null;
  });

  /// O manifesto evita pedidos inúteis; se ele não carregar, pergunta mesmo assim.
  Future<bool> _supports(Addon addon, String resource, String type, String id) async {
    final m = await manifest(addon);
    return m == null || m.supports(resource, type, id);
  }

  /// Fontes tocáveis de um addon. Nunca lança: addon fora do ar vira lista vazia.
  Future<List<StreamSource>> streams(Addon addon, String type, String id) async {
    try {
      if (!await _supports(addon, 'stream', type, id)) return const [];
      final json = await _getJson('${addon.baseUrl}/stream/$type/${Uri.encodeComponent(id)}.json');
      final list = json is Map && json['streams'] is List ? json['streams'] as List : const [];
      return list
          .whereType<Map<String, dynamic>>()
          .map((j) => StreamSource.fromJson(j, addonId: addon.id, dubbed: addon.role == AddonRole.dubbed))
          .whereType<StreamSource>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<SubtitleSource>> subtitles(Addon addon, String type, String id) async {
    try {
      if (!await _supports(addon, 'subtitles', type, id)) return const [];
      final json = await _getJson('${addon.baseUrl}/subtitles/$type/${Uri.encodeComponent(id)}.json');
      final list = json is Map && json['subtitles'] is List ? json['subtitles'] as List : const [];
      return list.map(SubtitleSource.fromJson).whereType<SubtitleSource>().toList();
    } catch (_) {
      return const [];
    }
  }

  Future<dynamic> _getJson(String url, {bool cache = true}) {
    final hit = _cache[url];
    if (cache && hit != null && DateTime.now().difference(hit.$1) < _ttl) return hit.$2;
    final future = () async {
      // Alguns addons demoram (o PenguPlay leva até ~40 s em séries); quem espera é o _fetch.
      final res = await _client.get(Uri.parse(url)).timeout(const Duration(seconds: 60));
      if (res.statusCode != 200) throw http.ClientException('HTTP ${res.statusCode}', Uri.parse(url));
      return jsonDecode(utf8.decode(res.bodyBytes));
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
    StreamSubscription<List<int>>? sub;
    final sw = Stopwatch()..start();
    try {
      final req = http.Request('GET', Uri.parse(s.url))
        ..followRedirects = true
        ..maxRedirects = 8
        ..headers.addAll({'Range': 'bytes=0-1', ...s.headers});
      final res = await _client.send(req).timeout(timeout);
      sub = res.stream.listen(null, onError: (_) {});
      if (res.statusCode != 200 && res.statusCode != 206) return const LinkCheck.dead();
      final type = (res.headers['content-type'] ?? '').toLowerCase();
      final hls = s.isAdaptive || type.contains('mpegurl') || type.contains('dash');
      if (type.contains('text/html') || type.contains('application/json') || (type.contains('xml') && !hls)) {
        return const LinkCheck.dead();
      }
      int? size;
      final range = res.headers['content-range'];
      if (res.statusCode == 206 && range != null) {
        size = int.tryParse(range.split('/').last.trim());
      } else if (res.statusCode == 200) {
        size = int.tryParse(res.headers['content-length'] ?? '');
      }
      return LinkCheck(ok: true, sizeBytes: size != null && size > 1024 ? size : null, hls: hls, latency: sw.elapsed);
    } catch (_) {
      return const LinkCheck.dead();
    } finally {
      unawaited(sub?.cancel());
    }
  }
}

/// Resultado do teste de um link.
class LinkCheck {
  const LinkCheck({required this.ok, this.sizeBytes, this.hls = false, this.latency = Duration.zero});
  const LinkCheck.dead() : ok = false, sizeBytes = null, hls = false, latency = Duration.zero;
  final bool ok;
  final int? sizeBytes;
  final bool hls;

  /// Tempo até o servidor começar a responder.
  final Duration latency;
}
