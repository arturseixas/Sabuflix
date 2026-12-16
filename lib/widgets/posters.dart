import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../data/cinemeta.dart';
import '../data/models.dart';
import '../screens/details.dart';
import 'common.dart';

void openDetails(BuildContext context, MetaPreview meta) {
  Navigator.of(
    context,
    rootNavigator: true,
  ).push(MaterialPageRoute<void>(builder: (_) => DetailsScreen(preview: meta)));
}

/// Capa 2:3 com título e ano embaixo.
class PosterCard extends StatelessWidget {
  const PosterCard({super.key, required this.meta, this.width, this.showText = true});
  final MetaPreview meta;
  final double? width;
  final bool showText;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(6);
    final card = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: 2 / 3,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: r,
              border: Border.all(color: Sx.hairline),
            ),
            child: ClipRRect(
              borderRadius: r,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  NetImage(meta.posterUrl, fallbackText: meta.name),
                  Material(
                    type: MaterialType.transparency,
                    child: InkWell(onTap: () => openDetails(context, meta)),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (showText) ...[
          const SizedBox(height: 9),
          Text(
            meta.name.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Sx.eyebrow(color: Sx.textPrimary, size: 10).copyWith(letterSpacing: 1.3),
          ),
          const SizedBox(height: 3),
          MetaLine([meta.yearLabel], rating: meta.rating, size: 11, color: Sx.textMuted, compact: true),
        ],
      ],
    );
    return width == null ? card : SizedBox(width: width, child: card);
  }
}

/// Fileira horizontal de capas.
class PosterRow extends StatelessWidget {
  const PosterRow({super.key, required this.items, this.posterWidth = 124});
  final List<MetaPreview> items;
  final double posterWidth;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: posterWidth * 1.5 + 44,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(width: 12),
      itemBuilder: (_, i) => PosterCard(meta: items[i], width: posterWidth),
    ),
  );
}

class PosterRowSkeleton extends StatelessWidget {
  const PosterRowSkeleton({super.key, this.posterWidth = 124});
  final double posterWidth;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: posterWidth * 1.5 + 44,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 20),
      itemCount: 6,
      separatorBuilder: (_, _) => const SizedBox(width: 12),
      itemBuilder: (_, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Skeleton(width: posterWidth, height: posterWidth * 1.5),
          const SizedBox(height: 10),
          Skeleton(width: posterWidth * 0.7, height: 9, radius: 3),
        ],
      ),
    ),
  );
}

/// Uma seção da home ligada a um catálogo do Cinemeta.
class CatalogSection extends StatefulWidget {
  const CatalogSection({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.type,
    required this.catalogId,
    this.genre,
    this.onMore,
    this.exclude = const {},
  });

  final String eyebrow;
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
    final w = MediaQuery.sizeOf(context).width;
    final posterWidth = w >= 900 ? 160.0 : (w >= 600 ? 140.0 : 118.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 34),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(eyebrow: widget.eyebrow, title: widget.title, onMore: widget.onMore),
          FutureBuilder<List<MetaPreview>>(
            future: _future,
            builder: (context, snap) {
              if (snap.hasError) {
                return ErrorNote(
                  compact: true,
                  message: snap.error.toString(),
                  onRetry: () => setState(() => _future = _load()),
                );
              }
              if (!snap.hasData) return PosterRowSkeleton(posterWidth: posterWidth);
              final items = snap.data!.where((m) => !widget.exclude.contains(m.id)).take(24).toList();
              if (items.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Text('Nada por aqui ainda.', style: Sx.prose(size: 14, color: Sx.textMuted)),
                );
              }
              return PosterRow(items: items, posterWidth: posterWidth);
            },
          ),
        ],
      ),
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
      crossAxisSpacing: 12,
      mainAxisSpacing: 18,
      childAspectRatio: 0.52,
    ),
    delegate: SliverChildBuilderDelegate((_, i) => PosterCard(meta: items[i]), childCount: items.length),
  );
}
