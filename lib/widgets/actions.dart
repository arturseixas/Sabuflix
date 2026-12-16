import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/library.dart';
import '../data/models.dart';

/// Abre o trailer no app do YouTube (ou no navegador, se não houver o app).
Future<void> playTrailer(BuildContext context, Trailer trailer) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  var ok = false;
  try {
    ok = await launchUrl(trailer.url, mode: LaunchMode.externalApplication);
  } catch (_) {
    ok = false;
  }
  if (!ok) {
    messenger?.showSnackBar(const SnackBar(content: Text('Não foi possível abrir o trailer.')));
  }
}

void toggleMyList(BuildContext context, MetaPreview meta) {
  HapticFeedback.lightImpact();
  final added = Library.instance.toggle(meta);
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        content: Text(added ? '“${meta.name}” entrou na sua lista.' : '“${meta.name}” saiu da sua lista.'),
      ),
    );
}
