import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'addons.dart';
import 'models.dart';
import 'streams.dart';
import 'subtitles.dart';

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

/// Um filme ou episódio no histórico: até onde foi, se terminou, e de que título é.
/// Alimenta "Continuar assistindo", a recomendação e a sincronização da conta.
class WatchEntry {
  const WatchEntry({
    required this.videoId,
    required this.meta,
    required this.position,
    required this.duration,
    required this.finished,
    required this.updated,
  });

  final String videoId;

  /// O filme, ou a série do episódio.
  final MetaPreview meta;
  final Duration position;
  final Duration duration;
  final bool finished;
  final DateTime updated;

  String get metaId => meta.id;
  bool get isEpisode => videoId.contains(':');
  double get fraction =>
      finished ? 1 : (duration.inMilliseconds <= 0 ? 0 : position.inMilliseconds / duration.inMilliseconds);

  /// Episódio reconstruído do id ("tt0903747:1:2"), para tocar direto.
  Episode? get episode {
    final p = videoId.split(':');
    if (p.length < 3) return null;
    final season = int.tryParse(p[1]), number = int.tryParse(p[2]);
    if (season == null || number == null) return null;
    return Episode(id: videoId, season: season, number: number, title: 'Episódio $number');
  }

  Map<String, dynamic> toJson() => {
    'v': videoId,
    'm': meta.toJson(),
    'p': position.inMilliseconds,
    'd': duration.inMilliseconds,
    'f': finished,
    't': updated.millisecondsSinceEpoch,
  };

  static WatchEntry? fromJson(dynamic j) {
    if (j is! Map || j['v'] is! String || j['m'] is! Map) return null;
    return WatchEntry(
      videoId: j['v'] as String,
      meta: MetaPreview.fromJson(Map<String, dynamic>.from(j['m'] as Map)),
      position: Duration(milliseconds: (j['p'] as num?)?.toInt() ?? 0),
      duration: Duration(milliseconds: (j['d'] as num?)?.toInt() ?? 0),
      finished: j['f'] == true,
      updated: DateTime.fromMillisecondsSinceEpoch((j['t'] as num?)?.toInt() ?? 0),
    );
  }
}

