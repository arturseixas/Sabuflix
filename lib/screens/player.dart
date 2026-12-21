import 'dart:async';
import 'dart:io' show Platform;

import 'package:qr_flutter/qr_flutter.dart';
import '../data/phone_remote.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../core/theme.dart';
import '../data/downloads.dart';
import '../data/playback.dart';
import '../data/models.dart';
import '../data/streams.dart';
import '../data/subtitles.dart';
import '../widgets/cast_ui.dart';
import '../widgets/common.dart';
import '../widgets/external_ui.dart';
import '../widgets/playback_ui.dart';

/// Abre o player em tela cheia. Para séries, passe o [episode].
Future<void> openPlayer(
  BuildContext context,
  MetaPreview meta, {
  Episode? episode,
  StreamSource? preferred,
  bool indianTitle = false,
}) {
  // Se já está baixado, toca do aparelho: sem espera e sem gastar internet.
  final offline = preferred == null ? Downloads.instance.playable(episode?.id ?? meta.id) : null;
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, _, _) =>
          PlayerScreen(meta: meta, episode: episode, preferred: preferred, offline: offline, indianTitle: indianTitle),
      transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    ),
  );
}

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.meta,
    this.episode,
    this.preferred,
    this.offline,
    this.indianTitle = false,
  });
  final MetaPreview meta;
  final Episode? episode;
  final StreamSource? preferred;

  /// Download concluído para tocar do aparelho.
  final DownloadItem? offline;
  final bool indianTitle;

  String get videoId => episode?.id ?? meta.id;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  static const _window = MethodChannel('sabuflix/pip');
  bool _mini = false;
  PhoneRemote? _remote;
  bool _opening = false;

  Future<void> _toggleMini() async {
    final enabled = !_mini;
    await _window.invokeMethod<void>(enabled ? 'enter' : 'leave');
    if (mounted) setState(() => _mini = enabled);
  }

  Future<void> _command(String action) async {
    if (!mounted) return;
    final state = _player.state;
    if (action.startsWith('seek/')) {
      final seconds = int.parse(action.split('/').last).clamp(0, state.duration.inSeconds);
      await _player.seek(Duration(seconds: seconds.toInt()));
      return;
    }
    if (action.startsWith('volume/')) {
      await _player.setVolume(double.parse(action.split('/').last).clamp(0, 100).toDouble());
      return;
    }
    switch (action) {
      case 'toggle':
        await _player.playOrPause();
      case 'back':
      case 'next':
        final target = state.position.inMilliseconds + (action == 'next' ? 10000 : -10000);
        await _player.seek(Duration(milliseconds: target.clamp(0, state.duration.inMilliseconds).toInt()));
      case 'down':
      case 'up':
        await _player.setVolume((state.volume + (action == 'up' ? 5 : -5)).clamp(0, 100).toDouble());
    }
  }

  Future<void> _phone() async {
    if (_opening) return;
    _opening = true;
    try {
      final remote = _remote ?? await PhoneRemote.start(_command);
      if (!mounted) {
        remote.close();
        return;
      }
      remote.snapshot = () {
        final state = _player.state;
        return {
          'title': _title,
          'art': widget.meta.backgroundUrl,
          'playing': state.playing,
          'position': state.position.inSeconds,
          'duration': state.duration.inSeconds,
          'volume': state.volume.round(),
        };
      };
      setState(() => _remote = remote);
      await showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          backgroundColor: const Color(0xff161719),
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          insetPadding: const EdgeInsets.all(16),
          child: SizedBox(
            width: 376,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  const Expanded(child: Text('Controle pelo celular',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: Colors.white))),
                  IconButton(tooltip: 'Fechar', onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close, color: Colors.white70)),
                ]),
                const SizedBox(height: 12),
                const Text('Conecte o celular ao mesmo Wi-Fi do computador e escaneie o código com a câmera.',
                    style: TextStyle(color: Colors.white70, height: 1.4)),
                const SizedBox(height: 24),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                  child: QrImageView(data: remote.url, size: 196, backgroundColor: Colors.white),
                ),
                const SizedBox(height: 20),
                const Text('Quem tiver o código pode controlar o vídeo. Use apenas em redes de confiança.',
                    textAlign: TextAlign.center, style: TextStyle(color: Colors.white70, fontSize: 13, height: 1.4)),
                const SizedBox(height: 16),
                SizedBox(width: double.infinity, height: 48, child: TextButton(
                  style: TextButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black),
                  onPressed: () => Navigator.pop(ctx), child: const Text('Voltar ao vídeo'),
                )),
                TextButton(onPressed: () {
                  remote.close();
                  setState(() => _remote = null);
                  Navigator.pop(ctx);
                }, child: const Text('Desconectar', style: TextStyle(color: Colors.white70))),
              ]),
            ),
          ),
        ),
      );
    } catch (_) {
      if (mounted) _showNotice('Verifique a conexão com a rede local.');
    } finally {
      _opening = false;
    }
  }

  late final Player _player = Player(
    configuration: const PlayerConfiguration(title: 'Sabuflix', bufferSize: 96 * 1024 * 1024),
  );
  late final VideoController _video = VideoController(_player);
  final _subs = <StreamSubscription<dynamic>>[];

  PlaybackPlan? _plan;
  int _index = 0;
  int _generation = 0; // invalida timers e eventos de tentativas anteriores
  bool _started = false;
  bool _tracksApplied = false;

  // Legenda: a externa em uso, o idioma dela (0 pt-BR, 1 pt-PT, 2 inglês, 99 nenhuma),
  // se o usuário escolheu na mão (aí não trocamos sozinhos) e se o modo pede legenda.
  String? _externalSubUrl;
  int _subTier = 99;
  bool _userPickedSub = false;
  bool _wantsSubs = true;
  String? _fatal;
  String? _notice;
  Duration _lastPosition = Duration.zero;
  Timer? _watchdog;
  Timer? _stallTimer;
  Timer? _saveTimer;
  Timer? _noticeTimer;

  StreamSource? get _current => _plan == null || _index >= _plan!.sources.length ? null : _plan!.sources[_index];

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    _configureMpv();

    final s = _player.stream;
    _subs.addAll([
      s.duration.listen((d) {
        if (d > Duration.zero) _markStarted();
      }),
      s.position.listen((p) {
        if (_started && p > Duration.zero) _lastPosition = p;
      }),
      s.tracks.listen(_applyTracks),
      s.error.listen(_onError),
      s.buffering.listen(_onBuffering),
      s.completed.listen((done) {
        final d = _player.state.duration;
        if (done && _started && d > Duration.zero && _lastPosition >= d * 0.9) {
          _saveProgress(finished: true);
          if (mounted) Navigator.of(context).maybePop();
        }
      }),
    ]);
    _saveTimer = Timer.periodic(const Duration(seconds: 10), (_) => _saveProgress());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _resolve(preferred: widget.preferred);
    });
  }

  static const _defaultAgent =
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36';

  Future<void> _setMpv(String key, String value) async {
    final p = _player.platform;
    if (p is! NativePlayer) return;
    try {
      await p.setProperty(key, value);
    } catch (_) {}
  }

  Future<void> _configureMpv() async {
    await _setMpv('network-timeout', '10');
    await _setMpv('demuxer-readahead-secs', '90');
    await _setMpv('cache', 'yes');
    // HLS: a variante mais alta até ~6 Mbps (o padrão do mpv é a máxima, que
    // demora a começar e engasga no 4G).
    await _setMpv('hls-bitrate', '6000000');
    // Começa a tocar sem analisar o arquivo por muito tempo.
    await _setMpv('demuxer-lavf-analyzeduration', '1.5');
    await _setMpv('force-seekable', 'yes');
    // Prefere faixas em português quando o arquivo não diz nada.
    await _setMpv('slang', 'pt-BR,pob,pt,por');
  }

  @override
  void dispose() {
    _plan?.subtitleUpdates.removeListener(_onNewSubtitles);
    _saveProgress();
    _watchdog?.cancel();
    _stallTimer?.cancel();
    _saveTimer?.cancel();
    _noticeTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _remote?.close();
    if (Platform.isWindows) _window.invokeMethod<void>('leave');
    _player.dispose();
    SystemChrome.setPreferredOrientations(const []);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(Sx.overlay);
    super.dispose();
  }

  // ------------------------------------------------------------------ fluxo

  Duration? get _resumeFrom {
    if (_started || _lastPosition > Duration.zero) return _lastPosition;
    final p = Playback.instance.progress(widget.videoId);
    return p != null && p.resumable ? p.position : null;
  }

  Future<void> _resolve({AudioMode? mode, StreamSource? preferred}) async {
    final gen = ++_generation;
    final resume = _resumeFrom;
    _watchdog?.cancel();
    setState(() {
      _fatal = null;
      _started = false;
    });
    final local = widget.offline;
    final PlaybackPlan plan;
    if (local != null && mode == null && preferred == null) {
      plan = _offlinePlan(local);
    } else {
      plan = await Playback.instance.resolve(
        widget.meta.type,
        widget.videoId,
        mode: mode,
        preferred: preferred,
        indianTitle: widget.indianTitle,
      );
    }
    if (!mounted || gen != _generation) return;
    if (plan.isEmpty) {
      setState(() => _fatal = 'Este título ainda não está disponível.');
      return;
    }
    _plan?.subtitleUpdates.removeListener(_onNewSubtitles);
    _plan = plan;
    plan.subtitleUpdates.addListener(_onNewSubtitles);
    if (plan.dubbedUnavailable) _showNotice('Sem versão dublada. Tocando legendado.');
    _open(0, start: resume);
  }

  PlaybackPlan _offlinePlan(DownloadItem item) {
    final d = Downloads.instance;
    final path = d.filePath(item)!;
    final sub = d.subtitlePath(item);
    return PlaybackPlan(
      requested: item.mode,
      effective: item.mode,
      sources: [
        StreamSource(
          url: path,
          addonId: 'local',
          fromDubbedAddon: item.audioLabel == 'Dublado',
          name: item.quality,
          description: item.audioLabel,
        ),
      ],
      subtitles: [if (sub != null) SubtitleSource(url: sub, lang: d.subtitleLang(item) ?? 'pob')],
      verified: {path},
    );
  }

  Future<void> _open(int index, {Duration? start}) async {
    final plan = _plan!;
    final gen = ++_generation;
    final source = plan.sources[index];
    _watchdog?.cancel();
    _stallTimer?.cancel();
    setState(() {
      _index = index;
      _started = false;
      _tracksApplied = false;
    });
    _externalSubUrl = null;
    _subTier = 99;
    _userPickedSub = false;
    // A legenda do mesmo lançamento já começa a baixar junto com o vídeo.
    SubtitleTexts.prefetch(pickSubtitle([...source.subtitles, ...plan.subtitles], source)?.url);
    // Sem resposta em alguns segundos, passa para a próxima fonte sem perguntar.
    final patience = Duration(seconds: plan.verified.contains(source.url) ? 12 : 8);
    _watchdog = Timer(patience, () {
      if (gen == _generation && !_started) _next();
    });
    // O User-Agent vai pela opção própria do mpv, para não sair duplicado.
    final headers = Map.of(source.headers);
    final agent = headers.remove('User-Agent') ?? headers.remove('user-agent');
    try {
      await _setMpv('user-agent', agent ?? _defaultAgent);
      await _player.open(
        Media(
          source.url,
          httpHeaders: headers.isEmpty ? null : headers,
          start: start != null && start > Duration.zero ? start : null,
        ),
        play: true,
      );
    } catch (_) {
      if (gen == _generation) _next();
    }
  }

  void _next() {
    if (!mounted || _plan == null) return;
    if (_index + 1 < _plan!.sources.length) {
      // Pula direto para a próxima fonte já confirmada (o leitor segue testando por trás).
      final sources = _plan!.sources;
      final ahead = sources.indexWhere((s) => _plan!.verified.contains(s.url), _index + 1);
      if (ahead > _index + 1) sources.insert(_index + 1, sources.removeAt(ahead));
      _open(_index + 1, start: _resumeFrom);
    } else {
      _watchdog?.cancel();
      _player.stop();
      // "Tentar de novo" busca e testa tudo outra vez, sem reaproveitar o plano.
      Playback.instance.forget(widget.meta.type, widget.videoId);
      setState(() => _fatal = 'Não conseguimos abrir este título agora.');
    }
  }

  void _markStarted() {
    if (_started || !mounted) return;
    _watchdog?.cancel();
    setState(() => _started = true);
    if (!_tracksApplied) _applyTracks(_player.state.tracks);
  }

  void _onError(String message) {
    if (!mounted || _plan == null || _fatal != null) return;
    final m = message.toLowerCase();
    if (m.contains('sub')) return; // legenda que não carregou não derruba o filme
    if (!_started && _player.state.duration == Duration.zero) _next();
  }

  /// Depois de começar, travar no carregamento por muito tempo troca de fonte
  /// e continua do mesmo ponto.
  void _onBuffering(bool buffering) {
    _stallTimer?.cancel();
    if (!buffering || !_started) return;
    final gen = _generation;
    _stallTimer = Timer(const Duration(seconds: 20), () {
      if (gen == _generation && _player.state.buffering && _index + 1 < (_plan?.sources.length ?? 0)) {
        _next();
      }
    });
  }

  void _saveProgress({bool finished = false}) {
    if (!_started) return;
    final d = _player.state.duration;
    if (d <= Duration.zero) return;
    Playback.instance.saveProgress(
      widget.videoId,
      finished ? d : _lastPosition,
      d,
      seriesId: widget.episode != null ? widget.meta.id : null,
      meta: widget.meta,
    );
  }

  void _showNotice(String text) {
    _noticeTimer?.cancel();
    setState(() => _notice = text);
    _noticeTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _notice = null);
    });
  }

  // ------------------------------------------------------------------ faixas

  static final _ptRe = RegExp(r'portugu|dublad|pt-?br|brasil|\bpob\b', caseSensitive: false);
  static final _indianRe = RegExp(r'hindi|tamil|telugu', caseSensitive: false);

  static bool _isPt(String? lang, String? title) {
    final l = (lang ?? '').toLowerCase();
    return l == 'por' || l == 'pt' || l == 'pob' || l.startsWith('pt-') || _ptRe.hasMatch(title ?? '');
  }

  static bool _isIndian(String? lang, String? title) {
    final l = (lang ?? '').toLowerCase();
    return l == 'hin' || l == 'hi' || l == 'tam' || l == 'tel' || _indianRe.hasMatch(title ?? '');
  }

  static bool _isEnglish(String? lang) {
    final l = (lang ?? '').toLowerCase();
    return l == 'eng' || l == 'en' || l.startsWith('en-');
  }

  static bool _real(String id) => id != 'auto' && id != 'no';

  /// Escolhe sozinho o áudio e a legenda de acordo com Legendado/Dublado.
  void _applyTracks(Tracks t) {
    if (_tracksApplied || !mounted || _plan == null) return;
    final audio = t.audio.where((a) => _real(a.id) && !a.uri).toList();
    final hasVideo = t.video.any((v) => _real(v.id));
    if (audio.isEmpty && !hasVideo) return;
    _tracksApplied = true;

    final dubbed = _plan!.requested == AudioMode.dublado;
    AudioTrack? chosen;
    if (dubbed) {
      chosen = audio.where((a) => _isPt(a.language, a.title)).firstOrNull;
    }
    if (chosen == null && audio.length > 1) {
      final original = widget.indianTitle
          ? audio.where((a) => _isIndian(a.language, a.title))
          : audio.where((a) => !_isIndian(a.language, a.title) && !_isPt(a.language, a.title));
      chosen = original.firstOrNull;
    }
    if (chosen != null && chosen != _player.state.track.audio) _player.setAudioTrack(chosen);

    final source = _current;
    final ptAudio =
        chosen != null && _isPt(chosen.language, chosen.title) ||
        (audio.length <= 1 && (source?.fromDubbedAddon ?? false));
    _wantsSubs = !(dubbed && ptAudio);
    if (!_wantsSubs) {
      _player.setSubtitleTrack(SubtitleTrack.no());
      return;
    }
    _pickSubtitle(t);
  }

  /// Legenda em português: a do arquivo (sempre sincronizada), senão a externa do
  /// mesmo lançamento do vídeo; na falta, inglês.
  void _pickSubtitle(Tracks t) {
    final embedded = t.subtitle.where((s) => _real(s.id) && !s.uri && !s.data).toList();
    bool forced(SubtitleTrack s) => (s.title ?? '').toLowerCase().contains('forced');

    final ptEmbedded = embedded.where((s) => _isPt(s.language, s.title) && !forced(s)).firstOrNull;
    if (ptEmbedded != null) {
      _subTier = 0;
      _player.setSubtitleTrack(ptEmbedded);
      return;
    }
    final best = pickSubtitle([...?_current?.subtitles, ..._plan!.subtitles], _current);
    if (best != null && best.isPortuguese) {
      _setExternal(best);
      return;
    }
    final enEmbedded = embedded.where((s) => _isEnglish(s.language) && !forced(s)).firstOrNull;
    if (enEmbedded != null) {
      _subTier = 2;
      _player.setSubtitleTrack(enEmbedded);
      return;
    }
    if (best != null) _setExternal(best);
  }

  /// Põe a legenda externa já limpa (sem o cabeçalho e propagandas do addon).
  Future<void> _setExternal(SubtitleSource sub) async {
    final gen = _generation;
    _externalSubUrl = sub.url;
    _subTier = subtitleTier(sub);
    final text = await SubtitleTexts.load(sub.url);
    if (!mounted || gen != _generation || _externalSubUrl != sub.url) return;
    final title = sub.isBrazilian ? 'Português (Brasil)' : languageName(sub.lang);
    await _player.setSubtitleTrack(
      text != null
          ? SubtitleTrack.data(text, title: title, language: sub.lang)
          : SubtitleTrack.uri(sub.url, title: title, language: sub.lang),
    );
    if (mounted) setState(() {});
  }

  /// Legendas chegaram depois do vídeo começar: se for um idioma melhor que o
  /// atual (ex.: chegou pt-BR e estava em inglês), troca sozinho.
  void _onNewSubtitles() {
    if (!_tracksApplied || _userPickedSub || !_wantsSubs || _plan == null) return;
    final best = pickSubtitle([...?_current?.subtitles, ..._plan!.subtitles], _current);
    if (best != null && subtitleTier(best) < _subTier) _setExternal(best);
  }

  // ------------------------------------------------------------------ menus

  Future<void> _openVersions() async {
    final before = Playback.instance.mode;
    final choice = await showVersionsSheet(
      context,
      type: widget.meta.type,
      videoId: widget.videoId,
      indianTitle: widget.indianTitle,
      currentUrl: _current?.url,
      meta: widget.meta,
      episode: widget.episode,
    );
    if (!mounted) return;
    if (choice == null) {
      // Fechou a lista, mas pode ter trocado Legendado/Dublado nela.
      if (Playback.instance.mode != before) _resolve(mode: Playback.instance.mode);
      return;
    }
    if (choice.source != null && choice.source == _current && choice.mode == _plan?.requested) return;
    _resolve(mode: choice.mode, preferred: choice.source);
  }

  /// Web Video Caster / copiar o link da versão que está tocando.
  Future<void> _openExternal() async {
    final source = _current;
    if (source == null || source.addonId == 'local') return;
    await _player.pause();
    if (!mounted) return;
    await showExternalActions(
      context,
      source: source,
      meta: widget.meta,
      episode: widget.episode,
      subtitles: _plan?.subtitles ?? const [],
    );
  }

  /// Passa para a TV do ponto em que está, e fecha o player do celular.
  Future<void> _castToTv() async {
    final wasPlaying = _player.state.playing;
    await _player.pause();
    if (!mounted) return;
    final route = ModalRoute.of(context);
    final started = await castTo(
      context,
      widget.meta,
      episode: widget.episode,
      from: _started ? _lastPosition : null,
      indianTitle: widget.indianTitle,
    );
    if (!mounted) return;
    if (started && route != null) {
      _saveProgress();
      Navigator.of(context).removeRoute(route);
    } else if (wasPlaying) {
      await _player.play();
    }
  }

  Future<void> _openTracks() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Sx.glassStrong,
      constraints: const BoxConstraints(maxWidth: 720),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (_) => _TracksSheet(
        player: _player,
        plan: _plan,
        source: _current,
        selectedExternal: _externalSubUrl,
        onUserPick: () {
          _userPickedSub = true;
          _externalSubUrl = null;
        },
        onExternal: (sub) {
          _userPickedSub = true;
          _setExternal(sub);
        },
      ),
    );
  }

  // ------------------------------------------------------------------ tela

  String get _title {
    final e = widget.episode;
    if (e == null) return widget.meta.name;
    return '${widget.meta.name}  ·  T${e.season}:E${e.number}';
  }

  @override
  Widget build(BuildContext context) {
    const iconColor = Sx.textPrimary;
    final controls = MaterialVideoControlsThemeData(
      seekBarPositionColor: Sx.textPrimary,
      seekBarThumbColor: Sx.textPrimary,
      seekBarBufferColor: const Color(0x55FFFFFF),
      seekBarColor: const Color(0x26FFFFFF),
      buttonBarButtonColor: iconColor,
      seekOnDoubleTap: true,
      volumeGesture: true,
      brightnessGesture: true,
      speedUpOnLongPress: true,
      automaticallyImplySkipNextButton: false,
      automaticallyImplySkipPreviousButton: false,
      bufferingIndicatorBuilder: (_) => const _Spinner(),
      topButtonBarMargin: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      topButtonBar: _mini ? [] : [
        MaterialCustomButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            _title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Sx.ui(size: 14, weight: FontWeight.w600),
          ),
        ),
        MaterialCustomButton(icon: const Icon(Icons.open_in_new_rounded), onPressed: _openExternal),
        const SizedBox(width: 4),
        MaterialCustomButton(icon: const Icon(Icons.cast_rounded), onPressed: _castToTv),
        const SizedBox(width: 4),
        MaterialCustomButton(icon: const Icon(Icons.subtitles_outlined), onPressed: _openTracks),
        const SizedBox(width: 4),
        MaterialCustomButton(icon: const Icon(Icons.tune_rounded), onPressed: _openVersions),
      ],
      primaryButtonBar: _mini ? [const Center(child: MaterialPlayOrPauseButton(iconSize: 36))] : [
        const Spacer(flex: 2),
        MaterialCustomButton(
          icon: const Icon(Icons.replay_10_rounded),
          iconSize: 34,
          onPressed: () => _player.seek(_player.state.position - const Duration(seconds: 10)),
        ),
        const Spacer(),
        const MaterialPlayOrPauseButton(iconSize: 54),
        const Spacer(),
        MaterialCustomButton(
          icon: const Icon(Icons.forward_10_rounded),
          iconSize: 34,
          onPressed: () => _player.seek(_player.state.position + const Duration(seconds: 10)),
        ),
        const Spacer(flex: 2),
      ],
      bottomButtonBar: [
        if (Platform.isWindows) ...[
          MaterialCustomButton(
            icon: Icon(_mini ? Icons.open_in_full : Icons.picture_in_picture_alt,
                semanticLabel: _mini ? 'Restaurar janela' : 'Janela flutuante'),
            onPressed: _toggleMini,
          ),
          if (!_mini)
            MaterialCustomButton(
              icon: Icon(Icons.phone_android, color: _remote == null ? null : Colors.greenAccent,
                  semanticLabel: 'Controle pelo celular'),
              onPressed: _phone,
            ),
        ],
        MaterialPositionIndicator(style: Sx.ui(size: 12.5, weight: FontWeight.w500)),
        const Spacer(),
      ],
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Sx.overlay,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            MaterialVideoControlsTheme(
              normal: controls,
              fullscreen: controls,
              child: Video(
                controller: _video,
                controls: MaterialVideoControls,
                fill: Colors.black,
                subtitleViewConfiguration: SubtitleViewConfiguration(
                  style: TextStyle(
                    fontFamily: Sx.display,
                    fontSize: _mini ? 18 : 54,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                    shadows: const [
                      Shadow(blurRadius: 6, color: Colors.black),
                      Shadow(offset: Offset(0, 2), blurRadius: 4, color: Colors.black),
                    ],
                  ),
                  padding: const EdgeInsets.fromLTRB(32, 0, 32, 28),
                ),
              ),
            ),
            if (!_started || _fatal != null)
              _Curtain(meta: widget.meta, title: _title, message: _fatal, onRetry: () => _resolve()),
            if (_notice != null)
              Positioned(
                top: 20,
                left: 0,
                right: 0,
                child: Center(
                  child: Glass(
                    strong: true,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    child: Text(_notice!, style: Sx.ui(size: 12.5)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Tela de espera (e de erro) antes de o vídeo começar. Não fala em fontes:
/// as trocas acontecem por trás dela.
class _Curtain extends StatelessWidget {
  const _Curtain({required this.meta, required this.title, this.message, required this.onRetry});
  final MetaPreview meta;
  final String title;
  final String? message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      const ColoredBox(color: Colors.black),
      Opacity(opacity: 0.28, child: NetImage(meta.backgroundUrl)),
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(radius: 1.1, colors: [Color(0x66000000), Color(0xF2000000)]),
        ),
      ),
      Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title.toUpperCase(),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Sx.title(20),
              ),
              const SizedBox(height: 22),
              if (message == null)
                const _Spinner()
              else ...[
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: Sx.prose(size: 14, color: Sx.textSecondary),
                ),
                const SizedBox(height: 18),
                SxButton(
                  label: 'Tentar de novo',
                  icon: Icons.refresh_rounded,
                  kind: SxButtonKind.outline,
                  onTap: onRetry,
                ),
              ],
            ],
          ),
        ),
      ),
      SafeArea(
        child: Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: GlassIconButton(
              icon: Icons.arrow_back_rounded,
              tooltip: 'Voltar',
              onTap: () => Navigator.of(context).maybePop(),
            ),
          ),
        ),
      ),
    ],
  );
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) =>
      const SizedBox.square(dimension: 30, child: CircularProgressIndicator(strokeWidth: 2, color: Sx.textPrimary));
}

