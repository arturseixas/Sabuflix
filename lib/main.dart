import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

import 'core/theme.dart';
import 'data/addons.dart';
import 'data/cloud.dart';
import 'data/cinemeta.dart';
import 'data/downloads.dart';
import 'data/library.dart';
import 'data/playback.dart';
import 'data/ratings.dart';
import 'screens/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(Sx.overlay);
  MediaKit.ensureInitialized();
  await Future.wait([
    Library.instance.load(),
    Playback.instance.load(),
    Ratings.instance.load(),
    // Conta: só lê a sessão salva no aparelho; sem rede, segue sem conta.
    initCloud().timeout(const Duration(seconds: 4), onTimeout: () {}),
  ]);
  Account.instance.start();
  // Leitor de fontes: abre as conexões com os addons já agora e carrega as
  // respostas guardadas no aparelho, para o primeiro play não esperar rede.
  AddonClient.instance.warmUp();
  _openSourceCache();
  // Downloads retomam em segundo plano; não seguram a abertura do app.
  Downloads.instance.init();
  // O manifesto carrega em paralelo; as telas usam o embutido até ele chegar.
  Cinemeta.instance.loadManifest();
  runApp(const SabuflixApp());
}

Future<void> _openSourceCache() async {
  try {
    final dir = await getApplicationSupportDirectory();
    AddonClient.instance.disk = await ResponseCache.open('${dir.path}/addon_cache.json');
  } catch (_) {}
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
