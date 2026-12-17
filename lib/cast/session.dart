import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../data/models.dart';
import '../data/playback.dart';
import '../data/streams.dart';
import '../data/subtitles.dart';
import 'chromecast.dart';
import 'devices.dart';
import 'dlna.dart';
import 'receiver.dart';
import 'relay.dart';
import 'roku.dart';

enum CastPhase { connecting, loading, playing, paused, ended, failed }

TvTarget tvTargetOf(CastKind kind) => switch (kind) {
  CastKind.roku => TvTarget.roku,
  CastKind.chromecast => TvTarget.googleCast,
  CastKind.dlna => TvTarget.dlna,
};

CastReceiver receiverFor(CastDevice d) => switch (d.kind) {
  CastKind.roku => RokuReceiver(d),
  CastKind.chromecast => ChromecastReceiver(d),
  CastKind.dlna => DlnaReceiver(d),
};

/// A transmissão em andamento. O celular vira controle remoto; se a TV não
/// conseguir tocar uma fonte, a próxima entra sozinha (como no player).
class CastController extends ChangeNotifier {
  CastController({
    CastReceiver Function(CastDevice)? receiverFactory,
    CastRelay? relay,
    Playback? playback,
    this.pollEvery = const Duration(milliseconds: 1500),
    this.startTimeout = const Duration(seconds: 25),
  }) : _factory = receiverFactory ?? receiverFor,
       _relay = relay ?? CastRelay.instance,
       _playback = playback ?? Playback.instance;

  static CastController instance = CastController();

  /// De quanto em quanto tempo pergunta o estado à TV.
  final Duration pollEvery;

  /// Sem começar a tocar nesse tempo, troca de fonte.
  final Duration startTimeout;

  final CastReceiver Function(CastDevice) _factory;
  final CastRelay _relay;
  final Playback _playback;

  CastDevice? device;
  CastReceiver? receiver;
  MetaPreview? meta;
  Episode? episode;
  CastPhase phase = CastPhase.connecting;
  CastStatus status = const CastStatus(CastState.idle);
  String? message;

  /// O vídeo está passando pelo celular (o app precisa ficar aberto).
  bool relayed = false;
  SubtitleSource? subtitle;

  PlaybackPlan? _plan;
  int _index = 0;
  int _generation = 0;
  Timer? _poll;
  DateTime _loadedAt = DateTime.now();
  bool _started = false;

  bool get active => device != null;
  String get videoId => episode?.id ?? meta?.id ?? '';
  StreamSource? get source => _plan == null || _index >= _plan!.sources.length ? null : _plan!.sources[_index];

  /// Começa a transmitir [meta] (ou o [episode]) para [target], do ponto [from].
  Future<void> start(
    CastDevice target,
    MetaPreview meta, {
    Episode? episode,
    Duration? from,
    bool indianTitle = false,
  }) async {
    await stop(keepTv: true);
    final gen = ++_generation;
    device = target;
    this.meta = meta;
    this.episode = episode;
    phase = CastPhase.connecting;
    message = null;
    status = const CastStatus(CastState.idle);
    _started = false;
    notifyListeners();
    unawaited(WakelockPlus.enable().catchError((_) {}));

    receiver = _factory(target);
    final saved = _playback.progress(videoId);
    final start = from ?? (saved != null && saved.resumable ? saved.position : Duration.zero);
    try {
      final plan = await _playback.resolveForTv(meta.type, videoId, tvTargetOf(target.kind), indianTitle: indianTitle);
      if (gen != _generation) return;
      if (plan.isEmpty) return _fail('Este título ainda não está disponível.');
      _plan = plan;
      await _load(0, start, gen);
    } catch (e) {
      if (gen == _generation) _fail('$e');
    }
  }

  Future<void> _load(int index, Duration start, int gen) async {
    final plan = _plan!;
    final rx = receiver!;
    final tv = device!;
    for (var i = index; i < plan.sources.length && i < index + 6; i++) {
      if (gen != _generation) return;
      _index = i;
      phase = CastPhase.loading;
      notifyListeners();
      final s = plan.sources[i];
      try {
        final media = await _prepare(s, rx, tv, plan, start);
        await rx.load(media).timeout(const Duration(seconds: 30));
        if (gen != _generation) return;
        _loadedAt = DateTime.now();
        _watch(gen);
        return;
      } on CastException catch (e) {
        // Roku bloqueado e afins: não adianta tentar outra fonte.
        if (e.message.contains('Controle por aplicativos')) return _fail(e.message);
      } catch (_) {}
    }
    if (gen == _generation) _fail('A TV não conseguiu tocar este título. Tente outra TV ou assista no celular.');
  }

