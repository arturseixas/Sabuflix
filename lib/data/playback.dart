import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'addons.dart';
import 'streams.dart';

/// Onde o usuário parou num filme ou episódio.
class WatchProgress {
  const WatchProgress({required this.position, required this.duration, required this.updated});
  final Duration position;
  final Duration duration;
  final DateTime updated;

  double get fraction => duration.inMilliseconds <= 0 ? 0 : position.inMilliseconds / duration.inMilliseconds;

  /// Vale a pena retomar: passou do primeiro minuto e não está nos créditos.
  bool get resumable => position.inSeconds >= 60 && fraction < 0.93;

  Map<String, dynamic> toJson() => {
    'p': position.inMilliseconds,
    'd': duration.inMilliseconds,
    't': updated.millisecondsSinceEpoch,
  };

  static WatchProgress? fromJson(dynamic j) {
    if (j is! Map) return null;
    final p = j['p'], d = j['d'], t = j['t'];
    if (p is! int || d is! int || t is! int) return null;
    return WatchProgress(
      position: Duration(milliseconds: p),
      duration: Duration(milliseconds: d),
      updated: DateTime.fromMillisecondsSinceEpoch(t),
    );
  }
}

/// O que tocar: fontes já na ordem de tentativa e as legendas disponíveis.
class PlaybackPlan {
  const PlaybackPlan({
    required this.requested,
    required this.effective,
    required this.sources,
    required this.subtitles,
    this.verified = const {},
  });

  /// O modo que o usuário pediu e o que deu para atender (sem dublagem, cai no legendado).
  final AudioMode requested;
  final AudioMode effective;
  final List<StreamSource> sources;

  /// Legendas em português primeiro (pt-BR, depois pt-PT), depois inglês.
  final List<SubtitleSource> subtitles;

  /// Links que responderam ao teste antes de tocar.
  final Set<String> verified;

  bool get isEmpty => sources.isEmpty;
  bool get dubbedUnavailable => requested == AudioMode.dublado && effective != AudioMode.dublado;
}

/// Preferência de áudio, progresso e a escolha automática da fonte.
class Playback extends ChangeNotifier {
  Playback({AddonClient? client}) : _client = client ?? AddonClient.instance;
  static final instance = Playback();

  final AddonClient _client;

  static const _modeKey = 'sabuflix.audio_mode';
  static const _progressKey = 'sabuflix.progress';
  static const _lastEpisodeKey = 'sabuflix.last_episode';
  static const _maxProgress = 300;

  SharedPreferences? _prefs;
  AudioMode _mode = AudioMode.legendado;
  Map<String, WatchProgress> _progress = {};
  Map<String, String> _lastEpisode = {};

  AudioMode get mode => _mode;

