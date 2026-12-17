import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../data/cinemeta.dart';
import '../data/library.dart';
import '../data/models.dart';
import '../data/playback.dart';
import '../widgets/actions.dart';
import '../widgets/common.dart';
import '../widgets/posters.dart';
import 'details.dart' show nextEpisode;
import 'player.dart';
import 'account.dart';
import 'shell.dart';
import '../widgets/reco_rows.dart';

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
        return ColoredBox(
          color: Sx.canvas.withValues(alpha: t),
          child: child,
        );
      },
      child: TopBar(
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlassIconButton(icon: Icons.search_rounded, tooltip: 'Buscar', size: 40, onTap: () => Shell.tab.value = 2),
            const SizedBox(width: 10),
            const AccountButton(),
          ],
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
          Skeleton(width: 260, height: 40),
          SizedBox(height: 24),
          Row(children: [Skeleton(width: 130, height: 46), SizedBox(width: 12), Skeleton(width: 130, height: 46)]),
          SizedBox(height: 30),
          Skeleton(height: 86, radius: 10),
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
  Timer? _warm;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _restartTimer();
    _warmCurrent();
  }

  /// O destaque tem "Assistir" direto: deixa as fontes dele prontas depois de
  /// 2 s na tela (o plano fica guardado alguns minutos).
  void _warmCurrent() {
    _warm?.cancel();
    if (widget.items.isEmpty) return;
    final meta = widget.items[_index];
    _warm = Timer(const Duration(seconds: 2), () {
      if (mounted && !meta.isSeries) Playback.instance.prefetch(meta.type, meta.id);
    });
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
    _warmCurrent();
    if (_strip.hasClients) {
      final target = (i * 170.0 - 40).clamp(0.0, _strip.position.maxScrollExtent);
      _strip.animateTo(target, duration: const Duration(milliseconds: 400), curve: Curves.easeOut);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _warm?.cancel();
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
              itemBuilder: (context, i) => _HeroSlide(meta: items[i]),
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
  const _HeroSlide({required this.meta});
  final MetaPreview meta;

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
                        meta.name.toUpperCase(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Sx.title(wide ? 54 : (meta.name.length > 16 ? 30 : 38)),
                      ),
                      const SizedBox(height: 24),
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
              onTap: () => openPlayer(
                context,
                meta,
                episode: detail == null ? null : nextEpisode(detail!),
                indianTitle: detail?.country?.toLowerCase().contains('india') ?? false,
              ),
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

/// Miniaturas dos destaques, sob o carrossel.
class _HeroStrip extends StatelessWidget {
  const _HeroStrip({required this.items, required this.index, required this.controller, required this.onTap});
  final List<MetaPreview> items;
  final int index;
  final ScrollController controller;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 86,
      child: ListView.separated(
        controller: controller,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final m = items[i];
          final selected = i == index;
          final r = BorderRadius.circular(8);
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
                      opacity: selected ? 0.9 : 0.45,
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
                            m.name.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Sx.ui(size: 12, weight: FontWeight.w600),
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
      ('Drama', 'Dramas'),
      ('Sci-Fi', 'Ficção científica'),
      ('Crime', 'Crime'),
      ('Horror', 'Terror'),
      ('Animation', 'Animação'),
      ('Documentary', 'Documentários'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ContinueWatchingRow(),
        const PersonalRows(),
        const _RecentSection(),
        CatalogSection(
          title: 'Populares',
          type: 'movie',
          catalogId: 'top',
          exclude: exclude,
          onMore: () => Shell.openExplore(const ExploreQuery()),
        ),
        if (hasMovieFeatured)
          CatalogSection(
            title: 'Aclamados',
            type: 'movie',
            catalogId: 'imdbRating',
            onMore: () => Shell.openExplore(const ExploreQuery(catalogId: 'imdbRating')),
          ),
        if (latestYear != null)
          CatalogSection(
            title: 'Novidades',
            type: 'movie',
            catalogId: 'year',
            genre: latestYear,
            onMore: () => Shell.openExplore(ExploreQuery(catalogId: 'year', genre: latestYear)),
          ),
        if (hasSeriesTop)
          CatalogSection(
            title: 'Séries',
            type: 'series',
            catalogId: 'top',
            onMore: () => Shell.openExplore(const ExploreQuery(type: 'series')),
          ),
        for (final (genre, title) in genreRows)
          if (movieGenres.isEmpty || movieGenres.contains(genre))
            CatalogSection(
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
        return Padding(
          padding: const EdgeInsets.only(bottom: 34),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeader(title: 'Continuar explorando'),
              PosterRow(items: recent, posterWidth: rowPosterWidth(context)),
            ],
          ),
        );
      },
    );
  }
}
