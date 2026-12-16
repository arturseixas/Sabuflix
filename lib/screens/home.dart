import 'dart:async';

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

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late Future<List<MetaPreview>> _featured = _loadFeatured();
  final _scroll = ScrollController();
  int _reloadKey = 0;

  Future<List<MetaPreview>> _loadFeatured() async {
    await Cinemeta.instance.loadManifest();
    final top = await Cinemeta.instance.catalog('movie', 'top');
    return top.where((m) => m.background != null && m.description != null).take(6).toList();
  }

  Future<void> _refresh() async {
    Cinemeta.instance.clearCache();
    setState(() {
      _featured = _loadFeatured();
      _reloadKey++;
    });
    await _featured.catchError((_) => <MetaPreview>[]);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: _refresh,
          color: Sx.canvas,
          backgroundColor: Sx.textPrimary,
          edgeOffset: MediaQuery.paddingOf(context).top + 40,
          child: FutureBuilder<List<MetaPreview>>(
            future: _featured,
            builder: (context, snap) {
              if (snap.hasError) {
                return ListView(
                  children: [
                    SizedBox(height: MediaQuery.sizeOf(context).height * 0.28),
                    ErrorNote(message: snap.error.toString(), onRetry: _refresh),
                  ],
                );
              }
              final featured = snap.data;
              return CustomScrollView(
                key: ValueKey(_reloadKey),
                controller: _scroll,
                slivers: [
                  SliverToBoxAdapter(child: featured == null ? const _HeroSkeleton() : _Hero(items: featured)),
                  const SliverToBoxAdapter(child: SizedBox(height: 36)),
                  if (featured != null)
                    SliverToBoxAdapter(child: _Sections(exclude: featured.map((e) => e.id).toSet())),
                  SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 110)),
                ],
              );
            },
          ),
        ),
        _FadingTopBar(controller: _scroll),
      ],
    );
  }
}

class _FadingTopBar extends StatelessWidget {
  const _FadingTopBar({required this.controller});
  final ScrollController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, child) {
        final offset = controller.hasClients ? controller.offset : 0.0;
        final t = (offset / 220).clamp(0.0, 1.0);
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Sx.canvas.withValues(alpha: 0.55 + 0.4 * t),
                Sx.canvas.withValues(alpha: 0.9 * t),
              ],
            ),
          ),
          child: child,
        );
      },
      child: TopBar(
        trailing: GlassIconButton(
          icon: Icons.search_rounded,
          tooltip: 'Buscar',
          size: 40,
          onTap: () => Shell.tab.value = 2,
        ),
      ),
    );
  }
}

double _heroHeight(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return (size.height * 0.74).clamp(480.0, 760.0);
}

class _HeroSkeleton extends StatelessWidget {
  const _HeroSkeleton();

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _heroHeight(context) + 120,
    child: const Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Skeleton(width: 190, height: 10, radius: 3),
          SizedBox(height: 18),
          Skeleton(width: 260, height: 40),
          SizedBox(height: 18),
          Skeleton(height: 14, radius: 3),
          SizedBox(height: 8),
          Skeleton(width: 240, height: 14, radius: 3),
          SizedBox(height: 26),
          Row(children: [Skeleton(width: 130, height: 46), SizedBox(width: 12), Skeleton(width: 130, height: 46)]),
          SizedBox(height: 30),
          Skeleton(height: 80, radius: 18),
        ],
      ),
    ),
  );
}

/// Destaque rotativo no topo da home, inspirado no "STALKER" do protótipo.
class _Hero extends StatefulWidget {
  const _Hero({required this.items});
  final List<MetaPreview> items;

  @override
  State<_Hero> createState() => _HeroState();
}

