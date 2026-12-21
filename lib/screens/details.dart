import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/genres.dart';
import '../core/theme.dart';
import '../data/cinemeta.dart';
import '../data/library.dart';
import '../data/downloads.dart';
import '../data/models.dart';
import '../data/playback.dart';
import '../data/ratings.dart';
import '../data/reco_service.dart';
import '../widgets/actions.dart';
import '../widgets/cast_ui.dart';
import '../widgets/common.dart';
import '../widgets/download_ui.dart';
import '../widgets/playback_ui.dart';
import '../widgets/posters.dart';
import 'player.dart';

class DetailsScreen extends StatefulWidget {
  const DetailsScreen({super.key, required this.preview});
  final MetaPreview preview;

  @override
  State<DetailsScreen> createState() => _DetailsScreenState();
}

class _DetailsScreenState extends State<DetailsScreen> {
  late Future<MetaDetail> _future = _load();
  final _scroll = ScrollController();

  Future<MetaDetail> _load() async {
    final detail = await Cinemeta.instance.meta(widget.preview.type, widget.preview.id);
    // Séries: só agora se sabe o episódio; testa as fontes dele já.
    final target = nextEpisode(detail);
    if (target != null) {
      Playback.instance.prefetch(detail.preview.type, target.id, indianTitle: _isIndian(detail));
    }
    return detail;
  }