  /// Link para a TV (direto ou pela ponte) e a legenda, se a TV aceitar.
  Future<CastMedia> _prepare(StreamSource s, CastReceiver rx, CastDevice tv, PlaybackPlan plan, Duration start) async {
    final wantsSubs =
        rx.canSubtitle && !(plan.requested == AudioMode.dublado && (s.fromDubbedAddon || s.hasPortugueseAudio));
    String? vtt, srt;
    subtitle = null;
    if (wantsSubs) {
      final pick = pickSubtitle([...s.subtitles, ...plan.subtitles], s);
      final text = pick == null ? null : await SubtitleTexts.load(pick.url);
      if (text != null) {
        (vtt, srt) = await _relay.subtitleUrls(text, tvHost: tv.host);
        subtitle = pick;
      }
    }
    // DLNA: sempre pela ponte (HTTPS e legenda Samsung). Roku e Google: só se a fonte exigir cabeçalhos.
    relayed = tv.kind == CastKind.dlna || s.headers.isNotEmpty;
    final url = relayed ? await _relay.mediaUrl(s, tvHost: tv.host, captionUrl: srt) : s.url;
    final e = episode;
    return CastMedia(
      url: url,
      container: containerOf(s),
      title: meta!.name,
      subtitle: e == null ? null : 'T${e.season}:E${e.number} · ${e.title}',
      image: meta!.posterUrl,
      vttUrl: vtt,
      srtUrl: srt,
      start: rx.canStartAt ? start : Duration.zero,
    );
  }

  /// Acompanha a TV: atualiza a tela, salva o progresso e troca de fonte se não tocar.
  void _watch(int gen) {
    _poll?.cancel();
    _poll = Timer.periodic(pollEvery, (_) async {
      if (gen != _generation || receiver == null) return;
      CastStatus s;
      try {
        s = await receiver!.status();
      } catch (_) {
        return; // TV ocupada para responder: tenta no próximo ciclo
      }
      if (gen != _generation) return;
      status = s;
      switch (s.state) {
        case CastState.playing:
          _started = true;
          phase = CastPhase.playing;
          if (s.duration != null && s.duration! > Duration.zero) {
            _playback.saveProgress(
              videoId,
              s.position,
              s.duration!,
              seriesId: episode != null ? meta!.id : null,
              meta: meta,
            );
          }
        case CastState.paused:
          _started = true;
          phase = CastPhase.paused;
        case CastState.ended:
          phase = CastPhase.ended;
          _poll?.cancel();
        case CastState.error:
          _next(gen, s.position);
          return;
        case CastState.loading:
        case CastState.idle:
          // Não começou em 25 s: a TV não deu conta desta fonte.
          if (!_started && DateTime.now().difference(_loadedAt) > startTimeout) {
            _next(gen, Duration.zero);
            return;
          }
          if (_started && s.state == CastState.idle) phase = CastPhase.ended;
      }
      notifyListeners();
    });
  }

  void _next(int gen, Duration at) {
    _poll?.cancel();
    if (_plan == null || _index + 1 >= _plan!.sources.length) {
      _fail('A TV não conseguiu tocar este título.');
      return;
    }
    unawaited(_load(_index + 1, at, gen));
  }

  void _fail(String text) {
    _poll?.cancel();
    phase = CastPhase.failed;
    message = text;
    notifyListeners();
  }

  // ------------------------------------------------------------------ controles

  Future<void> _safe(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {}
  }

  Future<void> togglePlay() => _safe(() async {
    final rx = receiver;
    if (rx == null) return;
    if (phase == CastPhase.playing) {
      await rx.pause();
      phase = CastPhase.paused;
    } else {
      await rx.play();
      phase = CastPhase.playing;
    }
    notifyListeners();
  });

  Future<void> replay() => _safe(() => receiver!.replay(const Duration(seconds: 10)));

  Future<void> forward() => _safe(() async {
    final rx = receiver!;
    if (rx.canSeek) await rx.seek(status.position + const Duration(seconds: 30));
  });

  Future<void> seekTo(Duration to) => _safe(() async {
    final rx = receiver!;
    if (!rx.canSeek) return;
    await rx.seek(to);
    status = CastStatus(status.state, position: to, duration: status.duration);
    notifyListeners();
  });

  /// Para de transmitir. Com [keepTv], só solta a sessão (sem mandar parar na TV).
  Future<void> stop({bool keepTv = false}) async {
    _generation++;
    _poll?.cancel();
    final rx = receiver;
    receiver = null;
    if (rx != null) {
      if (!keepTv) await _safe(rx.stop);
      await _safe(rx.close);
    }
    device = null;
    meta = null;
    episode = null;
    _plan = null;
    relayed = false;
    await _safe(_relay.stop);
    unawaited(WakelockPlus.disable().catchError((_) {}));
    notifyListeners();
  }
}