class _HeroState extends State<_Hero> {
  final _page = PageController();
  final _strip = ScrollController();
  Timer? _timer;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _restartTimer();
  }

  void _restartTimer() {
    _timer?.cancel();
    if (widget.items.length < 2) return;
    _timer = Timer.periodic(const Duration(seconds: 9), (_) {
      if (!mounted || !_page.hasClients) return;
      final next = (_index + 1) % widget.items.length;
      _page.animateToPage(next, duration: const Duration(milliseconds: 700), curve: Curves.easeInOutCubic);
    });
  }

  void _onPage(int i) {
    setState(() => _index = i);
    if (_strip.hasClients) {
      final target = (i * 170.0 - 40).clamp(0.0, _strip.position.maxScrollExtent);
      _strip.animateTo(target, duration: const Duration(milliseconds: 400), curve: Curves.easeOut);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _page.dispose();
    _strip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    if (items.isEmpty) return SizedBox(height: MediaQuery.paddingOf(context).top + 80);
    final height = _heroHeight(context);
    return Column(
      children: [
        SizedBox(
          height: height,
          child: NotificationListener<ScrollStartNotification>(
            onNotification: (n) {
              if (n.dragDetails != null) _restartTimer();
              return false;
            },
            child: PageView.builder(
              controller: _page,
              onPageChanged: _onPage,
              itemCount: items.length,
              itemBuilder: (context, i) => _HeroSlide(meta: items[i], number: i + 1),
            ),
          ),
        ),
        const SizedBox(height: 22),
        _HeroStrip(
          items: items,
          index: _index,
          controller: _strip,
          onTap: (i) {
            _restartTimer();
            _page.animateToPage(i, duration: const Duration(milliseconds: 600), curve: Curves.easeInOutCubic);
          },
        ),
      ],
    );
  }
}

class _HeroSlide extends StatefulWidget {
  const _HeroSlide({required this.meta, required this.number});
  final MetaPreview meta;
  final int number;

  @override
  State<_HeroSlide> createState() => _HeroSlideState();
}

class _HeroSlideState extends State<_HeroSlide> {
  late final Future<MetaDetail> _detail = Cinemeta.instance.meta(widget.meta.type, widget.meta.id);