  Future<void> load() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      _mode = AudioMode.values.asNameMap()[_prefs!.getString(_modeKey)] ?? AudioMode.legendado;
      final raw = jsonDecode(_prefs!.getString(_progressKey) ?? '{}');
      if (raw is Map) {
        _progress = {for (final e in raw.entries) '${e.key}': ?WatchProgress.fromJson(e.value)};
      }
      final last = jsonDecode(_prefs!.getString(_lastEpisodeKey) ?? '{}');
      if (last is Map) _lastEpisode = last.map((k, v) => MapEntry('$k', '$v'));
    } catch (_) {
      // Sem armazenamento: as preferências valem só nesta sessão.
    }
    notifyListeners();
  }

  void setMode(AudioMode mode) {
    if (mode == _mode) return;
    _mode = mode;
    _prefs?.setString(_modeKey, mode.name);
    notifyListeners();
  }

  // ------------------------------------------------------------------ progresso

  WatchProgress? progress(String videoId) => _progress[videoId];

  /// Último episódio aberto de uma série.
  String? lastEpisode(String seriesId) => _lastEpisode[seriesId];

  void saveProgress(String videoId, Duration position, Duration duration, {String? seriesId}) {
    if (duration.inSeconds < 1) return;
    final p = WatchProgress(position: position, duration: duration, updated: DateTime.now());
    if (p.fraction >= 0.93) {
      _progress.remove(videoId); // terminou
    } else {
      _progress[videoId] = p;
    }
    if (seriesId != null) _lastEpisode[seriesId] = videoId;
    if (_progress.length > _maxProgress) {
      final keys = _progress.keys.toList()..sort((a, b) => _progress[a]!.updated.compareTo(_progress[b]!.updated));
      for (final k in keys.take(_progress.length - _maxProgress)) {
        _progress.remove(k);
      }
    }
    _prefs?.setString(_progressKey, jsonEncode(_progress.map((k, v) => MapEntry(k, v.toJson()))));
    _prefs?.setString(_lastEpisodeKey, jsonEncode(_lastEpisode));
    notifyListeners();
  }

  // ------------------------------------------------------------------ fontes

  /// Pergunta a todos os addons em paralelo. Não espera o mais lento: passado
  /// [patience], se já há fontes, segue com elas (o resto continua chegando no
  /// cache e aparece na próxima vez). Sem nenhuma fonte, espera todos.
  Future<(List<StreamSource>, List<SubtitleSource>)> _fetch(
    String type,
    String id, {
    Duration patience = const Duration(seconds: 8),
  }) async {
    final streamAddons = [..._client.byRole(AddonRole.original), ..._client.byRole(AddonRole.dubbed)];
    final subAddons = _client.byRole(AddonRole.subtitles).toList();
    final streams = List<List<StreamSource>?>.filled(streamAddons.length, null);
    final subs = List<List<SubtitleSource>?>.filled(subAddons.length, null);
    final done = Completer<void>();
    var pending = streamAddons.length + subAddons.length;
    var patienceOver = false;

    bool hasStreams() => streams.any((l) => l != null && l.isNotEmpty);
    void check() {
      if (done.isCompleted) return;
      if (pending == 0 || (patienceOver && hasStreams())) done.complete();
    }

    for (final (i, a) in streamAddons.indexed) {
      _client.streams(a, type, id).then((l) => streams[i] = l).whenComplete(() {
        pending--;
        check();
      });
    }
    for (final (i, a) in subAddons.indexed) {
      _client.subtitles(a, type, id).then((l) => subs[i] = l).whenComplete(() {
        pending--;
        check();
      });
    }
    final timer = Timer(patience, () {
      patienceOver = true;
      check();
    });
    if (pending == 0) done.complete();
    await done.future;
    timer.cancel();
    // Na ordem dos addons (não na de chegada), para o desempate ser estável.
    return ([for (final l in streams) ...?l], sortSubtitles([for (final l in subs) ...?l]));
  }

  AddonClient get client => _client;

  /// Fontes (sem ordenar) e legendas já ordenadas de um filme ou episódio.
  Future<(List<StreamSource>, List<SubtitleSource>)> fetchAll(
    String type,
    String id, {
    Duration patience = const Duration(seconds: 8),
  }) => _fetch(type, id, patience: patience);

  /// Busca as fontes antes do clique em "Assistir", para o play ser imediato.
  void prefetch(String type, String id) => unawaited(_fetch(type, id));

  /// Todas as versões, na ordem da escolha automática (para a lista de versões).
  Future<List<StreamSource>> versions(String type, String id, AudioMode mode, {bool indianTitle = false}) async {
    final (all, _) = await _fetch(type, id);
    return rankSources(all, _effective(all, mode), indianTitle: indianTitle);
  }

  AudioMode _effective(List<StreamSource> all, AudioMode mode) =>
      mode == AudioMode.dublado && !all.any((s) => s.fromDubbedAddon || s.hasPortugueseAudio)
      ? AudioMode.legendado
      : mode;

  /// Monta o plano de reprodução: ordena as fontes, testa as melhores em paralelo
  /// e coloca na frente a primeira que respondeu. Se [preferred] vier (escolha
  /// manual), ela vai primeiro e as outras ficam de reserva.
  Future<PlaybackPlan> resolve(
    String type,
    String id, {
    AudioMode? mode,
    StreamSource? preferred,
    bool indianTitle = false,
  }) async {
    final requested = mode ?? _mode;
    final (all, subtitles) = await _fetch(type, id);
    final effective = _effective(all, requested);
    var ranked = rankSources(all, effective, indianTitle: indianTitle);

    if (preferred != null) {
      ranked = [preferred, ...ranked.where((s) => s != preferred)];
      return PlaybackPlan(requested: requested, effective: effective, sources: ranked, subtitles: subtitles);
    }

    // Testa em lotes de 6, em paralelo, até achar uma que responda.
    final verified = <String>{};
    final failed = <StreamSource>[];
    StreamSource? first;
    for (var i = 0; i < ranked.length && i < 24 && first == null; i += 6) {
      final batch = ranked.skip(i).take(6).toList();
      final probes = {for (final s in batch) s: _client.probe(s)};
      for (final s in batch) {
        if (await probes[s]!) {
          first = s;
          verified.add(s.url);
          break;
        }
        failed.add(s);
      }
    }
    // Links que falharam no teste vão para o fim (o teste pode errar), não somem.
    final ordered = [?first, ...ranked.where((s) => s != first && !failed.contains(s)), ...failed];
    return PlaybackPlan(
      requested: requested,
      effective: effective,
      sources: ordered,
      subtitles: subtitles,
      verified: verified,
    );
  }
}

/// Português do Brasil, português, inglês; o resto é descartado.
List<SubtitleSource> sortSubtitles(Iterable<SubtitleSource> subs) {
  int rank(SubtitleSource s) {
    if (s.isBrazilian) return 0;
    if (s.isPortuguese) return 1;
    final l = s.lang.toLowerCase();
    if (l == 'eng' || l == 'en') return 2;
    return 9;
  }

  final seen = <String>{};
  final list = subs.where((s) => rank(s) < 9 && seen.add(s.url)).toList();
  final indexed = list.asMap().entries.toList()
    ..sort((a, b) {
      final c = rank(a.value).compareTo(rank(b.value));
      return c != 0 ? c : a.key.compareTo(b.key);
    });
  return indexed.map((e) => e.value).toList();
}
