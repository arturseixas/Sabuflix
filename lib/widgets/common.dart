import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

/// Marca do Sabuflix (o "C" com o "S" dentro), desenhada a partir do SVG do protótipo.
class SabuflixMark extends StatelessWidget {
  const SabuflixMark({super.key, this.size = 22, this.color = Sx.textPrimary});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _MarkPainter(color));
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 28);
    final outer = Path()
      ..moveTo(21, 8.5)
      ..cubicTo(19.3, 6.5, 16.8, 5.2, 14, 5.2)
      ..cubicTo(9.1, 5.2, 5.2, 9.1, 5.2, 14)
      ..cubicTo(5.2, 18.9, 9.1, 22.8, 14, 22.8)
      ..cubicTo(17.2, 22.8, 20, 21.1, 21.6, 18.6);
    final inner = Path()
      ..moveTo(10.8, 11.4)
      ..cubicTo(10.8, 10.1, 12.1, 9.2, 14, 9.2)
      ..cubicTo(15.8, 9.2, 17, 10, 17, 11.2)
      ..cubicTo(17, 12.6, 15.4, 13.2, 13.7, 13.7)
      ..cubicTo(11.9, 14.3, 10.6, 15, 10.6, 16.6)
      ..cubicTo(10.6, 18, 12, 18.8, 14, 18.8)
      ..cubicTo(15.9, 18.8, 17.2, 17.9, 17.3, 16.5);
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(outer, p..strokeWidth = 2.1);
    canvas.drawPath(inner, p..strokeWidth = 1.8);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.color != color;
}

class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.size = 13});
  final double size;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      SabuflixMark(size: size * 1.9),
      SizedBox(width: size * 0.55),
      Text(
        'SABUFLIX',
        style: Sx.title(size, weight: FontWeight.w600).copyWith(letterSpacing: size * 0.28),
      ),
    ],
  );
}

/// Superfície de vidro fosco usada na navegação e nos botões flutuantes.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = 999,
    this.padding = EdgeInsets.zero,
    this.strong = false,
    this.blur = 22,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final bool strong;
  final double blur;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    return ClipRRect(
      borderRadius: r,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: strong ? Sx.glassStrong : Sx.glass,
            borderRadius: r,
            border: Border.all(color: Sx.glassBorder),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x0FFFFFFF), Color(0x00FFFFFF)],
            ),
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

class GlassIconButton extends StatelessWidget {
  const GlassIconButton({super.key, required this.icon, required this.onTap, this.size = 42, this.tooltip});
  final IconData icon;
  final VoidCallback onTap;
  final double size;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final btn = Glass(
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: SizedBox.square(
            dimension: size,
            child: Icon(icon, size: size * 0.45, color: Sx.textPrimary),
          ),
        ),
      ),
    );
    return tooltip == null ? btn : Tooltip(message: tooltip!, child: btn);
  }
}

enum SxButtonKind { primary, outline }

/// Botões do protótipo: branco sólido ou contorno fino, texto em caixa alta espaçada.
class SxButton extends StatelessWidget {
  const SxButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.kind = SxButtonKind.primary,
    this.expand = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final SxButtonKind kind;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final primary = kind == SxButtonKind.primary;
    final fg = primary ? Sx.canvas : Sx.textPrimary;
    final r = BorderRadius.circular(8);
    return Opacity(
      opacity: onTap == null ? 0.4 : 1,
      child: Material(
        color: primary ? Sx.textPrimary : const Color(0x0DFFFFFF),
        shape: RoundedRectangleBorder(
          borderRadius: r,
          side: primary ? BorderSide.none : const BorderSide(color: Sx.strong),
        ),
        child: InkWell(
          borderRadius: r,
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: label.isEmpty ? 15 : 20, vertical: 14),
            child: Row(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) Icon(icon, size: 17, color: fg),
                if (icon != null && label.isNotEmpty) const SizedBox(width: 8),
                if (label.isNotEmpty)
                  Flexible(
                    child: Text(
                      label.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Sx.eyebrow(color: fg, size: 11.5).copyWith(letterSpacing: 1.6),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Pílula selecionável (gêneros, temporadas, catálogos).
class SxChip extends StatelessWidget {
  const SxChip({super.key, required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(999);
    return Material(
      color: selected ? Sx.textPrimary : const Color(0x0AFFFFFF),
      shape: RoundedRectangleBorder(
        borderRadius: r,
        side: BorderSide(color: selected ? Sx.textPrimary : Sx.strong),
      ),
      child: InkWell(
        borderRadius: r,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
          child: Text(
            label,
            style: Sx.ui(size: 12.5, color: selected ? Sx.canvas : Sx.textPrimary, weight: FontWeight.w500),
          ),
        ),
      ),
    );
  }
}

/// Imagem de rede com cache, esqueleto e um substituto tipográfico quando falha.
class NetImage extends StatelessWidget {
  const NetImage(this.url, {super.key, this.fallbackText, this.fit = BoxFit.cover, this.alignment = Alignment.center});
  final String? url;
  final String? fallbackText;
  final BoxFit fit;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final fallback = _Fallback(text: fallbackText);
    if (url == null) return fallback;
    return CachedNetworkImage(
      imageUrl: url!,
      fit: fit,
      alignment: alignment,
      fadeInDuration: const Duration(milliseconds: 260),
      placeholder: (_, _) => const ColoredBox(color: Sx.elevated),
      errorWidget: (_, _, _) => fallback,
    );
  }
}

class _Fallback extends StatelessWidget {
  const _Fallback({this.text});
  final String? text;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF1C1C1E), Color(0xFF0E0E0F)],
      ),
    ),
    child: Center(
      child: text == null
          ? const SabuflixMark(size: 28, color: Sx.textMuted)
          : Padding(
              padding: const EdgeInsets.all(10),
              child: Text(
                text!.toUpperCase(),
                textAlign: TextAlign.center,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: Sx.title(12, weight: FontWeight.w500, color: Sx.textSecondary),
              ),
            ),
    ),
  );
}

