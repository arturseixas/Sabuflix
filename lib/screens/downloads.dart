import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../data/downloads.dart';
import '../widgets/common.dart';
import '../widgets/update_ui.dart';
import 'player.dart';
import 'shell.dart';

/// Aba Downloads: o que está baixando e o que já dá para ver sem internet.
class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return ListenableBuilder(
      listenable: Downloads.instance,
      builder: (context, _) {
        final items = Downloads.instance.items;
        final used = formatBytes(Downloads.instance.usedBytes);
        return CustomScrollView(
          slivers: [
            const SliverToBoxAdapter(child: PageTitle('Downloads')),
            if (Platform.isWindows)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                  child: Wrap(
                    spacing: 16,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SxButton(
                        label: 'Abrir pasta',
                        icon: Icons.folder_open_rounded,
                        kind: SxButtonKind.outline,
                        onTap: () async {
                          final ok = await Downloads.instance.openFolder();
                          if (!ok && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Não foi possível abrir a pasta de downloads.')),
                            );
                          }
                        },
                      ),
                      Text(Downloads.instance.hasActive
                          ? 'Você pode minimizar o Sabuflix enquanto baixa.'
                          : 'Documentos / downloads',
                          style: Sx.ui(color: Sx.textSecondary)),
                    ],
                  ),
                ),
              ),
            if (items.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(40, 0, 40, bottom + 140),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.download_rounded, color: Sx.textMuted, size: 34),
                      const SizedBox(height: 14),
                      Text(
                        'Baixe filmes e episódios para assistir sem internet.',
                        textAlign: TextAlign.center,
                        style: Sx.prose(color: Sx.textSecondary),
                      ),
                      const SizedBox(height: 20),
                      SxButton(label: 'Explorar', kind: SxButtonKind.outline, onTap: () => Shell.tab.value = 1),
                      const SizedBox(height: 40),
                      const AppVersionFooter(),
                    ],
                  ),
                ),
              )
            else ...[
              if (used != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                    child: Text(
                      Platform.isWindows ? '$used no computador' : '$used no aparelho',
                      style: Sx.ui(size: 12.5, color: Sx.textSecondary, weight: FontWeight.w400),
                    ),
                  ),
                ),
              SliverList.list(children: [for (final i in items) _DownloadTile(item: i)]),
              const SliverToBoxAdapter(
                child: Padding(padding: EdgeInsets.only(top: 24), child: AppVersionFooter()),
              ),
              SliverToBoxAdapter(child: SizedBox(height: bottom + 110)),
            ],
          ],
        );
      },
    );
  }
}

class _DownloadTile extends StatelessWidget {
  const _DownloadTile({required this.item});
  final DownloadItem item;

  void _open(BuildContext context) {
    final d = Downloads.instance;
    switch (item.state) {
      case DownloadState.done:
        if (Platform.isWindows && d.playable(item.videoId) == null) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: const Text('Arquivo não encontrado no computador.'),
            action: SnackBarAction(label: 'Baixar novamente', onPressed: () => d.retry(item)),
          ));
          return;
        }
        openPlayer(context, item.meta, episode: item.asEpisode);
      case DownloadState.failed:
        d.retry(item);
      case DownloadState.paused:
        d.resume(item);
      case DownloadState.queued || DownloadState.running:
        d.pause(item);
    }
  }

  Future<void> _menu(BuildContext context) async {
    HapticFeedback.selectionClick();
    final delete = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Sx.glassStrong,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(0, 18, 0, MediaQuery.paddingOf(context).bottom + 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Sx.ui(size: 14.5, weight: FontWeight.w600),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: Sx.textPrimary),
              title: Text(item.isDone ? 'Apagar do aparelho' : 'Cancelar download', style: Sx.ui(size: 14)),
              onTap: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      ),
    );
    if (delete == true) await Downloads.instance.delete(item);
  }

  @override
  Widget build(BuildContext context) {
    final i = item;
    final size = formatBytes(i.sizeBytes);
    final status = switch (i.state) {
      DownloadState.done => [i.quality, size, i.mode.label].whereType<String>().join(' · '),
      DownloadState.queued => 'Na fila',
      DownloadState.running => [
        '${(i.progress * 100).floor()}%',
        if (size != null) 'de $size',
        if (i.speed > 0) '${i.speed.toStringAsFixed(1).replaceAll('.', ',')} MB/s',
      ].join(' · '),
      DownloadState.paused => 'Pausado · ${(i.progress * 100).floor()}%',
      DownloadState.failed => 'Falhou · tentar novamente',
    };
    final action = switch (i.state) {
      DownloadState.done => Icons.play_arrow_rounded,
      DownloadState.failed => Icons.refresh_rounded,
      DownloadState.paused => Icons.play_arrow_rounded,
      _ => Icons.pause_rounded,
    };
    final image = i.isEpisode ? (i.episodeThumb ?? i.meta.backgroundUrl) : i.meta.backgroundUrl;

    return InkWell(
      onTap: () => _open(context),
      onLongPress: () => _menu(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 9),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                width: 124,
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      NetImage(image, fallbackText: i.meta.name),
                      if (!i.isDone) const ColoredBox(color: Color(0x66000000)),
                      Center(child: Icon(action, color: Colors.white, size: 28)),
                      if (!i.isDone)
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: LinearProgressIndicator(
                            value: i.state == DownloadState.queued ? null : i.progress,
                            minHeight: 3,
                            backgroundColor: const Color(0x55000000),
                            color: Sx.textPrimary,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    i.meta.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Sx.ui(size: 14, weight: FontWeight.w600),
                  ),
                  if (i.isEpisode)
                    Text(
                      'T${i.season}:E${i.episode}${i.episodeTitle != null ? ' · ${i.episodeTitle}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Sx.ui(size: 12.5, color: Sx.textSecondary, weight: FontWeight.w400),
                    ),
                  const SizedBox(height: 3),
                  Text(
                    status,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Sx.ui(
                      size: 12,
                      color: i.state == DownloadState.failed ? const Color(0xFFE5484D) : Sx.textMuted,
                      weight: FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
            if (Platform.isWindows && MediaQuery.sizeOf(context).width > 640)
              IconButton(
                tooltip: switch (i.state) {
                  DownloadState.done => 'Assistir offline',
                  DownloadState.failed => 'Tentar novamente',
                  DownloadState.paused => 'Retomar',
                  _ => 'Pausar',
                },
                onPressed: () => _open(context),
                icon: Icon(action, color: Sx.textPrimary),
              ),
            IconButton(
              tooltip: 'Opções',
              onPressed: () => _menu(context),
              icon: const Icon(Icons.more_vert_rounded, color: Sx.textSecondary, size: 20),
            ),
          ],
        ),
      ),
    );
  }
}