/// O que tocar: fontes já na ordem de tentativa e as legendas disponíveis.
class PlaybackPlan {
  PlaybackPlan({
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

  /// Avisa o player quando chegam legendas novas depois que o plano saiu.
  final subtitleUpdates = ValueNotifier<int>(0);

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
  static const _historyKey = 'sabuflix.history';
  static const _maxHistory = 500;
  static const _maxProgress = 300;

  SharedPreferences? _prefs;
  AudioMode _mode = AudioMode.legendado;
  Map<String, WatchProgress> _progress = {};
  Map<String, String> _lastEpisode = {};
  Map<String, WatchEntry> _history = {};

  AudioMode get mode => _mode;

  Future<void> load() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      _mode = AudioMode.values.asNameMap()[_prefs!.getString(_modeKey)] ?? AudioMode.legendado;
      final raw = jsonDecode(_prefs!.getString(_progressKey) ?? '{}');
      if (raw is Map) {
        _progress = {for (final e in raw.entries) '${e.key}': ?WatchProgress.fromJson(e.value)};
      }
      final hist = jsonDecode(_prefs!.getString(_historyKey) ?? '[]');
      if (hist is List) {
        _history = {for (final e in hist.map(WatchEntry.fromJson).whereType<WatchEntry>()) e.videoId: e};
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

  void saveProgress(String videoId, Duration position, Duration duration, {String? seriesId, MetaPreview? meta}) {
    if (duration.inSeconds < 1) return;
    final p = WatchProgress(position: position, duration: duration, updated: DateTime.now());
    final finished = p.fraction >= 0.93;
    if (finished) {
      _progress.remove(videoId); // terminou
    } else {
      _progress[videoId] = p;
    }
    if (seriesId != null) _lastEpisode[seriesId] = videoId;
    if (meta != null) {
      final before = _history[videoId];
      _history[videoId] = WatchEntry(
        videoId: videoId,
        meta: meta,
        position: position,
        duration: duration,
        finished: finished || (before?.finished ?? false), // terminou uma vez: conta para o gosto
        updated: p.updated,
      );
    }
    _trim();
    _persist();
    notifyListeners();
  }

  void _trim() {
    if (_progress.length > _maxProgress) {
      final keys = _progress.keys.toList()..sort((a, b) => _progress[a]!.updated.compareTo(_progress[b]!.updated));
      for (final k in keys.take(_progress.length - _maxProgress)) {
        _progress.remove(k);
      }
    }
    if (_history.length > _maxHistory) {
      final keys = _history.keys.toList()..sort((a, b) => _history[a]!.updated.compareTo(_history[b]!.updated));
      for (final k in keys.take(_history.length - _maxHistory)) {
        _history.remove(k);
      }
    }
  }

  void _persist() {
    _prefs?.setString(_progressKey, jsonEncode(_progress.map((k, v) => MapEntry(k, v.toJson()))));
    _prefs?.setString(_lastEpisodeKey, jsonEncode(_lastEpisode));
    _prefs?.setString(_historyKey, jsonEncode(_history.values.map((e) => e.toJson()).toList()));
  }

  /// Ao sair da conta: progresso e histórico ficam na conta, não no aparelho.
  void clearUserData() {
    _progress = {};
    _lastEpisode = {};
    _history = {};
    _persist();
    notifyListeners();
  }

  /// Histórico (mais recente primeiro).
  List<WatchEntry> get history => _history.values.toList()..sort((a, b) => b.updated.compareTo(a.updated));

  /// "Continuar assistindo": um item por título (o episódio mais recente da série),
  /// só o que dá para retomar, mais recente primeiro.
  List<WatchEntry> continueWatching({int limit = 20}) {
    final seen = <String>{};
    final out = <WatchEntry>[];
    for (final e in history) {
      if (!seen.add(e.metaId)) continue; // o mais recente do título decide
      final p = _progress[e.videoId];
      if (e.finished || p == null || !p.resumable) continue;
      out.add(e);
      if (out.length >= limit) break;
    }
    return out;
  }

  /// Junta o histórico vindo da nuvem: fica o mais recente de cada vídeo.
  void mergeHistory(Iterable<WatchEntry> remote) {
    var changed = false;
    for (final r in remote) {
      final local = _history[r.videoId];
      if (local != null && !r.updated.isAfter(local.updated)) continue;
      _history[r.videoId] = r;
      changed = true;
      if (r.finished) {
        _progress.remove(r.videoId);
      } else if (r.duration > Duration.zero) {
        _progress[r.videoId] = WatchProgress(position: r.position, duration: r.duration, updated: r.updated);
      }
      if (r.isEpisode) {
        final last = _lastEpisode[r.metaId];
        final lastEntry = last == null ? null : _history[last];
        if (lastEntry == null || !r.updated.isBefore(lastEntry.updated)) _lastEpisode[r.metaId] = r.videoId;
      }
    }
    if (!changed) return;
    _trim();
    _persist();
    notifyListeners();
  }

  // ------------------------------------------------------------------ fontes

  /// Pergunta a todos os addons em paralelo. Não espera o mais lento: passado
  /// [patience], se já há fontes, segue com elas (o resto continua chegando no
  /// cache e aparece na próxima vez). Sem nenhuma fonte, espera todos.
  Future<(List<StreamSource>, List<SubtitleSource>)> _fetch(
    String type,
    String id, {
    Duration patience = const Duration(seconds: 4),
    Duration? deadline,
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
    final limit = deadline == null ? null : Timer(deadline, () {
      if (!done.isCompleted) done.complete();
    });
    if (pending == 0) done.complete();
    await done.future;
    timer.cancel();
    limit?.cancel();
    // Na ordem dos addons (não na de chegada), para o desempate ser estável.
    return ([for (final l in streams) ...?l], sortSubtitles([for (final l in subs) ...?l]));
  }

  AddonClient get client => _client;

  /// Fontes (sem ordenar) e legendas já ordenadas de um filme ou episódio.
  Future<(List<StreamSource>, List<SubtitleSource>)> fetchAll(
    String type,
    String id, {
    Duration patience = const Duration(seconds: 8),
    Duration? deadline,
  }) => _fetch(type, id, patience: patience, deadline: deadline);

  /// Busca e testa as fontes antes do clique em "Assistir", para o play ser imediato.
  void prefetch(String type, String id, {bool indianTitle = false}) =>
      unawaited(resolve(type, id, indianTitle: indianTitle).catchError((_) => _emptyPlan));

  static final _emptyPlan = PlaybackPlan(
    requested: AudioMode.legendado,
    effective: AudioMode.legendado,
    sources: [],
    subtitles: [],
  );

  /// Planos prontos (fontes testadas) por título e modo. Valem pouco tempo:
  /// links assinados expiram.
  final _plans = <String, (DateTime, Future<PlaybackPlan>)>{};
  static const _planTtl = Duration(minutes: 4);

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
  /// e coloca na frente a melhor que respondeu rápido. Se [preferred] vier
  /// (escolha manual), ela vai primeiro e as outras ficam de reserva.
  /// O plano automático fica guardado alguns minutos (o da página do título é
  /// reaproveitado no play).
  Future<PlaybackPlan> resolve(
    String type,
    String id, {
    AudioMode? mode,
    StreamSource? preferred,
    bool indianTitle = false,
  }) {
    final requested = mode ?? _mode;
    if (preferred != null) return _resolve(type, id, requested, preferred, indianTitle);
    final key = '$type|$id|${requested.name}';
    final hit = _plans[key];
    if (hit != null && DateTime.now().difference(hit.$1) < _planTtl) return hit.$2;
    final future = _resolve(type, id, requested, null, indianTitle);
    _plans[key] = (DateTime.now(), future);
    future.then(
      (plan) {
        if (plan.isEmpty) _plans.remove(key); // sem fontes: tenta de novo da próxima vez
      },
      onError: (_) {
        _plans.remove(key);
      },
    );
    return future;
  }

  /// Plano para transmitir: mesma corrida, com a nota ajustada para a TV (não fica guardado).
  Future<PlaybackPlan> resolveForTv(String type, String id, TvTarget tv, {AudioMode? mode, bool indianTitle = false}) =>
      SourceRace(client: _client, type: type, id: id, requested: mode ?? _mode, indianTitle: indianTitle, tv: tv).run();

  /// Esquece o plano guardado (quando nenhuma fonte dele abriu).
  void forget(String type, String id) => _plans.removeWhere((k, _) => k.startsWith('$type|$id|'));

  Future<PlaybackPlan> _resolve(
    String type,
    String id,
    AudioMode requested,
    StreamSource? preferred,
    bool indianTitle,
  ) async {
    if (preferred != null) {
      final (all, subtitles) = await _fetch(type, id);
      final effective = _effective(all, requested);
      final ranked = rankSources(all, effective, indianTitle: indianTitle);
      return PlaybackPlan(
        requested: requested,
        effective: effective,
        sources: [preferred, ...ranked.where((s) => s != preferred)],
        subtitles: subtitles,
      );
    }
    return SourceRace(client: _client, type: type, id: id, requested: requested, indianTitle: indianTitle).run();
  }
}

/// Leitor de fontes: não trabalha em etapas. Cada resposta de addon (e cada
/// lista guardada no aparelho) vira candidatas na hora; cada candidata boa é
/// testada assim que aparece; e a decisão sai no instante em que uma fonte boa
/// responde, sem esperar os addons lentos. O que chega depois entra no plano
/// como reserva, para o player usar se precisar.
class SourceRace {
  SourceRace({
    required this.client,
    required this.type,
    required this.id,
    required this.requested,
    this.indianTitle = false,
    this.tv,
    this.settle = const Duration(milliseconds: 1800),
    this.deadline = const Duration(seconds: 7),
  });

  final AddonClient client;
  final String type;
  final String id;
  final AudioMode requested;
  final bool indianTitle;

  /// Transmitindo para uma TV: a escolha considera o que ela consegue tocar.
  final TvTarget? tv;

  /// Sem uma fonte "boa" (1080p leve, áudio certo), espera até aqui por uma melhor.
  final Duration settle;

  /// Limite para decidir mesmo sem nenhuma fonte testada (o player tenta na ordem).
  final Duration deadline;

  /// Nota mínima para decidir na hora (1080p de tamanho normal no áudio certo).
  static const _good = 95.0;
  static const _maxProbes = 30;

  final _candidates = <String, StreamSource>{};
  final _checks = <String, LinkCheck>{};
  final _probing = <String>{};
  final _subtitles = <SubtitleSource>[];
  final _done = Completer<PlaybackPlan>();
  final _watch = Stopwatch();
  final _timers = <Timer>[];
  var _pendingAddons = 0;
  var _dubbedPending = 0;
  PlaybackPlan? _plan;

  Future<PlaybackPlan> run() {
    _watch.start();
    final streamAddons = [...client.byRole(AddonRole.original), ...client.byRole(AddonRole.dubbed)];
    final subAddons = client.byRole(AddonRole.subtitles).toList();

    // 1) O que já está no aparelho entra antes de qualquer rede.
    for (final a in streamAddons) {
      final cached = client.cachedStreams(a, type, id);
      if (cached != null) _add(cached);
    }
    for (final a in subAddons) {
      _addSubtitles(client.cachedSubtitles(a, type, id) ?? const []);
    }

    // 2) Rede: cada addon entra quando responder.
    _pendingAddons = streamAddons.length;
    _dubbedPending = streamAddons.where((a) => a.role == AddonRole.dubbed).length;
    for (final a in streamAddons) {
      client.streams(a, type, id).then((list) {
        _pendingAddons--;
        if (a.role == AddonRole.dubbed) _dubbedPending--;
        _add(list);
        _evaluate();
      });
    }
    for (final a in subAddons) {
      client.subtitles(a, type, id).then(_addSubtitles);
    }

    _timers
      ..add(Timer(settle, _evaluate))
      ..add(Timer(deadline, () => _decide(force: true)));
    _evaluate();
    return _done.future;
  }

  AudioMode get _effective {
    if (requested != AudioMode.dublado) return requested;
    final hasDub = _candidates.values.any((s) => s.fromDubbedAddon || s.hasPortugueseAudio);
    // Sem dublagem e com o addon dublado já respondido: é legendado.
    return !hasDub && _dubbedPending == 0 ? AudioMode.legendado : AudioMode.dublado;
  }

  bool _fits(StreamSource s, AudioMode mode) =>
      mode == AudioMode.dublado ? (s.fromDubbedAddon || s.hasPortugueseAudio) : s.suitsSubbed(indianTitle: indianTitle);

  /// Nota final: a da fonte, menos a demora do servidor dela (servidor lento = buffer).
  double _score(StreamSource s, AudioMode mode) {
    var score = s.score(mode, indianTitle: indianTitle, tv: tv);
    final ms = _checks[s.url]?.latency.inMilliseconds ?? 0;
    if (ms > 1200) score -= ((ms - 1200) / 100).clamp(0, 30);
    return score;
  }

  void _add(List<StreamSource> list) {
    if (_plan != null) {
      _appendLate(list);
      return;
    }
    for (final s in list) {
      _candidates.putIfAbsent(s.url, () => s);
    }
    // Se chegou algo entre as 6 melhores, testa já, mesmo com a fila cheia.
    final top = rankSources(_candidates.values, _effective, indianTitle: indianTitle, tv: tv).take(6);
    for (final s in top) {
      if (_probing.length >= _maxProbes) break;
      if (_probing.add(s.url)) _probe(s);
    }
    _probeMore();
  }

  void _probe(StreamSource s) {
    client.inspect(s).then((check) {
      _checks[s.url] = check;
      // Depois da decisão, o que responder vira reserva confirmada para o player.
      if (check.ok) _plan?.verified.add(s.url);
      if (!check.ok) _probeMore();
      _evaluate();
    });
  }

  /// Mantém até 12 testes em andamento, sempre nas melhores ainda não testadas.
  /// Quando um link falha (expirado, removido), o próximo entra na hora.
  void _probeMore() {
    // Decidido com fonte confirmada: chega de testes. Decidido no escuro: continua
    // testando por trás, para o player ter para onde pular.
    if (_plan != null && _plan!.verified.isNotEmpty) return;
    final inFlight = _probing.where((u) => !_checks.containsKey(u)).length;
    var room = 12 - inFlight;
    if (room <= 0) return;
    final ranked = rankSources(_candidates.values, _effective, indianTitle: indianTitle, tv: tv);
    for (final s in ranked) {
      if (room <= 0 || _probing.length >= _maxProbes) break;
      if (!_probing.add(s.url)) continue;
      room--;
      _probe(s);
    }
  }

  void _addSubtitles(List<SubtitleSource> subs) {
    final merged = sortSubtitles([..._subtitles, ...subs]);
    _subtitles
      ..clear()
      ..addAll(merged);
    final plan = _plan;
    if (plan != null) {
      plan.subtitles
        ..clear()
        ..addAll(merged);
      plan.subtitleUpdates.value++;
      if (plan.sources.isNotEmpty) SubtitleTexts.prefetch(pickSubtitle(merged, plan.sources.first)?.url);
    }
  }

  void _evaluate() {
    if (_plan != null) return;
    final mode = _effective;
    final passed = _candidates.values.where((s) => _checks[s.url]?.ok == true && _fits(s, mode)).toList();
    final allProbed = _probing.every(_checks.containsKey);
    final settled = _watch.elapsed >= settle;

    if (passed.isNotEmpty) {
      final best = passed.map((s) => _score(s, mode)).reduce((a, b) => a > b ? a : b);
      // Uma boa respondeu: vai. Se não, espera um pouco por uma melhor.
      if (best >= _good + (mode == AudioMode.dublado ? 150 : 0) || settled || (_pendingAddons == 0 && allProbed)) {
        _decide();
      }
      return;
    }
    // Nada respondeu ainda. Tudo respondido e testado sem sucesso: decide assim mesmo.
    if (_pendingAddons == 0 && allProbed && _candidates.isNotEmpty) _decide(force: true);
    if (_pendingAddons == 0 && _candidates.isEmpty) _decide(force: true);
  }

  void _decide({bool force = false}) {
    if (_plan != null) return;
    final mode = _effective;
    final all = _candidates.values.toList();
    final passed = all.where((s) => _checks[s.url]?.ok == true).toList()
      ..sort((a, b) {
        // Primeiro as que servem para o modo; dentro delas, a nota com a demora.
        final fa = _fits(a, mode) ? 0 : 1, fb = _fits(b, mode) ? 0 : 1;
        if (fa != fb) return fa.compareTo(fb);
        return _score(b, mode).compareTo(_score(a, mode));
      });
    if (passed.isEmpty && !force) return;
    final failed = all.where((s) => _checks[s.url]?.ok == false).toSet();
    final ranked = rankSources(all, mode, indianTitle: indianTitle, tv: tv);
    final sources = <StreamSource>[
      ...passed,
      ...ranked.where((s) => !passed.contains(s) && !failed.contains(s)),
      ...ranked.where(failed.contains),
    ];
    final plan = PlaybackPlan(
      requested: requested,
      effective: mode,
      sources: sources,
      subtitles: [..._subtitles],
      verified: {for (final s in passed) s.url},
    );
    _plan = plan;
    for (final t in _timers) {
      t.cancel();
    }
    _done.complete(plan);
    // A legenda certa para a fonte escolhida já começa a baixar.
    if (sources.isNotEmpty) SubtitleTexts.prefetch(pickSubtitle(_subtitles, sources.first)?.url);
    if (plan.verified.isEmpty) _probeMore();
  }

  /// Fontes que chegaram depois da decisão viram reserva no fim do plano.
  void _appendLate(List<StreamSource> list) {
    final plan = _plan!;
    final known = plan.sources.map((s) => s.url).toSet();
    final fresh = list.where((s) => known.add(s.url));
    plan.sources.addAll(rankSources(fresh, plan.effective, indianTitle: indianTitle, tv: tv));
  }
}

/// Português do Brasil, português, inglês; o resto (e o traduzido por IA) é descartado.
List<SubtitleSource> sortSubtitles(Iterable<SubtitleSource> subs) {
  final seen = <String>{};
  final list = subs.where((s) => subtitleTier(s) < 9 && !s.aiTranslated && seen.add(s.url)).toList();
  final indexed = list.asMap().entries.toList()
    ..sort((a, b) {
      final c = subtitleTier(a.value).compareTo(subtitleTier(b.value));
      return c != 0 ? c : a.key.compareTo(b.key);
    });
  return indexed.map((e) => e.value).toList();
}
