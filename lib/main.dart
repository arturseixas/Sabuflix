import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'core/theme.dart';
import 'data/cinemeta.dart';
import 'data/downloads.dart';
import 'data/library.dart';
import 'data/playback.dart';
import 'screens/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(Sx.overlay);
  MediaKit.ensureInitialized();
  await Future.wait([Library.instance.load(), Playback.instance.load()]);
  // Downloads retomam em segundo plano; não seguram a abertura do app.
  Downloads.instance.init();
  // O manifesto carrega em paralelo; as telas usam o embutido até ele chegar.
  Cinemeta.instance.loadManifest();
  runApp(const SabuflixApp());
}

class SabuflixApp extends StatelessWidget {
  const SabuflixApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Sabuflix',
      debugShowCheckedModeBanner: false,
      theme: Sx.theme(),
      darkTheme: Sx.theme(),
      themeMode: ThemeMode.dark,
      home: const AppShell(),
    );
  }
}
