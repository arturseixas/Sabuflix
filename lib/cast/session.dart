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
    this.idleTimeout = const Duration(seconds: 8),
  }) : _factory = receiverFactory ?? receiverFor,
       _relay = relay ?? CastRelay.instance,
       _playback = playback ?? Playback.instance;

  static CastController instance = CastController();

  /// De quanto em quanto tempo pergunta o estado à TV.
  final Duration pollEvery;

  /// Sem começar a tocar nesse tempo, troca de fonte.
  final Duration startTimeout;

  /// A TV voltou a ficar parada (recusou o arquivo) por esse tempo: troca já.
  final Duration idleTimeout;

  /// Versões que a TV não conseguiu tocar nesta tentativa (para o aviso de erro).
  final tried = <String>[];

  /// Formatos pulados por a TV não abrir (ex.: MKV no Roku).
  final skippedFormats = <String>[];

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

  /// Legenda desligada pela pessoa / escolhida na mão (null: automática).
  bool subtitlesOff = false;
  SubtitleSource? _chosenSub;

  /// Legenda (endereço) → faixa na TV, para trocar na hora no Google Cast.
  final _trackIds = <String, int>{};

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
    tried.clear();
    skippedFormats.clear();
    subtitlesOff = false;
    _chosenSub = null;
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
    var attempts = 0;
    for (var i = index; i < plan.sources.length && attempts < 6; i++) {
      if (gen != _generation) return;
      final s = plan.sources[i];
      // Formato que esta TV não abre: pula sem gastar tentativa nem tempo.
      final container = containerOf(s);
      if (await rx.mimeFor(container) == null) {
        skippedFormats.add(container.toUpperCase());
        continue;
      }
      attempts++;
      _index = i;
      phase = CastPhase.loading;
      notifyListeners();
      tried.add([s.qualityLabel, container.toUpperCase(), ?s.sizeLabel].join(' '));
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
    if (gen == _generation) _failAll();
  }

  /// Link para a TV (direto ou pela ponte) e a legenda, se a TV aceitar.
  /// Legendas para escolher: até 4 em pt-BR, 1 em pt-PT e 1 em inglês, as do
  /// mesmo lançamento do vídeo primeiro.
  List<SubtitleSource> choicesFor(StreamSource s) {
    final plan = _plan;
    if (plan == null) return const [];
    final all = sortSubtitles([...s.subtitles, ...plan.subtitles]);
    final out = <SubtitleSource>[];
    for (final (lang, n) in const [('pob', 4), ('por', 1), ('eng', 1)]) {
      final group = all.where((x) => x.lang == lang).toList()
        ..sort((a, b) => releaseMatch(b, s).compareTo(releaseMatch(a, s)));
      out.addAll(group.take(n));
    }
    return out;
  }

  List<SubtitleSource> get subtitleChoices => source == null ? const [] : choicesFor(source!);

  Future<CastMedia> _prepare(StreamSource s, CastReceiver rx, CastDevice tv, PlaybackPlan plan, Duration start) async {
    final dubbedAudio = plan.requested == AudioMode.dublado && (s.fromDubbedAddon || s.hasPortugueseAudio);
    final wantsSubs = rx.canSubtitle && !subtitlesOff && (_chosenSub != null || !dubbedAudio);
    String? vtt, srt;
    subtitle = null;
    _trackIds.clear();
    final tracks = <CastTrack>[];
    int? activeTrack;
    if (rx.canSubtitle) {
      final pick = wantsSubs ? (_chosenSub ?? pickSubtitle([...s.subtitles, ...plan.subtitles], s)) : null;
      if (rx.liveSubtitleSwitch) {
        // Google Cast: declara várias legendas de uma vez, para trocar na hora.
        final choices = {...choicesFor(s), ?pick}.toList();
        final texts = await Future.wait(
          choices.map((c) => SubtitleTexts.load(c.url).timeout(const Duration(seconds: 6), onTimeout: () => null)),
        );
        for (final (i, c) in choices.indexed) {
          final text = texts[i];
          if (text == null) continue;
          final (url, _) = await _relay.subtitleUrls(text, tvHost: tv.host);
          final id = tracks.length + 1;
          _trackIds[c.url] = id;
          tracks.add(
            CastTrack(
              id: id,
              name: c.isBrazilian ? 'Português (Brasil)' : (c.isPortuguese ? 'Português' : 'English'),
              language: c.isBrazilian ? 'pt-BR' : (c.isPortuguese ? 'pt' : 'en'),
              url: url,
            ),
          );
          if (c == pick || (activeTrack == null && pick != null &&
              (c.lang == pick.lang || (c.isPortuguese && pick.isPortuguese)))) {
            activeTrack = id;
            vtt = url;
            subtitle = c;
          }
        }
      } else if (pick != null) {
        final result = await SubtitleTexts.loadWithFallback(pick, [...s.subtitles, ...plan.subtitles], s);
        if (result != null) {
          final (selected, text) = result;
          (vtt, srt) = await _relay.subtitleUrls(text, tvHost: tv.host);
          subtitle = selected;
        }
      }
    }
    // O nome do formato que esta TV aceita (DLNA pergunta à TV). Não toca: próxima fonte.
    final container = containerOf(s);
    final tvMime = await rx.mimeFor(container);
    if (tvMime == null) throw CastException('A TV não toca ${container.toUpperCase()}.');
    // DLNA: sempre pela ponte (HTTPS e legenda Samsung). Roku e Google: só se a fonte exigir cabeçalhos.
    relayed = tv.kind == CastKind.dlna || s.headers.isNotEmpty;
    final url = relayed ? await _relay.mediaUrl(s, tvHost: tv.host, captionUrl: srt, mime: tvMime) : s.url;
    final e = episode;
    return CastMedia(
      url: url,
      container: container,
      mimeOverride: tvMime,
      title: meta!.name,
      subtitle: e == null ? null : 'T${e.season}:E${e.number} · ${e.title}',
      image: meta!.posterUrl,
      vttUrl: vtt,
      srtUrl: srt,
      textTracks: tracks,
      activeTextTrack: activeTrack,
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
          final waited = DateTime.now().difference(_loadedAt);
          // Parada depois de receber o vídeo = a TV recusou ("arquivo não reconhecido"):
          // troca logo. Carregando há tempo demais: a TV não deu conta desta fonte.
          if (!_started && ((s.state == CastState.idle && waited > idleTimeout) || waited > startTimeout)) {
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
      _failAll();
      return;
    }
    unawaited(_load(_index + 1, at, gen));
  }

  /// Nenhuma versão tocou: diz quais foram tentadas (ajuda a entender o porquê).
  void _failAll() {
    if (tried.isEmpty && skippedFormats.isNotEmpty) {
      final formats = skippedFormats.toSet().join(' e ');
      return _fail(
        '${device?.brand == 'Roku' ? 'Este Roku' : 'Esta TV'} não toca o formato deste título ($formats) pelo celular. '
        'Use o botão Web Video Caster: ele tem um player próprio na TV que abre $formats.',
      );
    }
    _fail(
      'A TV não conseguiu tocar este título (${tried.length} ${tried.length == 1 ? 'versão tentada' : 'versões tentadas'}: '
      '${tried.take(4).join(', ')}). Tente outra TV, o botão Web Video Caster ou assista no celular.',
    );
  }

  void _fail(String text) {
    _poll?.cancel();
    phase = CastPhase.failed;
    message = text;
    notifyListeners();
  }

  // ------------------------------------------------------------------ legenda, áudio, versão

  /// Versões disponíveis e a que está na TV.
  List<StreamSource> get versions => _plan?.sources ?? const [];
  int get currentVersion => _index;

  /// Troca a legenda (null: desliga). Google Cast troca na hora; LG/Samsung
  /// recebem o vídeo de novo, do mesmo ponto, com a legenda nova.
  Future<void> selectSubtitle(SubtitleSource? sub) async {
    final rx = receiver;
    if (rx == null || !rx.canSubtitle) return;
    _chosenSub = sub;
    subtitlesOff = sub == null;
    final id = sub == null ? null : _trackIds[sub.url];
    if (rx.liveSubtitleSwitch && (sub == null || id != null)) {
      await _safe(() => rx.setTextTrack(id));
      subtitle = sub;
      notifyListeners();
      return;
    }
    _reload();
  }

  List<CastTrack> get audioTracks => receiver?.audioTracks ?? const [];
  int? get activeAudioTrack => receiver?.activeAudioTrack;

  Future<void> selectAudio(int id) async {
    await _safe(() => receiver!.setAudioTrack(id));
    notifyListeners();
  }

  /// Põe outra versão na TV, do mesmo ponto (Roku: do começo).
  void selectVersion(int index) {
    if (index < 0 || index >= versions.length) return;
    _reload(index: index);
  }

  void _reload({int? index}) {
    final at = status.position;
    final gen = ++_generation;
    _poll?.cancel();
    _started = false;
    phase = CastPhase.loading;
    notifyListeners();
    unawaited(_load(index ?? _index, at, gen));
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