  @override
  void initState() {
    super.initState();
    Library.instance.markViewed(widget.preview);
    // Filmes: busca e testa as fontes enquanto a página carrega, para o
    // "Assistir" começar na hora.
    warmSources(widget.preview);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Sx.overlay,
      child: Scaffold(
        body: FutureBuilder<MetaDetail>(
          future: _future,
          builder: (context, snap) {
            final detail = snap.data;
            final meta = detail?.preview ?? widget.preview;
            return Stack(
              children: [
                CustomScrollView(
                  controller: _scroll,
                  slivers: [
                    SliverToBoxAdapter(
                      child: _Top(
                        meta: meta,
                        child: _Header(meta: meta, detail: detail, loading: !snap.hasData && !snap.hasError),
                      ),
                    ),
                    if (snap.hasError)
                      SliverToBoxAdapter(
                        child: ErrorNote(
                          message: snap.error.toString(),
                          onRetry: () => setState(() => _future = _load()),
                        ),
                      )
                    else if (detail != null) ...[
                      SliverToBoxAdapter(
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 900),
                            child: _Body(detail: detail),
                          ),
                        ),
                      ),
                      SliverToBoxAdapter(child: _Similar(detail: detail)),
                    ],
                    SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 30)),
                  ],
                ),
                _TopActions(meta: meta, detail: detail, controller: _scroll),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TopActions extends StatelessWidget {
  const _TopActions({required this.meta, required this.detail, required this.controller});
  final MetaPreview meta;
  final MetaDetail? detail;
  final ScrollController controller;

  void _cast(BuildContext context) {
    final d = detail;
    if (meta.isSeries && d == null) return; // ainda não se sabe o episódio
    castTo(context, meta, episode: d == null ? null : nextEpisode(d), indianTitle: _isIndian(d));
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, child) {
        final t = controller.hasClients ? (controller.offset / 300).clamp(0.0, 1.0) : 0.0;
        return Container(
          padding: EdgeInsets.fromLTRB(14, top + 8, 14, 10),
          decoration: BoxDecoration(
            color: Sx.canvas.withValues(alpha: t),
            border: Border(
              bottom: BorderSide(color: Sx.hairline.withValues(alpha: 0.08 * t)),
            ),
          ),
          child: Row(
            children: [
              GlassIconButton(
                icon: Icons.arrow_back_rounded,
                tooltip: 'Voltar',
                onTap: () => Navigator.of(context).maybePop(),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Opacity(
                  opacity: t,
                  child: Text(
                    meta.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Sx.ui(size: 14, weight: FontWeight.w600),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              CastButton(onTap: () => _cast(context)),
              const SizedBox(width: 8),
              ListenableBuilder(
                listenable: Library.instance,
                builder: (context, _) {
                  final inList = Library.instance.contains(meta);
                  return GlassIconButton(
                    icon: inList ? Icons.bookmark_rounded : Icons.bookmark_add_outlined,
                    tooltip: inList ? 'Remover da lista' : 'Adicionar à lista',
                    onTap: () => toggleMyList(context, meta),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Imagem de fundo com o cabeçalho sobreposto à sua parte de baixo.
class _Top extends StatelessWidget {
  const _Top({required this.meta, required this.child});
  final MetaPreview meta;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final height = (size.width >= 700 ? size.height * 0.62 : size.width * 1.05).clamp(320.0, 640.0).floorToDouble();
    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              NetImage(meta.backgroundUrl, alignment: const Alignment(0.2, -0.3)),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0, 0.3, 0.72, 0.96],
                    colors: [Color(0x99080808), Color(0x00080808), Color(0xB3080808), Sx.canvas],
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(20, height - 100, 20, 0),
          child: Center(
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 860), child: child),
          ),
        ),
      ],
    );
  }
}

/// Episódio para o botão principal de uma série: o que estava em andamento,
/// o seguinte ao último terminado, ou o primeiro.
Episode? nextEpisode(MetaDetail d) {
  if (d.episodes.isEmpty) return null;
  final regular = d.episodes.where((e) => e.season > 0).toList();
  final pool = regular.isEmpty ? d.episodes : regular;
  final last = Playback.instance.lastEpisode(d.preview.id);
  final i = last == null ? -1 : pool.indexWhere((e) => e.id == last);
  if (i < 0) return pool.first;
  if (Playback.instance.progress(last!) != null) return pool[i];
  return i + 1 < pool.length ? pool[i + 1] : pool[i];
}

bool _isIndian(MetaDetail? d) => d?.country?.toLowerCase().contains('india') ?? false;

class _Header extends StatelessWidget {
  const _Header({required this.meta, required this.detail, required this.loading});
  final MetaPreview meta;
  final MetaDetail? detail;
  final bool loading;

  Future<void> _versions(BuildContext context, MetaDetail d) async {
    final ep = nextEpisode(d);
    final choice = await showVersionsSheet(
      context,
      type: meta.type,
      videoId: ep?.id ?? meta.id,
      indianTitle: _isIndian(d),
      currentUrl: null,
      meta: meta,
      episode: ep,
    );
    if (choice == null || !context.mounted) return;
    await openPlayer(context, meta, episode: ep, preferred: choice.source, indianTitle: _isIndian(d));
  }

  @override
  Widget build(BuildContext context) {
    final d = detail;
    final wide = MediaQuery.sizeOf(context).width >= 700;
    final trailer = d?.trailers.isNotEmpty == true ? d!.trailers.first : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          meta.name.toUpperCase(),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: Sx.title(wide ? 44 : (meta.name.length > 18 ? 24 : 30)),
        ),
        const SizedBox(height: 14),
        MetaLine(
          [meta.yearLabel, d?.runtime, if (meta.genres.isNotEmpty) genrePt(meta.genres.first)],
          rating: meta.rating,
          size: 13,
        ),
        const SizedBox(height: 22),
        ListenableBuilder(
          listenable: Playback.instance,
          builder: (context, _) {
            final ep = d == null ? null : nextEpisode(d);
            final videoId = ep?.id ?? meta.id;
            final progress = Playback.instance.progress(videoId);
            final resume = progress != null && progress.resumable;
            final epLabel = ep == null ? '' : ' T${ep.season}:E${ep.number}';
            final canPlay = d != null && (!meta.isSeries || ep != null);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SxButton(
                  label: loading ? 'Carregando…' : '${resume ? 'Continuar' : 'Assistir'}$epLabel',
                  icon: Icons.play_arrow_rounded,
                  expand: true,
                  onTap: canPlay ? () => openPlayer(context, meta, episode: ep, indianTitle: _isIndian(d)) : null,
                ),
                if (resume) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: progress.fraction,
                      minHeight: 2.5,
                      backgroundColor: Sx.hairline,
                      color: Sx.textPrimary,
                    ),
                  ),
                ],
              ],
            );
          },
        ),
        if (Platform.isWindows && !meta.isSeries) ...[
          const SizedBox(height: 12),
          ListenableBuilder(
            listenable: Downloads.instance,
            builder: (context, _) {
              final item = Downloads.instance.forVideo(meta.id);
              final label = switch (item?.state) {
                null || DownloadState.failed => 'Baixar',
                DownloadState.done => 'Ver em Downloads',
                DownloadState.paused => 'Download pausado',
                DownloadState.queued => 'Na fila',
                DownloadState.running => 'Baixando · ${(item!.progress * 100).floor()}%',
              };
              return SxButton(
                label: label,
                icon: item?.isDone == true ? Icons.download_done_rounded : Icons.download_rounded,
                expand: true,
                kind: SxButtonKind.outline,
                onTap: () => showDownloadSheet(context, meta),
              );
            },
          ),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: AudioModeToggle(compact: MediaQuery.sizeOf(context).width < 420),
                ),
              ),
            ),
            const SizedBox(width: 8),
            if (trailer != null) ...[
              _RoundAction(icon: Icons.movie_outlined, tooltip: 'Trailer', onTap: () => playTrailer(context, trailer)),
              const SizedBox(width: 8),
            ],
            _RoundAction(
              icon: Icons.tune_rounded,
              tooltip: 'Versões',
              onTap: d == null ? null : () => _versions(context, d),
            ),
            const SizedBox(width: 8),
            if (!Platform.isWindows && !meta.isSeries) ...[
              DownloadIcon(videoId: meta.id, onTap: () => showDownloadSheet(context, meta)),
              const SizedBox(width: 8),
            ],
            ListenableBuilder(
              listenable: Library.instance,
              builder: (context, _) {
                final inList = Library.instance.contains(meta);
                return _RoundAction(
                  icon: inList ? Icons.check_rounded : Icons.add_rounded,
                  tooltip: inList ? 'Remover da lista' : 'Adicionar à lista',
                  onTap: () => toggleMyList(context, meta),
                );
              },
            ),
          ],
        ),
        if (meta.description != null) ...[
          const SizedBox(height: 24),
          Text(meta.description!, style: Sx.prose(color: const Color(0xFFCFCFCF))),
        ],
        const SizedBox(height: 18),
        _RateRow(meta: meta),
        if (loading) ...[
          const SizedBox(height: 24),
          const Skeleton(height: 12, radius: 3),
          const SizedBox(height: 10),
          const Skeleton(width: 220, height: 12, radius: 3),
        ],
      ],
    );
  }
}

