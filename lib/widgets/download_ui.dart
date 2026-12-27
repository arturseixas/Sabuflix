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
  List<DownloadOption> _options = const [];
  bool _dubbedMissing = false;
  bool _loading = true;
  bool _starting = false;
  int _search = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final search = ++_search;
    final mode = Playback.instance.mode;
    void update(List<DownloadOption> options, bool dubbedMissing, {required bool loading}) {
      if (!mounted || search != _search) return;
      setState(() {
        _options = options;
        _dubbedMissing = dubbedMissing;
        _loading = loading;
      });
    }

    update(const [], false, loading: true);
    try {
      final (options, dubbedMissing) = await downloadOptions(
        Playback.instance, widget.meta.type, widget.episode?.id ?? widget.meta.id, mode,
        onOptions: (options, dubbedMissing) => update(options, dubbedMissing, loading: true),
      );
      update(options, dubbedMissing, loading: false);
    } catch (_) {
      update(_options, _dubbedMissing, loading: false);
    }
  }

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
                AudioModeToggle(compact: true, onChanged: (_) => _load()),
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
            child: _options.isEmpty
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
                    child: _loading
                        ? const Center(
                            heightFactor: 1,
                            child: SizedBox.square(dimension: 26, child: CircularProgressIndicator(strokeWidth: 2)),
                          )
                        : Text(
                            'Nenhuma versão disponível para baixar agora.',
                            textAlign: TextAlign.center,
                            style: Sx.prose(size: 14, color: Sx.textSecondary),
                          ),
                  )
                : ListView(
                    shrinkWrap: true,
                    padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 16),
                    children: [
                      if (_dubbedMissing)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                          child: Text(
                            'Sem versão dublada. Estas são legendadas.',
                            style: Sx.ui(size: 12.5, color: Sx.textSecondary, weight: FontWeight.w400),
                          ),
                        ),
                      for (final (i, option) in _options.indexed)
                        _OptionTile(
                          key: ValueKey(option.source.url),
                          option: option,
                          smallest: !_loading && i == 0,
                          enabled: !_starting,
                          onTap: () => _pick(option),
                        ),
                      if (_loading)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                          child: Text(
                            'Conferindo outras versões…',
                            style: Sx.ui(size: 12.5, color: Sx.textSecondary),
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({super.key, required this.option, required this.smallest, required this.enabled, required this.onTap});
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
