import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/genres.dart';
import '../core/theme.dart';
import '../data/cinemeta.dart';
import '../data/library.dart';
import '../data/models.dart';
import '../widgets/actions.dart';
import '../widgets/common.dart';
import '../widgets/posters.dart';
import 'shell.dart';

class DetailsScreen extends StatefulWidget {
  const DetailsScreen({super.key, required this.preview});
  final MetaPreview preview;

  @override
  State<DetailsScreen> createState() => _DetailsScreenState();
}

class _DetailsScreenState extends State<DetailsScreen> {
  late Future<MetaDetail> _future = _load();
  final _scroll = ScrollController();

  Future<MetaDetail> _load() => Cinemeta.instance.meta(widget.preview.type, widget.preview.id);

  @override
  void initState() {
    super.initState();
    Library.instance.markViewed(widget.preview);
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
                      if (detail.preview.genres.isNotEmpty)
                        SliverToBoxAdapter(
                          child: CatalogSection(
                            eyebrow: 'Na mesma sintonia',
                            title: 'Mais de ${genrePt(detail.preview.genres.first)}',
                            type: meta.type,
                            catalogId: 'top',
                            genre: detail.preview.genres.first,
                            exclude: {meta.id},
                          ),
                        ),
                    ],
                    SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 30)),
                  ],
                ),
                _TopActions(meta: meta, controller: _scroll),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TopActions extends StatelessWidget {
  const _TopActions({required this.meta, required this.controller});
  final MetaPreview meta;
  final ScrollController controller;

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
                    meta.name.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Sx.eyebrow(color: Sx.textPrimary, size: 11),
                  ),
                ),
              ),
              const SizedBox(width: 12),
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
          padding: EdgeInsets.fromLTRB(20, height - 80, 20, 0),
          child: Center(
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 860), child: child),
          ),
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.meta, required this.detail, required this.loading});
  final MetaPreview meta;
  final MetaDetail? detail;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final d = detail;
    final wide = MediaQuery.sizeOf(context).width >= 700;
    final trailer = d?.trailers.isNotEmpty == true ? d!.trailers.first : null;
    final seasons = d?.seasons.where((s) => s > 0).length ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Container(
              width: wide ? 150 : 104,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                boxShadow: const [BoxShadow(color: Color(0xCC000000), blurRadius: 30, offset: Offset(0, 14))],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: AspectRatio(
                  aspectRatio: 2 / 3,
                  child: NetImage(meta.posterUrl, fallbackText: meta.name),
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [
                      meta.isSeries ? 'Série' : 'Filme',
                      if (seasons > 0) '$seasons ${seasons == 1 ? 'temporada' : 'temporadas'}',
                    ].join('  ·  ').toUpperCase(),
                    style: Sx.eyebrow(color: const Color(0xFFBDBDBD), size: 9.5),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    meta.name.toUpperCase(),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: Sx.title(wide ? 40 : (meta.name.length > 18 ? 21 : 26)),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        MetaLine([meta.yearLabel, d?.runtime, d?.country?.split(',').first.trim()], rating: meta.rating, size: 13),
        if (meta.genres.isNotEmpty) ...[
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final g in meta.genres.take(4))
                _GenreTag(
                  label: genrePt(g),
                  onTap: () {
                    Navigator.of(context).popUntil((r) => r.isFirst);
                    Shell.openExplore(ExploreQuery(type: meta.type, genre: g));
                  },
                ),
            ],
          ),
        ],
        const SizedBox(height: 24),
        Row(
          children: [
            Expanded(
              child: SxButton(
                label: loading ? 'Carregando…' : (trailer != null ? 'Assistir trailer' : 'Sem trailer'),
                icon: Icons.play_arrow_rounded,
                expand: true,
                onTap: trailer == null ? null : () => playTrailer(context, trailer),
              ),
            ),
            const SizedBox(width: 10),
            ListenableBuilder(
              listenable: Library.instance,
              builder: (context, _) {
                final inList = Library.instance.contains(meta);
                return SxButton(
                  label: inList ? 'Na lista' : 'Lista',
                  icon: inList ? Icons.check_rounded : Icons.add_rounded,
                  kind: SxButtonKind.outline,
                  onTap: () => toggleMyList(context, meta),
                );
              },
            ),
          ],
        ),
        const SizedBox(height: 26),
        if (meta.description != null) ...[
          Text('SINOPSE', style: Sx.eyebrow(color: Sx.textMuted, size: 9.5)),
          const SizedBox(height: 10),
          Text(meta.description!, style: Sx.prose(size: 15.5, color: const Color(0xFFE6E6E6))),
        ],
        if (loading) ...[
          const SizedBox(height: 26),
          const Skeleton(height: 12, radius: 3),
          const SizedBox(height: 10),
          const Skeleton(width: 220, height: 12, radius: 3),
        ],
      ],
    );
  }
}

class _GenreTag extends StatelessWidget {
  const _GenreTag({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(4),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: Sx.strong),
      ),
      child: Text(
        label.toUpperCase(),
        style: Sx.eyebrow(color: Sx.textSecondary, size: 9).copyWith(letterSpacing: 1.4),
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
      if (d.writer.isNotEmpty) ('Roteiro', d.writer.take(3).join(', ')),
      if (d.cast.isNotEmpty) ('Elenco', d.cast.take(6).join(', ')),
      if (d.country != null) ('País', d.country!),
      if (d.awards != null) ('Prêmios', d.awards!),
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
            const SectionHeader(eyebrow: 'Edição & extras', title: 'Trailers'),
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
    return Container(
      decoration: BoxDecoration(
        color: Sx.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Sx.hairline),
      ),
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 6),
      child: Column(
        children: [
          for (var i = 0; i < credits.length; i++)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 13),
              decoration: BoxDecoration(
                border: i == credits.length - 1 ? null : const Border(bottom: BorderSide(color: Sx.hairline)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 84,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(credits[i].$1.toUpperCase(), style: Sx.eyebrow(color: Sx.textMuted, size: 9)),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      credits[i].$2,
                      style: Sx.ui(size: 13.5, weight: FontWeight.w400, color: const Color(0xFFDADADA)),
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
        SectionHeader(eyebrow: '${eps.length} episódios', title: 'Episódios'),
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
        for (final e in visible) _EpisodeTile(episode: e),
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
  const _EpisodeTile({required this.episode});
  final Episode episode;

  static const _months = ['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'];

  @override
  Widget build(BuildContext context) {
    final e = episode;
    final date = e.released == null ? null : '${e.released!.day} ${_months[e.released!.month - 1]} ${e.released!.year}';
    return Padding(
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
        ],
      ),
    );
  }
}

class _TrailerRow extends StatelessWidget {
  const _TrailerRow({required this.trailers});
  final List<Trailer> trailers;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 150,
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
              const SizedBox(height: 8),
              Text(
                t.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Sx.ui(size: 12, color: Sx.textSecondary),
              ),
            ],
          ),
        );
      },
    ),
  );
}