  @override
  Widget build(BuildContext context) {
    final meta = widget.meta;
    final wide = MediaQuery.sizeOf(context).width >= 700;
    return Stack(
      fit: StackFit.expand,
      children: [
        NetImage(meta.backgroundUrl, alignment: const Alignment(0.2, -0.2)),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0, 0.35, 0.72, 1],
              colors: [Color(0x66080808), Color(0x00080808), Color(0xCC080808), Sx.canvas],
            ),
          ),
        ),
        if (wide)
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                stops: [0, 0.6],
                colors: [Color(0xE6080808), Color(0x00080808)],
              ),
            ),
          ),
        Align(
          alignment: Alignment.bottomLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: FutureBuilder<MetaDetail>(
                future: _detail,
                builder: (context, snap) {
                  final d = snap.data;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Edição Nº ${widget.number.toString().padLeft(3, '0')}  ·  Em alta no Cinemeta'.toUpperCase(),
                        style: Sx.eyebrow(color: const Color(0xFFBDBDBD), size: 9.5),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        meta.name.toUpperCase(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Sx.title(wide ? 54 : (meta.name.length > 16 ? 30 : 38)),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        meta.description ?? '',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: Sx.prose(size: wide ? 17 : 14.5, color: const Color(0xFFE2E2E2)),
                      ),
                      const SizedBox(height: 14),
                      MetaLine([
                        d?.director.isNotEmpty == true ? d!.director.first : null,
                        meta.yearLabel,
                        d?.runtime,
                        if (meta.genres.isNotEmpty) genrePt(meta.genres.first),
                      ], rating: meta.rating),
                      const SizedBox(height: 22),
                      _HeroButtons(meta: meta, detail: d),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _HeroButtons extends StatelessWidget {
  const _HeroButtons({required this.meta, required this.detail});
  final MetaPreview meta;
  final MetaDetail? detail;

  @override
  Widget build(BuildContext context) {
    final trailer = detail?.trailers.isNotEmpty == true ? detail!.trailers.first : null;
    return ListenableBuilder(
      listenable: Library.instance,
      builder: (context, _) {
        final inList = Library.instance.contains(meta);
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            SxButton(
              label: 'Assistir',
              icon: Icons.play_arrow_rounded,
              onTap: trailer != null ? () => playTrailer(context, trailer) : () => openDetails(context, meta),
            ),
            SxButton(
              label: inList ? 'Na lista' : 'Minha lista',
              icon: inList ? Icons.check_rounded : Icons.add_rounded,
              kind: SxButtonKind.outline,
              onTap: () => toggleMyList(context, meta),
            ),
            SxButton(
              label: '',
              icon: Icons.info_outline_rounded,
              kind: SxButtonKind.outline,
              onTap: () => openDetails(context, meta),
            ),
          ],
        );
      },
    );
  }
}

/// Fita de miniaturas sob o destaque (como a barra "#042 · 1979 STALKER").
class _HeroStrip extends StatelessWidget {
  const _HeroStrip({required this.items, required this.index, required this.controller, required this.onTap});
  final List<MetaPreview> items;
  final int index;
  final ScrollController controller;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Glass(
        radius: 20,
        padding: const EdgeInsets.all(7),
        child: SizedBox(
          height: 86,
          child: ListView.separated(
            controller: controller,
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final m = items[i];
              final selected = i == index;
              final r = BorderRadius.circular(13);
              return GestureDetector(
                onTap: () => onTap(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  width: 162,
                  decoration: BoxDecoration(
                    borderRadius: r,
                    border: Border.all(color: selected ? Sx.textPrimary : Sx.hairline, width: selected ? 1.4 : 1),
                  ),
                  child: ClipRRect(
                    borderRadius: r,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AnimatedOpacity(
                          duration: const Duration(milliseconds: 250),
                          opacity: selected ? 0.75 : 0.4,
                          child: NetImage(m.backgroundUrl),
                        ),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0x00000000), Color(0xD9000000)],
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(11, 0, 11, 10),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '#${(i + 1).toString().padLeft(3, '0')} · ${m.yearLabel ?? ''}',
                                style: Sx.ui(size: 9.5, color: const Color(0xFFCFCFCF)),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                m.name.toUpperCase(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Sx.eyebrow(color: Sx.textPrimary, size: 10).copyWith(letterSpacing: 1.4),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Fileiras de catálogos da home.
class _Sections extends StatelessWidget {
  const _Sections({required this.exclude});
  final Set<String> exclude;

  @override
  Widget build(BuildContext context) {
    final m = Cinemeta.instance.manifest;
    final hasMovieFeatured = m.catalog('movie', 'imdbRating') != null;
    final hasSeriesTop = m.catalog('series', 'top') != null;
    final yearCatalog = m.catalog('movie', 'year');
    final latestYear = yearCatalog?.genres.isNotEmpty == true ? yearCatalog!.genres.first : null;
    final movieGenres = m.catalog('movie', 'top')?.genres.toSet() ?? const <String>{};

    const genreRows = [
      ('Drama', 'O cinema em estado bruto', 'Dramas'),
      ('Sci-Fi', 'Futuros possíveis', 'Ficção Científica'),
      ('Crime', 'Noir, máfia e mistério', 'Crime'),
      ('Horror', 'Para ver de luz apagada', 'Terror'),
      ('Animation', 'Quadro a quadro', 'Animação'),
      ('Documentary', 'O real em foco', 'Documentários'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _RecentSection(),
        CatalogSection(
          eyebrow: 'Em alta agora',
          title: 'Populares',
          type: 'movie',
          catalogId: 'top',
          exclude: exclude,
          onMore: () => Shell.openExplore(const ExploreQuery()),
        ),
        if (hasMovieFeatured)
          CatalogSection(
            eyebrow: 'Seleção da curadoria',
            title: 'Aclamados',
            type: 'movie',
            catalogId: 'imdbRating',
            onMore: () => Shell.openExplore(const ExploreQuery(catalogId: 'imdbRating')),
          ),
        if (latestYear != null)
          CatalogSection(
            eyebrow: 'Recém-chegados · $latestYear',
            title: 'Novidades',
            type: 'movie',
            catalogId: 'year',
            genre: latestYear,
            onMore: () => Shell.openExplore(ExploreQuery(catalogId: 'year', genre: latestYear)),
          ),
        if (hasSeriesTop)
          CatalogSection(
            eyebrow: 'Temporadas para maratonar',
            title: 'Séries',
            type: 'series',
            catalogId: 'top',
            onMore: () => Shell.openExplore(const ExploreQuery(type: 'series')),
          ),
        for (final (genre, eyebrow, title) in genreRows)
          if (movieGenres.isEmpty || movieGenres.contains(genre))
            CatalogSection(
              eyebrow: eyebrow,
              title: title,
              type: 'movie',
              catalogId: 'top',
              genre: genre,
              onMore: () => Shell.openExplore(ExploreQuery(genre: genre)),
            ),
      ],
    );
  }
}

class _RecentSection extends StatelessWidget {
  const _RecentSection();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Library.instance,
      builder: (context, _) {
        final recent = Library.instance.recent;
        if (recent.isEmpty) return const SizedBox.shrink();
        final w = MediaQuery.sizeOf(context).width;
        return Padding(
          padding: const EdgeInsets.only(bottom: 34),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeader(eyebrow: 'Sessão em andamento', title: 'Vistos recentemente'),
              PosterRow(items: recent, posterWidth: w >= 600 ? 140 : 118),
            ],
          ),
        );
      },
    );
  }
}
