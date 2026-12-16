import 'package:material_ui/material_ui.dart';

import '../core/genres.dart';
import '../core/theme.dart';
import '../data/cinemeta.dart';
import '../data/models.dart';
import '../widgets/common.dart';
import '../widgets/posters.dart';
import 'shell.dart';

/// "A Coleção": catálogo completo com filtros por tipo, catálogo e gênero.
class ExploreScreen extends StatefulWidget {
  const ExploreScreen({super.key});

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  final _scroll = ScrollController();
  late ExploreQuery _q = Shell.explore.value;
  final List<MetaPreview> _items = [];
  final Set<String> _ids = {};
  bool _loading = false;
  bool _done = false;
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    Shell.explore.addListener(_onExternalQuery);
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _apply(_q);
    });
  }

  @override
  void dispose() {
    Shell.explore.removeListener(_onExternalQuery);
    _scroll.dispose();
    super.dispose();
  }

  void _onExternalQuery() => _apply(Shell.explore.value);

  void _onScroll() {
    if (_scroll.position.extentAfter < 900) _loadMore();
  }

  CatalogDef? get _catalog => Cinemeta.instance.manifest.catalog(_q.type, _q.catalogId);

  void _apply(ExploreQuery q) {
    // Catálogo "por ano" exige um ano escolhido.
    final manifest = Cinemeta.instance.manifest;
    var catalog = manifest.catalog(q.type, q.catalogId) ?? manifest.catalog(q.type, 'top');
    var genre = q.genre;
    if (catalog != null && genre != null && catalog.genres.isNotEmpty && !catalog.genres.contains(genre)) genre = null;
    if (catalog != null && catalog.genreRequired && genre == null && catalog.genres.isNotEmpty) {
      genre = catalog.genres.first;
    }
    setState(() => _q = ExploreQuery(type: q.type, catalogId: catalog?.id ?? 'top', genre: genre));
    _reset();
  }

  void _reset() {
    _generation++;
    _items.clear();
    _ids.clear();
    _done = false;
    _error = null;
    _loading = false;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loading || _done) return;
    final gen = _generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await Cinemeta.instance.loadManifest();
      final page = await Cinemeta.instance.catalog(_q.type, _q.catalogId, genre: _q.genre, skip: _items.length);
      if (gen != _generation || !mounted) return;
      final fresh = page.where((m) => _ids.add(m.id)).toList();
      setState(() {
        _items.addAll(fresh);
        _done = fresh.isEmpty;
        _loading = false;
      });
      // Se a tela ainda não encheu, busca a próxima página.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients && _scroll.position.extentAfter < 900) _loadMore();
      });
    } catch (e) {
      if (gen != _generation || !mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final manifest = Cinemeta.instance.manifest;
    final catalogs = manifest.ofType(_q.type);
    final catalog = _catalog;
    final genres = catalog?.genres ?? const <String>[];
    final isYear = _q.catalogId == 'year';
    final bottom = MediaQuery.paddingOf(context).bottom;

    return RefreshIndicator(
      color: Sx.canvas,
      backgroundColor: Sx.textPrimary,
      edgeOffset: MediaQuery.paddingOf(context).top,
      onRefresh: () async {
        Cinemeta.instance.clearCache();
        _reset();
      },
      child: CustomScrollView(
        controller: _scroll,
        slivers: [
          const SliverToBoxAdapter(child: TopBar()),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Catálogo completo · Cinemeta'.toUpperCase(), style: Sx.eyebrow(color: Sx.textMuted, size: 9.5)),
                  const SizedBox(height: 8),
                  Text('A COLEÇÃO', style: Sx.title(30)),
                  const SizedBox(height: 18),
                  _Segmented(
                    value: _q.type,
                    options: const [('movie', 'Filmes'), ('series', 'Séries')],
                    onChanged: (t) => _apply(ExploreQuery(type: t, catalogId: _q.catalogId)),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: _ChipRow(
              children: [
                for (final c in catalogs)
                  SxChip(
                    label: c.label,
                    selected: c.id == _q.catalogId,
                    onTap: () =>
                        _apply(ExploreQuery(type: _q.type, catalogId: c.id, genre: c.id == 'year' ? null : _q.genre)),
                  ),
              ],
            ),
          ),
          if (genres.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 10),
                child: _ChipRow(
                  children: [
                    if (!(catalog?.genreRequired ?? false))
                      SxChip(
                        label: 'Todos',
                        selected: _q.genre == null,
                        onTap: () => _apply(ExploreQuery(type: _q.type, catalogId: _q.catalogId)),
                      ),
                    for (final g in genres)
                      SxChip(
                        label: isYear ? g : genrePt(g),
                        selected: g == _q.genre,
                        onTap: () => _apply(ExploreQuery(type: _q.type, catalogId: _q.catalogId, genre: g)),
                      ),
                  ],
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 22)),
          SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 20), sliver: posterGrid(context, _items)),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(top: 12, bottom: bottom + 110),
              child: _error != null
                  ? ErrorNote(message: _error!, onRetry: _loadMore, compact: _items.isNotEmpty)
                  : _loading
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(
                        child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 1.6)),
                      ),
                    )
                  : _done && _items.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(40),
                      child: Text(
                        'Nenhum título neste recorte.',
                        textAlign: TextAlign.center,
                        style: Sx.prose(color: Sx.textSecondary),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChipRow extends StatelessWidget {
  const _ChipRow({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 38,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      itemCount: children.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (_, i) => children[i],
    ),
  );
}

class _Segmented extends StatelessWidget {
  const _Segmented({required this.value, required this.options, required this.onChanged});
  final String value;
  final List<(String, String)> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Sx.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Sx.hairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (key, label) in options)
            GestureDetector(
              onTap: () => onChanged(key),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 9),
                decoration: BoxDecoration(
                  color: key == value ? Sx.textPrimary : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  label.toUpperCase(),
                  style: Sx.eyebrow(color: key == value ? Sx.canvas : Sx.textSecondary, size: 10.5),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