/// Botão redondo de contorno fino (trailer, versões, lista).
class _RoundAction extends StatelessWidget {
  const _RoundAction({required this.icon, required this.tooltip, required this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Opacity(
      opacity: onTap == null ? 0.4 : 1,
      child: Material(
        color: const Color(0x0DFFFFFF),
        shape: const CircleBorder(side: BorderSide(color: Sx.strong)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox.square(dimension: 40, child: Icon(icon, size: 19, color: Sx.textPrimary)),
        ),
      ),
    ),
  );
}

class _Body extends StatelessWidget {
  const _Body({required this.detail});
  final MetaDetail detail;

  @override
  Widget build(BuildContext context) {
    final d = detail;
    final credits = <(String, String)>[
      if (d.director.isNotEmpty) ('Direção', d.director.take(3).join(', ')),
      if (d.cast.isNotEmpty) ('Elenco', d.cast.take(4).join(', ')),
    ];

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (credits.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: _Credits(credits: credits),
            ),
          if (d.episodes.isNotEmpty) ...[const SizedBox(height: 36), _Episodes(detail: d)],
          if (d.trailers.length > 1) ...[
            const SizedBox(height: 36),
            const SectionHeader(title: 'Trailers'),
            _TrailerRow(trailers: d.trailers),
          ],
          const SizedBox(height: 36),
        ],
      ),
    );
  }
}

class _Credits extends StatelessWidget {
  const _Credits({required this.credits});
  final List<(String, String)> credits;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (label, value) in credits)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$label  ',
                    style: Sx.ui(size: 13, color: Sx.textMuted, weight: FontWeight.w400),
                  ),
                  TextSpan(
                    text: value,
                    style: Sx.ui(size: 13, color: Sx.textSecondary, weight: FontWeight.w400),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Episodes extends StatefulWidget {
  const _Episodes({required this.detail});
  final MetaDetail detail;

  @override
  State<_Episodes> createState() => _EpisodesState();
}

class _EpisodesState extends State<_Episodes> {
  late int _season = widget.detail.seasons.firstWhere((s) => s > 0, orElse: () => widget.detail.seasons.first);
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final seasons = widget.detail.seasons;
    final eps = widget.detail.episodes.where((e) => e.season == _season).toList();
    final visible = _expanded ? eps : eps.take(8).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'Episódios'),
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: seasons.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) => SxChip(
              label: seasons[i] == 0 ? 'Especiais' : 'Temporada ${seasons[i]}',
              selected: seasons[i] == _season,
              onTap: () => setState(() {
                _season = seasons[i];
                _expanded = false;
              }),
            ),
          ),
        ),
        const SizedBox(height: 16),
        for (final e in visible) _EpisodeTile(episode: e, detail: widget.detail),
        if (eps.length > visible.length)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: SxButton(
              label: 'Ver todos os ${eps.length} episódios',
              kind: SxButtonKind.outline,
              expand: true,
              onTap: () => setState(() => _expanded = true),
            ),
          ),
      ],
    );
  }
}

