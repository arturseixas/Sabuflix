import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../data/models.dart';
import '../data/streams.dart';
import '../data/subtitles.dart';

/// Mandar o vídeo para outro app (Web Video Caster) ou copiar o link.
abstract final class ExternalPlayer {
  static const _channel = MethodChannel('sabuflix/external');
  static const webVideoCaster = 'com.instantbits.cast.webvideo';

  /// Abre no Web Video Caster com título, pôster, legenda e os cabeçalhos que a
  /// fonte exige. Retorna "opened", "not_installed" (abriu a Play Store) ou erro.
  static Future<String> openInWebVideoCaster({
    required StreamSource source,
    required String title,
    String? poster,
    String? subtitleUrl,
  }) async {
    try {
      return await _channel.invokeMethod<String>('open', {
            'url': source.url,
            'mime': source.isHls ? 'application/x-mpegurl' : 'video/*',
            'title': title,
            'poster': poster,
            'subtitle': subtitleUrl,
            'headers': source.headers,
            'package': webVideoCaster,
          }) ??
          'error';
    } catch (_) {
      return 'error';
    }
  }
}

/// Folha com "Abrir no Web Video Caster" e "Copiar link" para [source].
Future<void> showExternalActions(
  BuildContext context, {
  required StreamSource source,
  required MetaPreview meta,
  Episode? episode,
  List<SubtitleSource> subtitles = const [],
}) {
  final title = episode == null ? meta.name : '${meta.name} · T${episode.season}:E${episode.number}';
  final sub = pickSubtitle([...source.subtitles, ...subtitles], source);
  final messenger = ScaffoldMessenger.maybeOf(context);
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    backgroundColor: Sx.glassStrong,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (context) => Padding(
      padding: EdgeInsets.fromLTRB(0, 18, 0, MediaQuery.paddingOf(context).bottom + 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 4),
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Sx.ui(size: 14.5, weight: FontWeight.w600),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 10),
            child: Text(
              [source.qualityLabel, source.audioLabel, ?source.sizeLabel].join(' · '),
              style: Sx.ui(size: 12, color: Sx.textSecondary, weight: FontWeight.w400),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.cast_rounded, color: Sx.textPrimary),
            title: Text('Abrir no Web Video Caster', style: Sx.ui(size: 14)),
            subtitle: Text(
              sub == null ? 'Com título e capa' : 'Com legenda em ${sub.isBrazilian ? 'português (Brasil)' : sub.lang}',
              style: Sx.ui(size: 12, color: Sx.textSecondary, weight: FontWeight.w400),
            ),
            onTap: () async {
              Navigator.of(context).pop();
              final r = await ExternalPlayer.openInWebVideoCaster(
                source: source,
                title: title,
                poster: meta.posterUrl,
                subtitleUrl: sub?.url,
              );
              if (r == 'not_installed') {
                messenger?.showSnackBar(const SnackBar(content: Text('Instale o Web Video Caster e toque de novo.')));
              } else if (r != 'opened') {
                messenger?.showSnackBar(const SnackBar(content: Text('Não foi possível abrir o Web Video Caster.')));
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.link_rounded, color: Sx.textPrimary),
            title: Text('Copiar link', style: Sx.ui(size: 14)),
            subtitle: Text(
              source.headers.isEmpty ? 'Para colar em outro app. Links assim costumam valer por algumas horas.' : 'Esta fonte exige cabeçalhos: colado em outro app pode não abrir. Prefira "Abrir no Web Video Caster".',
              style: Sx.ui(size: 12, color: Sx.textSecondary, weight: FontWeight.w400),
            ),
            onTap: () async {
              await Clipboard.setData(ClipboardData(text: source.url));
              if (context.mounted) Navigator.of(context).pop();
              messenger?.showSnackBar(const SnackBar(content: Text('Link copiado.')));
            },
          ),
          if (sub != null)
            ListTile(
              leading: const Icon(Icons.subtitles_outlined, color: Sx.textPrimary),
              title: Text('Copiar link da legenda', style: Sx.ui(size: 14)),
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: sub.url));
                if (context.mounted) Navigator.of(context).pop();
                messenger?.showSnackBar(const SnackBar(content: Text('Link da legenda copiado.')));
              },
            ),
        ],
      ),
    ),
  );
}
