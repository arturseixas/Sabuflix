import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../cast/devices.dart';
import '../cast/session.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../data/streams.dart';
import '../data/subtitles.dart';
import 'external_ui.dart';
import 'common.dart';

/// Escolhe a TV e começa a transmitir. Retorna true se começou.
Future<bool> castTo(
  BuildContext context,
  MetaPreview meta, {
  Episode? episode,
  Duration? from,
  bool indianTitle = false,
}) async {
  final device = await showModalBottomSheet<CastDevice>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Sx.glassStrong,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => const _DevicesSheet(),
  );
  if (device == null || !context.mounted) return false;
  HapticFeedback.lightImpact();
  // Não espera: a tela de controle mostra o andamento.
  CastController.instance.start(device, meta, episode: episode, from: from, indianTitle: indianTitle);
  Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => const CastScreen()));
  return true;
}

/// Ícone de transmitir; aceso quando há transmissão.
class CastButton extends StatelessWidget {
  const CastButton({super.key, required this.onTap, this.glass = true});
  final VoidCallback onTap;
  final bool glass;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: CastController.instance,
    builder: (context, _) {
      final on = CastController.instance.active;
      final icon = on ? Icons.cast_connected_rounded : Icons.cast_rounded;
      if (!glass) {
        return IconButton(
          tooltip: 'Transmitir',
          onPressed: onTap,
          icon: Icon(icon, color: Sx.textPrimary),
        );
      }
      return GlassIconButton(icon: icon, tooltip: 'Transmitir para a TV', onTap: onTap);
    },
  );
}

class _DevicesSheet extends StatefulWidget {
  const _DevicesSheet();

  @override
  State<_DevicesSheet> createState() => _DevicesSheetState();
}

class _DevicesSheetState extends State<_DevicesSheet> {
  @override
  void initState() {
    super.initState();
    CastDiscovery.instance.scan();
  }