class _EpisodeTile extends StatelessWidget {
  const _EpisodeTile({required this.episode, required this.detail});
  final Episode episode;
  final MetaDetail detail;

  static const _months = ['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'];

  @override
  Widget build(BuildContext context) {
    final e = episode;
    final date = e.released == null ? null : '${e.released!.day} ${_months[e.released!.month - 1]} ${e.released!.year}';
    final progress = Playback.instance.progress(e.id);
    return InkWell(
      onTap: () => openPlayer(context, detail.preview, episode: e, indianTitle: _isIndian(detail)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                width: 132,
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      NetImage(e.thumbnail),
                      const Center(child: Icon(Icons.play_circle_outline_rounded, color: Color(0xCCFFFFFF), size: 30)),
                      if (progress != null)
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: LinearProgressIndicator(
                            value: progress.fraction,
                            minHeight: 2.5,
                            backgroundColor: const Color(0x55000000),
                            color: Sx.textPrimary,
                          ),
                        ),
                      Align(
                        alignment: Alignment.bottomLeft,
                        child: Container(
                          margin: const EdgeInsets.all(6),
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xB3000000),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'E${e.number.toString().padLeft(2, '0')}',
                            style: Sx.ui(size: 10, weight: FontWeight.w600),
                          ),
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
                    e.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Sx.ui(size: 13.5, weight: FontWeight.w600),
                  ),
                  if (date != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      date,
                      style: Sx.ui(size: 11, color: Sx.textMuted, weight: FontWeight.w400),
                    ),
                  ],
                  if (e.overview != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      e.overview!,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: Sx.prose(size: 12.5, color: Sx.textSecondary, height: 1.5),
                    ),
                  ],
                ],
              ),
            ),
            DownloadIcon(
              videoId: e.id,
              size: 36,
              bordered: false,
              onTap: () => showDownloadSheet(context, detail.preview, episode: e),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrailerRow extends StatelessWidget {
  const _TrailerRow({required this.trailers});
  final List<Trailer> trailers;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 113,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      itemCount: trailers.length,
      separatorBuilder: (_, _) => const SizedBox(width: 12),
      itemBuilder: (context, i) {
        final t = trailers[i];
        return SizedBox(
          width: 200,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      NetImage(t.thumbnail),
                      const ColoredBox(color: Color(0x40000000)),
                      const Center(child: Icon(Icons.play_circle_outline_rounded, color: Colors.white, size: 38)),
                      Material(
                        type: MaterialType.transparency,
                        child: InkWell(onTap: () => playTrailer(context, t)),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// "Gostei" / "Não é pra mim": ensina a recomendação.
class _RateRow extends StatelessWidget {
  const _RateRow({required this.meta});
  final MetaPreview meta;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Ratings.instance,
    builder: (context, _) {
      final v = Ratings.instance.valueOf(meta.id);
      Widget chip(int value, IconData on, IconData off, String label) => SxChip(
        label: label,
        icon: v == value ? on : off,
        selected: v == value,
        onTap: () {
          HapticFeedback.selectionClick();
          Ratings.instance.rate(meta, value);
        },
      );
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          chip(1, Icons.thumb_up_rounded, Icons.thumb_up_outlined, 'Gostei'),
          chip(-1, Icons.thumb_down_rounded, Icons.thumb_down_outlined, 'Não é pra mim'),
        ],
      );
    },
  );
}

/// Semelhantes: parecidos com este título, do jeito da pessoa, e o que os fãs dele também viram.
class _Similar extends StatefulWidget {
  const _Similar({required this.detail});
  final MetaDetail detail;

  @override
  State<_Similar> createState() => _SimilarState();
}

class _SimilarState extends State<_Similar> {
  late final Future<List<MetaPreview>> _future = RecoService.instance.similarTo(widget.detail);

  @override
  Widget build(BuildContext context) => FutureBuilder<List<MetaPreview>>(
    future: _future,
    builder: (context, snap) {
      final width = rowPosterWidth(context);
      final items = snap.data;
      if (snap.hasError || (items != null && items.isEmpty)) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(title: 'Semelhantes'),
          if (items == null) PosterRowSkeleton(posterWidth: width) else PosterRow(items: items, posterWidth: width),
        ],
      );
    },
  );
}
