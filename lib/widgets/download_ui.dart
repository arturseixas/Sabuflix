import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../data/downloads.dart';
import '../data/models.dart';
import '../data/playback.dart';
import '../screens/shell.dart';
import 'playback_ui.dart';

/// Abre a lista de versões para baixar, do menor arquivo para o maior.
Future<void> showDownloadSheet(BuildContext context, MetaPreview meta, {Episode? episode}) async {
  final existing = Downloads.instance.forVideo(episode?.id ?? meta.id);
  if (existing != null && existing.state != DownloadState.failed) {
    openDownloadsTab(context);
    return;
  }
  final messenger = ScaffoldMessenger.maybeOf(context);
  final item = await showModalBottomSheet<DownloadItem>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Sx.glassStrong,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => _DownloadSheet(meta: meta, episode: episode),
  );
  if (item == null || !context.mounted) return;
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(item.state == DownloadState.failed
            ? 'Não foi possível iniciar o download de “${item.title}”.'
            : 'Baixando “${item.title}”.'),
        action: SnackBarAction(label: 'Ver', textColor: Sx.textPrimary, onPressed: () => openDownloadsTab(context)),
      ),
    );
}

/// Vai para a aba Downloads, saindo das telas abertas por cima.
void openDownloadsTab(BuildContext context) {
  Navigator.of(context, rootNavigator: true).popUntil((r) => r.isFirst);
  Shell.tab.value = AppShellTabs.downloads;
}

class _DownloadSheet extends StatefulWidget {
  const _DownloadSheet({required this.meta, this.episode});
  final MetaPreview meta;
  final Episode? episode;

  @override
  State<_DownloadSheet> createState() => _DownloadSheetState();
}

class _DownloadSheetState extends State<_DownloadSheet> {
  late Future<(List<DownloadOption>, bool)> _future = _load();
  bool _starting = false;

  Future<(List<DownloadOption>, bool)> _load() => downloadOptions(
    Playback.instance,
    widget.meta.type,
    widget.episode?.id ?? widget.meta.id,
    Playback.instance.mode,
  );

  Future<void> _pick(DownloadOption o) async {
    if (_starting) return;
    setState(() => _starting = true);
    HapticFeedback.lightImpact();
    final item = await Downloads.instance.start(
      meta: widget.meta,
      episode: widget.episode,
      option: o,
      mode: Playback.instance.mode,
    );
    if (mounted) Navigator.of(context).pop(item);
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.episode;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 10),
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(color: Sx.strong, borderRadius: BorderRadius.circular(2)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
            child: Row(
              children: [
                Expanded(child: Text('BAIXAR', style: Sx.title(16))),
                AudioModeToggle(compact: true, onChanged: (_) => setState(() => _future = _load())),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Text(
              e == null ? widget.meta.name : '${widget.meta.name} · T${e.season}:E${e.number}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Sx.ui(size: 12.5, color: Sx.textSecondary, weight: FontWeight.w400),
            ),
          ),
          Flexible(
            child: FutureBuilder<(List<DownloadOption>, bool)>(
              future: _future,
              builder: (context, snap) {
                if (!snap.hasData) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox.square(dimension: 26, child: CircularProgressIndicator(strokeWidth: 2)),
                        const SizedBox(height: 14),
                        Text('Conferindo tamanhos…', style: Sx.ui(size: 12.5, color: Sx.textSecondary)),
                      ],
                    ),
                  );
                }
                final (list, dubbedMissing) = snap.data!;
                if (list.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
                    child: Text(
                      'Nenhuma versão disponível para baixar agora.',
                      textAlign: TextAlign.center,
                      style: Sx.prose(size: 14, color: Sx.textSecondary),
                    ),
                  );
                }
                return ListView(
                  shrinkWrap: true,
                  padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 16),
                  children: [
                    if (dubbedMissing)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                        child: Text(
                          'Sem versão dublada. Estas são legendadas.',
                          style: Sx.ui(size: 12.5, color: Sx.textSecondary, weight: FontWeight.w400),
                        ),
                      ),
                    for (final (i, o) in list.indexed)
                      _OptionTile(option: o, smallest: i == 0, enabled: !_starting, onTap: () => _pick(o)),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({required this.option, required this.smallest, required this.enabled, required this.onTap});
  final DownloadOption option;
  final bool smallest;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = option.source;
    final details = [s.audioLabel, if (s.hevc) 'HEVC', if (s.hdr) 'HDR', if (s.remux) 'Remux'].join(' · ');
    return InkWell(
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        child: Row(
          children: [
            SizedBox(
              width: 76,
              child: Text(option.sizeLabel ?? '—', style: Sx.ui(size: 14, weight: FontWeight.w700)),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(s.qualityLabel, style: Sx.ui(size: 13.5, weight: FontWeight.w600)),
                      if (smallest) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(color: Sx.textPrimary, borderRadius: BorderRadius.circular(4)),
                          child: Text('MENOR', style: Sx.eyebrow(color: Sx.canvas, size: 9)),
                        ),
                      ],
                    ],
                  ),
                  Text(
                    details,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Sx.ui(size: 12, color: Sx.textSecondary, weight: FontWeight.w400),
                  ),
                ],
              ),
            ),
            const Icon(Icons.download_rounded, size: 20, color: Sx.textSecondary),
          ],
        ),
      ),
    );
  }
}

/// Ícone de download que mostra o estado: baixar, progresso, pausado, pronto.
class DownloadIcon extends StatelessWidget {
  const DownloadIcon({super.key, required this.videoId, required this.onTap, this.size = 40, this.bordered = true});
  final String videoId;
  final VoidCallback onTap;
  final double size;
  final bool bordered;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Downloads.instance,
    builder: (context, _) {
      final item = Downloads.instance.forVideo(videoId);
      final icon = switch (item?.state) {
        null || DownloadState.failed => Icons.download_rounded,
        DownloadState.done => Icons.download_done_rounded,
        DownloadState.paused => Icons.pause_rounded,
        _ => Icons.arrow_downward_rounded,
      };
      final active = item != null && (item.isActive || item.state == DownloadState.paused);
      return Tooltip(
        message: item?.isDone == true ? 'Baixado' : 'Baixar',
        child: Material(
          color: bordered ? const Color(0x0DFFFFFF) : Colors.transparent,
          shape: CircleBorder(side: bordered ? const BorderSide(color: Sx.strong) : BorderSide.none),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox.square(
              dimension: size,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (active)
                    SizedBox.square(
                      dimension: size - 6,
                      child: CircularProgressIndicator(
                        value: item.progress > 0 ? item.progress : null,
                        strokeWidth: 2,
                        color: Sx.textPrimary,
                        backgroundColor: Sx.hairline,
                      ),
                    ),
                  Icon(icon, size: size * 0.46, color: Sx.textPrimary),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
