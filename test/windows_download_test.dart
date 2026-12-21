import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sabuflix/data/downloads.dart';
import 'package:sabuflix/data/models.dart';
import 'package:sabuflix/data/playback.dart';
import 'package:sabuflix/data/streams.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.dir);
  final Directory dir;
  @override
  Future<String> getApplicationDocumentsPath() async => dir.path;
  @override
  Future<String> getApplicationSupportPath() async => dir.path;
  @override
  Future<String> getTemporaryPath() async => dir.path;
}

class _Playback extends Playback {
  _Playback(this.sub);
  final String sub;
  @override
  Future<(List<StreamSource>, List<SubtitleSource>)> fetchAll(
    String type, String id, {Duration patience = const Duration(seconds: 8)}
  ) async => (<StreamSource>[], [SubtitleSource(url: sub, lang: 'pob')]);
}

void main() {
  const episode = Episode(id: 'tt1:1:2', season: 1, number: 2, title: 'Teste');
  test('nome de episódio válido no Windows', () {
    expect(windowsVideoName('A: B / C?', episode, 'sx1', '.mp4'), 'Sabuflix - A B C T1E2 [sx1].mp4');
  });

  test('Windows baixa o episódio e a legenda, encontra offline e apaga os dois', () async {
    final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/connectivity'), (_) async => ['wifi'],
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/connectivity_status'), (_) async => null,
    );
    final events = <String>[];
    messenger.setMockMethodCallHandler(const MethodChannel('sabuflix/downloads'), (call) async {
      events.add(call.method);
      return null;
    });
    final previous = HttpOverrides.current;
    HttpOverrides.global = null;
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final dir = await Directory.systemTemp.createTemp('sabuflix teste ');
    final paths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(dir);
    SharedPreferences.setMockInitialValues({});
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      await server.close(force: true);
      HttpOverrides.global = previous;
      debugDefaultTargetPlatformOverride = null;
      PathProviderPlatform.instance = paths;
      await dir.delete(recursive: true);
    });
    final bytes = Uint8List.fromList(List.generate(131072, (i) => i % 251));
    server.listen((req) async {
      final response = req.response;
      if (req.uri.path == '/sub') {
        response.write('WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nTeste\n');
      } else {
        response.contentLength = bytes.length;
        response.headers.contentType = ContentType('video', 'mp4');
        response.add(bytes);
      }
      await response.close();
    });
    final base = 'http://127.0.0.1:${server.port}';
    final downloads = Downloads(playback: _Playback('$base/sub'));
    final option = DownloadOption(source: StreamSource(
      url: '$base/video.mp4', addonId: 'local', fromDubbedAddon: false,
    ));
    Future<DownloadItem> start() => downloads.start(
      meta: const MetaPreview(id: 'tt1', type: 'series', name: 'Série: teste'),
      option: option, episode: episode, mode: AudioMode.legendado,
    );
    final item = await start();
    for (var i = 0; i < 150 && (!item.isDone || item.subtitleFile == null); i++) {
      if (item.state == DownloadState.failed) break;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(item.state, DownloadState.done);
    expect(events, ['active', 'idle']);
    expect(await start(), same(item));
    expect(downloads.playable(episode.id), same(item));
    final video = File(downloads.filePath(item)!);
    final sub = File(downloads.subtitlePath(item)!);
    expect(await video.readAsBytes(), orderedEquals(bytes));
    expect(await sub.readAsString(), contains('Teste'));
    await downloads.delete(item);
    expect(video.existsSync() || sub.existsSync(), isFalse);
    expect(downloads.items, isEmpty);
  }, skip: !Platform.isWindows);
}