/// Áudio e legendas da fonte atual.
class _TracksSheet extends StatelessWidget {
  const _TracksSheet({
    required this.player,
    required this.plan,
    required this.source,
    required this.selectedExternal,
    required this.onUserPick,
    required this.onExternal,
  });
  final Player player;
  final PlaybackPlan? plan;
  final StreamSource? source;
  final String? selectedExternal;
  final VoidCallback onUserPick;
  final ValueChanged<SubtitleSource> onExternal;

  /// Até 4 legendas em pt-BR, 2 em pt-PT e 2 em inglês, as do mesmo lançamento primeiro.
  List<SubtitleSource> _externalChoices() {
    final all = sortSubtitles([...?source?.subtitles, ...?plan?.subtitles]);
    final out = <SubtitleSource>[];
    for (final (lang, n) in const [('pob', 4), ('por', 2), ('eng', 2)]) {
      final group = all.where((s) => s.lang == lang).toList()
        ..sort((a, b) => releaseMatch(b, source).compareTo(releaseMatch(a, source)));
      out.addAll(group.take(n));
    }
    return out;
  }

  static bool _real(String id) => id != 'auto' && id != 'no';

  @override
  Widget build(BuildContext context) {
    final external = _externalChoices();
    return StreamBuilder<Track>(
      stream: player.stream.track,
      initialData: player.state.track,
      builder: (context, snap) {
        final current = snap.data ?? player.state.track;
        final tracks = player.state.tracks;
        final audio = tracks.audio.where((a) => _real(a.id)).toList();
        final subs = tracks.subtitle.where((s) => _real(s.id) && !s.uri && !s.data).toList();
        final wide = MediaQuery.sizeOf(context).width > 560;

        final audioCol = _Column(
          title: 'ÁUDIO',
          children: [
            if (audio.isEmpty) _Option(label: 'Padrão', selected: true, onTap: () {}),
            for (final (i, a) in audio.indexed)
              _Option(
                label: _trackLabel(a.language, a.title, i),
                selected: current.audio.id == a.id,
                onTap: () => player.setAudioTrack(a),
              ),
          ],
        );
        final subsCol = _Column(
          title: 'LEGENDAS',
          children: [
            _Option(
              label: 'Desligadas',
              selected: current.subtitle.id == 'no' || current.subtitle.id == 'auto',
              onTap: () {
                onUserPick();
                player.setSubtitleTrack(SubtitleTrack.no());
              },
            ),
            for (final (i, s) in subs.indexed)
              _Option(
                label: _trackLabel(s.language, s.title, i),
                selected: current.subtitle.id == s.id,
                onTap: () {
                  onUserPick();
                  player.setSubtitleTrack(s);
                },
              ),
            for (final (i, s) in external.indexed)
              _Option(
                label: [
                  s.isBrazilian ? 'Português (Brasil)' : languageName(s.lang),
                  '${external.take(i + 1).where((e) => e.lang == s.lang).length}',
                  if (releaseMatch(s, source) >= 2) 'mesmo lançamento',
                ].join(' · '),
                selected: selectedExternal == s.url && (current.subtitle.data || current.subtitle.uri),
                onTap: () => onExternal(s),
              ),
          ],
        );

        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(0, 18, 0, 18),
            child: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: audioCol),
                      Expanded(child: subsCol),
                    ],
                  )
                : Column(children: [audioCol, const SizedBox(height: 12), subsCol]),
          ),
        );
      },
    );
  }

  static String _trackLabel(String? lang, String? title, int i) {
    final name = languageName(lang);
    final t = title?.trim();
    if (t == null || t.isEmpty || t.toLowerCase() == name.toLowerCase()) {
      return name == 'Faixa' ? 'Faixa ${i + 1}' : name;
    }
    return name == 'Faixa' ? t : '$name · $t';
  }
}

class _Column extends StatelessWidget {
  const _Column({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
        child: Text(title, style: Sx.eyebrow()),
      ),
      ...children,
    ],
  );
}

class _Option extends StatelessWidget {
  const _Option({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: selected ? const Icon(Icons.check_rounded, size: 18, color: Sx.textPrimary) : null,
          ),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Sx.ui(
                size: 13.5,
                weight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? Sx.textPrimary : Sx.textSecondary,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
