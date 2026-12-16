import 'package:material_ui/material_ui.dart';

import '../data/cinemeta.dart';
import '../data/models.dart';
import '../data/playback.dart';
import '../screens/details.dart';
import 'common.dart';

/// Começa a preparar as fontes já no toque (antes de soltar o dedo e da página abrir).
void warmSources(MetaPreview meta) {
  final p = Playback.instance;
  if (!meta.isSeries) {
    p.prefetch(meta.type, meta.id);
  } else if (p.lastEpisode(meta.id) case final ep?) {
    p.prefetch(meta.type, ep);
  }
}

void openDetails(BuildContext context, MetaPreview meta) {
  Navigator.of(
    context,
    rootNavigator: true,
  ).push(MaterialPageRoute<void>(builder: (_) => DetailsScreen(preview: meta)));
}

/// Capa 2:3. O próprio pôster já traz o título, então não há texto embaixo.
class PosterCard extends StatelessWidget {
  const PosterCard({super.key, required this.meta, this.width});
  final MetaPreview meta;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(6);
    return SizedBox(
      width: width,
      child: AspectRatio(
        aspectRatio: 2 / 3,
        child: Semantics(
          button: true,
          label: meta.name,
          child: ClipRRect(
            borderRadius: r,
            child: Stack(
              fit: StackFit.expand,
              children: [
                NetImage(meta.posterUrl, fallbackText: meta.name),
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(onTapDown: (_) => warmSources(meta), onTap: () => openDetails(context, meta)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Fileira horizontal de capas.
class PosterRow extends StatelessWidget {
  const PosterRow({super.key, required this.items, this.posterWidth = 124});
  final List<MetaPreview> items;
  final double posterWidth;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: posterWidth * 1.5,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(width: 10),
      itemBuilder: (_, i) => PosterCard(meta: items[i], width: posterWidth),
    ),
  );
}

class PosterRowSkeleton extends StatelessWidget {
  const PosterRowSkeleton({super.key, this.posterWidth = 124});
  final double posterWidth;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: posterWidth * 1.5,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 20),
      itemCount: 6,
      separatorBuilder: (_, _) => const SizedBox(width: 10),
      itemBuilder: (_, _) => Skeleton(width: posterWidth, height: posterWidth * 1.5),
    ),
  );
}

double rowPosterWidth(BuildContext context) {
  final w = MediaQuery.sizeOf(context).width;
  return w >= 900 ? 160.0 : (w >= 600 ? 140.0 : 112.0);
}

/// Uma seção ligada a um catálogo do Cinemeta: título + fileira de capas.
class CatalogSection extends StatefulWidget {
  const CatalogSection({
    super.key,
    required this.title,
    required this.type,
    required this.catalogId,
    this.genre,
    this.onMore,
    this.exclude = const {},
  });

  final String title;
  final String type;
  final String catalogId;
  final String? genre;
  final VoidCallback? onMore;
  final Set<String> exclude;

  @override
  State<CatalogSection> createState() => _CatalogSectionState();
}

class _CatalogSectionState extends State<CatalogSection> {
  late Future<List<MetaPreview>> _future = _load();

  Future<List<MetaPreview>> _load() => Cinemeta.instance.catalog(widget.type, widget.catalogId, genre: widget.genre);

  @override
  Widget build(BuildContext context) {
    final posterWidth = rowPosterWidth(context);
    return FutureBuilder<List<MetaPreview>>(
      future: _future,
      builder: (context, snap) {
        final Widget row;
        if (snap.hasError) {
          row = ErrorNote(
            compact: true,
            message: snap.error.toString(),
            onRetry: () => setState(() => _future = _load()),
          );
        } else if (!snap.hasData) {
          row = PosterRowSkeleton(posterWidth: posterWidth);
        } else {
          final items = snap.data!.where((m) => !widget.exclude.contains(m.id)).take(24).toList();
          // Fileira vazia não aparece.
          if (items.isEmpty) return const SizedBox.shrink();
          row = PosterRow(items: items, posterWidth: posterWidth);
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(title: widget.title, onMore: widget.onMore),
              row,
            ],
          ),
        );
      },
    );
  }
}

/// Grade responsiva de capas (Coleção, Busca, Minha Lista).
SliverGrid posterGrid(BuildContext context, List<MetaPreview> items) {
  final w = MediaQuery.sizeOf(context).width;
  final cols = w >= 1100 ? 7 : (w >= 900 ? 6 : (w >= 600 ? 4 : 3));
  return SliverGrid(
    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: cols,
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
      childAspectRatio: 2 / 3,
    ),
    delegate: SliverChildBuilderDelegate((_, i) => PosterCard(meta: items[i]), childCount: items.length),
  );
}