  static IconData _icon(CastDevice d) => switch (d.kind) {
    CastKind.chromecast => Icons.cast_rounded,
    CastKind.roku => Icons.live_tv_rounded,
    CastKind.dlna => Icons.tv_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return ListenableBuilder(
      listenable: CastDiscovery.instance,
      builder: (context, _) {
        final d = CastDiscovery.instance;
        final devices = d.devices;
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
          child: Padding(
            padding: EdgeInsets.fromLTRB(0, 20, 0, bottom + 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  child: Row(
                    children: [
                      Expanded(child: Text('TRANSMITIR', style: Sx.title(16))),
                      if (d.scanning)
                        const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      else
                        IconButton(
                          tooltip: 'Procurar de novo',
                          onPressed: d.scan,
                          icon: const Icon(Icons.refresh_rounded, color: Sx.textSecondary),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                if (devices.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 18, 22, 10),
                    child: Text(
                      d.scanning
                          ? 'Procurando TVs na sua rede…'
                          : 'Nenhuma TV encontrada.\n\n'
                                '• Celular e TV precisam estar no mesmo Wi-Fi.\n'
                                '• Roku: Configurações > Sistema > Configurações avançadas do sistema > '
                                'Controle por aplicativos móveis > Acesso à rede: Padrão.\n'
                                '• Samsung e LG: deixe a TV ligada (em repouso ela não responde).',
                      style: Sx.prose(size: 13.5, color: Sx.textSecondary),
                    ),
                  )
                else
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final device in devices)
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 2),
                            leading: Icon(_icon(device), color: Sx.textPrimary),
                            title: Text(
                              device.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Sx.ui(size: 14.5, weight: FontWeight.w600),
                            ),
                            subtitle: Text(
                              [device.brand, ?device.model].join(' · '),
                              style: Sx.ui(size: 12, color: Sx.textSecondary, weight: FontWeight.w400),
                            ),
                            onTap: () => Navigator.of(context).pop(device),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

String _clock(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  final mm = m.toString().padLeft(2, '0'), ss = s.toString().padLeft(2, '0');
  return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
}

/// Controle remoto da transmissão.
class CastScreen extends StatefulWidget {
  const CastScreen({super.key});

  @override
  State<CastScreen> createState() => _CastScreenState();
}

class _CastScreenState extends State<CastScreen> {
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Sx.overlay,
      child: Scaffold(
        body: ListenableBuilder(
          listenable: CastController.instance,
          builder: (context, _) {
            final c = CastController.instance;
            final meta = c.meta;
            if (meta == null) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (context.mounted) Navigator.of(context).maybePop();
              });
              return const SizedBox.shrink();
            }
            final e = c.episode;
            final status = c.status;
            final duration = status.duration;
            final canSeek = c.receiver?.canSeek ?? false;
            final busy = c.phase == CastPhase.connecting || c.phase == CastPhase.loading;
            final label = switch (c.phase) {
              CastPhase.connecting => 'Conectando à TV…',
              CastPhase.loading => 'Abrindo na TV…',
              CastPhase.playing => 'Tocando na TV',
              CastPhase.paused => 'Pausado',
              CastPhase.ended => 'Terminou',
              CastPhase.failed => c.message ?? 'Não deu certo.',
            };
            final fraction = duration == null || duration.inMilliseconds == 0
                ? 0.0
                : (status.position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);

            return Stack(
              fit: StackFit.expand,
              children: [
                Opacity(opacity: 0.35, child: NetImage(meta.backgroundUrl)),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x99080808), Color(0xE6080808), Sx.canvas],
                    ),
                  ),
                ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            GlassIconButton(
                              icon: Icons.keyboard_arrow_down_rounded,
                              tooltip: 'Minimizar',
                              onTap: () => Navigator.of(context).maybePop(),
                            ),
                            const Spacer(),
                            const Icon(Icons.cast_connected_rounded, size: 18, color: Sx.textSecondary),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                c.device?.name ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Sx.ui(size: 13, color: Sx.textSecondary),
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        Center(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: SizedBox(
                              width: 150,
                              height: 225,
                              child: NetImage(meta.posterUrl, fallbackText: meta.name),
                            ),
                          ),
                        ),
                        const SizedBox(height: 26),
                        Text(
                          meta.name.toUpperCase(),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Sx.title(22),
                        ),
                        if (e != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            'T${e.season}:E${e.number} · ${e.title}',
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Sx.ui(size: 13, color: Sx.textSecondary, weight: FontWeight.w400),
                          ),
                        ],
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (busy) ...[
                              const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 1.6)),
                              const SizedBox(width: 10),
                            ],
                            Flexible(
                              child: Text(
                                label,
                                textAlign: TextAlign.center,
                                style: Sx.ui(
                                  size: 13,
                                  color: c.phase == CastPhase.failed ? const Color(0xFFE5484D) : Sx.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (c.subtitle != null && c.phase != CastPhase.failed) ...[
                          const SizedBox(height: 6),
                          Text(
                            c.subtitle!.isBrazilian ? 'Legenda: Português (Brasil)' : 'Legenda: ${c.subtitle!.lang}',
                            textAlign: TextAlign.center,
                            style: Sx.ui(size: 11.5, color: Sx.textMuted, weight: FontWeight.w400),
                          ),
                        ],
                        const Spacer(),
                        if (duration != null && duration > Duration.zero) ...[
                          SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 3,
                              thumbShape: RoundSliderThumbShape(enabledThumbRadius: canSeek ? 7 : 0),
                              overlayShape: SliderComponentShape.noOverlay,
                              activeTrackColor: Sx.textPrimary,
                              inactiveTrackColor: Sx.hairline,
                              thumbColor: Sx.textPrimary,
                            ),
                            child: Slider(
                              value: _dragging ?? fraction,
                              onChanged: canSeek ? (v) => setState(() => _dragging = v) : null,
                              onChangeEnd: (v) {
                                setState(() => _dragging = null);
                                c.seekTo(Duration(milliseconds: (duration.inMilliseconds * v).round()));
                              },
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Text(_clock(status.position), style: Sx.ui(size: 11.5, color: Sx.textSecondary)),
                              const Spacer(),
                              Text(_clock(duration), style: Sx.ui(size: 11.5, color: Sx.textSecondary)),
                            ],
                          ),
                          const SizedBox(height: 18),
                        ],
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                              iconSize: 34,
                              tooltip: 'Voltar 10 s',
                              onPressed: busy ? null : c.replay,
                              icon: const Icon(Icons.replay_10_rounded, color: Sx.textPrimary),
                            ),
                            const SizedBox(width: 22),
                            Material(
                              color: Sx.textPrimary,
                              shape: const CircleBorder(),
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: busy || c.phase == CastPhase.failed ? null : c.togglePlay,
                                child: SizedBox.square(
                                  dimension: 72,
                                  child: Icon(
                                    c.phase == CastPhase.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                    size: 40,
                                    color: Sx.canvas,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 22),
                            IconButton(
                              iconSize: 34,
                              tooltip: 'Avançar 30 s',
                              onPressed: busy || !canSeek ? null : c.forward,
                              icon: Icon(Icons.forward_30_rounded, color: canSeek ? Sx.textPrimary : Sx.textMuted),
                            ),
                          ],
                        ),
                        const SizedBox(height: 22),
                        Row(
                          children: [
                            Expanded(
                              child: _SmallAction(
                                icon: Icons.subtitles_outlined,
                                label: 'Áudio e legenda',
                                onTap: busy || c.phase == CastPhase.failed
                                    ? null
                                    : () => _openSheet(context, const _CastTracksSheet()),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _SmallAction(
                                icon: Icons.tune_rounded,
                                label: 'Versão',
                                onTap: c.versions.isEmpty
                                    ? null
                                    : () => _openSheet(context, const _CastVersionsSheet()),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _SmallAction(
                                icon: Icons.open_in_new_rounded,
                                label: 'Web Video Caster',
                                onTap: c.source == null
                                    ? null
                                    : () => showExternalActions(
                                        context,
                                        source: c.source!,
                                        meta: meta,
                                        episode: e,
                                        subtitles: c.subtitleChoices,
                                      ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        SxButton(
                          label: 'Parar na TV',
                          icon: Icons.stop_rounded,
                          kind: SxButtonKind.outline,
                          expand: true,
                          onTap: () async {
                            await c.stop();
                            if (context.mounted) Navigator.of(context).maybePop();
                          },
                        ),
                        if (c.relayed && c.phase != CastPhase.failed) ...[
                          const SizedBox(height: 12),
                          Text(
                            'O vídeo passa pelo celular: mantenha o Sabuflix aberto e no Wi-Fi.',
                            textAlign: TextAlign.center,
                            style: Sx.ui(size: 11.5, color: Sx.textMuted, weight: FontWeight.w400),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Barrinha "Na TV" acima da navegação enquanto transmite.
class CastMiniBar extends StatelessWidget {
  const CastMiniBar({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: CastController.instance,
    builder: (context, _) {
      final c = CastController.instance;
      final meta = c.meta;
      if (!c.active || meta == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Glass(
              strong: true,
              radius: 14,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: () => Navigator.of(
                    context,
                    rootNavigator: true,
                  ).push(MaterialPageRoute<void>(builder: (_) => const CastScreen())),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
                    child: Row(
                      children: [
                        const Icon(Icons.cast_connected_rounded, size: 18, color: Sx.textPrimary),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                meta.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Sx.ui(size: 13, weight: FontWeight.w600),
                              ),
                              Text(
                                'Na TV · ${c.device?.name ?? ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Sx.ui(size: 11.5, color: Sx.textSecondary, weight: FontWeight.w400),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: c.phase == CastPhase.playing ? 'Pausar' : 'Tocar',
                          onPressed: c.togglePlay,
                          icon: Icon(
                            c.phase == CastPhase.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                            color: Sx.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

Future<void> _openSheet(BuildContext context, Widget sheet) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Sx.glassStrong,
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
  constraints: const BoxConstraints(maxWidth: 640),
  builder: (_) => sheet,
);

class _SmallAction extends StatelessWidget {
  const _SmallAction({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: onTap == null ? 0.4 : 1,
    child: Material(
      color: const Color(0x0DFFFFFF),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: Sx.strong),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          child: Column(
            children: [
              Icon(icon, size: 20, color: Sx.textPrimary),
              const SizedBox(height: 5),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: Sx.ui(size: 11, weight: FontWeight.w500),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _SheetOption extends StatelessWidget {
  const _SheetOption({required this.label, required this.selected, required this.onTap, this.detail});
  final String label;
  final String? detail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 11),
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: selected ? const Icon(Icons.check_rounded, size: 18, color: Sx.textPrimary) : null,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: Sx.ui(
                    size: 13.5,
                    weight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? Sx.textPrimary : Sx.textSecondary,
                  ),
                ),
                if (detail != null)
                  Text(
                    detail!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Sx.ui(size: 11.5, color: Sx.textMuted, weight: FontWeight.w400),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

Widget _sheetTitle(String t) => Padding(
  padding: const EdgeInsets.fromLTRB(22, 18, 22, 6),
  child: Text(t, style: Sx.eyebrow()),
);

Widget _sheetNote(String t) => Padding(
  padding: const EdgeInsets.fromLTRB(22, 4, 22, 10),
  child: Text(t, style: Sx.prose(size: 12.5, color: Sx.textMuted, height: 1.45)),
);

/// Legenda e áudio da TV.
class _CastTracksSheet extends StatelessWidget {
  const _CastTracksSheet();

  static String _subLabel(SubtitleSource s, int n) => switch (s.lang) {
    'pob' => 'Português (Brasil) · $n',
    'por' => 'Português (Portugal)',
    _ => 'Inglês',
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: CastController.instance,
    builder: (context, _) {
      final c = CastController.instance;
      final rx = c.receiver;
      final src = c.source;
      final choices = c.subtitleChoices;
      final audio = c.audioTracks;
      var n = 0;
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 14),
          children: [
            _sheetTitle('LEGENDA'),
            if (rx == null || !rx.canSubtitle)
              _sheetNote(
                'Esta TV não recebe legenda pelo celular. Para ver com legenda, use o Web Video Caster '
                '(botão na tela anterior).',
              )
            else ...[
              _SheetOption(
                label: 'Desligada',
                selected: c.subtitlesOff || c.subtitle == null,
                onTap: () => c.selectSubtitle(null),
              ),
              for (final s in choices)
                _SheetOption(
                  label: _subLabel(s, s.lang == 'pob' ? ++n : 0),
                  detail: [
                    if (src != null && releaseMatch(s, src) >= 2) 'mesmo lançamento do vídeo',
                    ?s.release,
                  ].join(' · '),
                  selected: !c.subtitlesOff && c.subtitle?.url == s.url,
                  onTap: () => c.selectSubtitle(s),
                ),
              if (!rx.liveSubtitleSwitch)
                _sheetNote('Ao trocar, a TV recebe o vídeo de novo, do mesmo ponto (leva alguns segundos).'),
            ],
            _sheetTitle('ÁUDIO'),
            if (audio.isEmpty)
              _sheetNote(
                'A TV toca o áudio principal do arquivo e não deixa escolher outro de fora. '
                'Para outro idioma, troque a versão (ex.: uma "Dublado" ou "Original").',
              )
            else
              for (final a in audio)
                _SheetOption(
                  label: a.name,
                  detail: a.language,
                  selected: c.activeAudioTrack == a.id,
                  onTap: () => c.selectAudio(a.id),
                ),
          ],
        ),
      );
    },
  );
}

/// Versões para a TV: troca do mesmo ponto.
class _CastVersionsSheet extends StatelessWidget {
  const _CastVersionsSheet();

  @override
  Widget build(BuildContext context) {
    final c = CastController.instance;
    final canResume = c.receiver?.canStartAt ?? false;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
      child: ListView(
        shrinkWrap: true,
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 14),
        children: [
          _sheetTitle('VERSÃO'),
          _sheetNote(
            canResume
                ? 'A TV recebe a versão escolhida do mesmo ponto.'
                : 'Esta TV recomeça o vídeo do início ao trocar de versão.',
          ),
          for (final (i, s) in c.versions.indexed)
            _SheetOption(
              label: '${s.qualityLabel} · ${s.audioLabel}',
              detail: s.detailLabel.isEmpty ? null : s.detailLabel,
              selected: i == c.currentVersion,
              onTap: () {
                Navigator.of(context).pop();
                if (i != c.currentVersion) c.selectVersion(i);
              },
            ),
        ],
      ),
    );
  }
}