/// Bloco pulsante para estados de carregamento.
class Skeleton extends StatefulWidget {
  const Skeleton({super.key, this.width, this.height, this.radius = 6});
  final double? width;
  final double? height;
  final double radius;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: 0.45, end: 1.0).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
    child: Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(color: Sx.elevated, borderRadius: BorderRadius.circular(widget.radius)),
    ),
  );
}

/// Cabeçalho de seção: rótulo pequeno + título grande espaçado.
class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.eyebrow, required this.title, this.onMore, this.padding});
  final String eyebrow;
  final String title;
  final VoidCallback? onMore;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding ?? const EdgeInsets.fromLTRB(20, 0, 12, 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(eyebrow.toUpperCase(), style: Sx.eyebrow(color: Sx.textMuted, size: 9.5)),
              const SizedBox(height: 6),
              Text(title.toUpperCase(), style: Sx.title(21), maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
        if (onMore != null)
          TextButton(
            onPressed: onMore,
            style: TextButton.styleFrom(foregroundColor: Sx.textSecondary),
            child: Text('VER TUDO  →', style: Sx.eyebrow(size: 9.5)),
          ),
      ],
    ),
  );
}

/// Mensagem de erro com botão de tentar de novo.
class ErrorNote extends StatelessWidget {
  const ErrorNote({super.key, required this.message, required this.onRetry, this.compact = false});
  final String message;
  final VoidCallback onRetry;
  final bool compact;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(horizontal: 20, vertical: compact ? 8 : 40),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!compact) ...[
          const Icon(Icons.wifi_off_rounded, color: Sx.textMuted, size: 34),
          const SizedBox(height: 14),
        ],
        Text(
          message,
          textAlign: TextAlign.center,
          style: Sx.prose(size: 14, color: Sx.textSecondary),
        ),
        const SizedBox(height: 14),
        SxButton(label: 'Tentar de novo', icon: Icons.refresh_rounded, kind: SxButtonKind.outline, onTap: onRetry),
      ],
    ),
  );
}

/// Linha de metadados separada por pontos: "1979 · 162 min · ★ 8.0".
class MetaLine extends StatelessWidget {
  const MetaLine(
    this.parts, {
    super.key,
    this.rating,
    this.size = 12.5,
    this.color = Sx.textSecondary,
    this.compact = false,
  });
  final bool compact;
  final List<String?> parts;
  final double? rating;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final items = parts.whereType<String>().where((s) => s.isNotEmpty).toList();
    final style = Sx.ui(size: size, color: color, weight: FontWeight.w400);
    final dot = TextSpan(
      text: compact ? '  ·  ' : '   ·   ',
      style: style.copyWith(color: Sx.textMuted),
    );
    final children = <InlineSpan>[];
    for (final item in items) {
      if (children.isNotEmpty) children.add(dot);
      children.add(TextSpan(text: item));
    }
    if (rating != null) {
      if (children.isNotEmpty) children.add(dot);
      children.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsets.only(right: 3),
            child: Icon(Icons.star_rounded, size: size + 2, color: Sx.gold),
          ),
        ),
      );
      children.add(TextSpan(text: rating!.toStringAsFixed(1)));
    }
    return Text.rich(
      TextSpan(style: style, children: children),
      maxLines: compact ? 1 : 2,
      overflow: TextOverflow.ellipsis,
    );
  }
}
