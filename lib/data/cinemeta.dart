import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';

class CinemetaException implements Exception {
  CinemetaException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Cliente do addon Cinemeta (protocolo de addons do Stremio).
///
/// Endpoints usados:
///   /manifest.json
///   /catalog/{type}/{id}[/{extra}].json   (extra = genre=..&search=..&skip=..)
///   /meta/{type}/{id}.json
class Cinemeta {
  Cinemeta({http.Client? client, this.baseUrl = 'https://v3-cinemeta.strem.io'}) : _client = client ?? http.Client();

  static final instance = Cinemeta();

  final String baseUrl;
  final http.Client _client;
  final _cache = <String, Future<dynamic>>{};

  Manifest? _manifest;
  Manifest get manifest => _manifest ?? Manifest.fallback;

  Future<Manifest> loadManifest() async {
    if (_manifest != null) return _manifest!;
    try {
      final json = await _get('$baseUrl/manifest.json');
      final m = Manifest.fromJson(json as Map<String, dynamic>);
      if (m.catalogs.isNotEmpty) _manifest = m;
    } catch (_) {
      // Segue com o manifesto embutido; os catálogos dirão se a rede falhou.
    }
    return manifest;
  }

  Future<List<MetaPreview>> catalog(String type, String id, {String? genre, String? search, int skip = 0}) async {
    final extra = <String>[
      if (genre != null) 'genre=${Uri.encodeComponent(genre)}',
      if (search != null) 'search=${Uri.encodeComponent(search)}',
      if (skip > 0) 'skip=$skip',
    ].join('&');
    final url = extra.isEmpty ? '$baseUrl/catalog/$type/$id.json' : '$baseUrl/catalog/$type/$id/$extra.json';
    final json = await _get(url);
    final metas = (json is Map && json['metas'] is List) ? json['metas'] as List : const [];
    return metas
        .whereType<Map<String, dynamic>>()
        .map(MetaPreview.fromJson)
        .where((m) => m.id.isNotEmpty)
        .map((m) => m.type == type ? m : MetaPreview.fromJson({...m.toJson(), 'type': type}))
        .toList();
  }

  Future<List<MetaPreview>> search(String type, String query) => catalog(type, 'top', search: query);

  Future<MetaDetail> meta(String type, String id) async {
    final json = await _get('$baseUrl/meta/$type/$id.json');
    final meta = json is Map ? json['meta'] : null;
    if (meta is! Map<String, dynamic>) throw CinemetaException('Título não encontrado.');
    return MetaDetail.fromJson({'type': type, ...meta});
  }

  Future<dynamic> _get(String url) {
    return _cache.putIfAbsent(url, () async {
      try {
        final res = await _client.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
        if (res.statusCode != 200) {
          throw CinemetaException('O Cinemeta respondeu ${res.statusCode}.');
        }
        return jsonDecode(utf8.decode(res.bodyBytes));
      } on CinemetaException {
        _cache.remove(url);
        rethrow;
      } on TimeoutException {
        _cache.remove(url);
        throw CinemetaException('A conexão demorou demais. Verifique sua internet.');
      } catch (e) {
        _cache.remove(url);
        throw CinemetaException('Sem conexão com o catálogo. Verifique sua internet.');
      }
    });
  }

  void clearCache() => _cache.clear();
}
