import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:sabuflix/data/downloads.dart';
import 'package:sabuflix/data/models.dart';
import 'package:sabuflix/data/playback.dart';
import 'package:sabuflix/data/streams.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Playback extends Playback {
  _Playback(this.sub);
  final String sub;
  @override
  Future<(List<StreamSource>, List<SubtitleSource>)> fetchAll(
    String type, String id, {Duration patience = const Duration(seconds: 8)}
  ) async => (<StreamSource>[], [SubtitleSource(url: sub, lang: 'pob')]);
}

// Separate entry point, only run on a disposable Windows CI worker.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final log = File('${Directory.systemTemp.path}/sabuflix-smoke.log');
  void check(bool ok, String step) {
    log.writeAsStringSync('$step: $ok\n', mode: FileMode.append);
    if (!ok) throw StateError(step);
  }
  try {
    check(Platform.environment['GITHUB_ACTIONS'] == 'true', 'Windows CI');
    SharedPreferences.setMockInitialValues({});
    const episode = Episode(id: 'tt1:1:2', season: 1, number: 2, title: 'Teste');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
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
    check(true, 'Local server ready');
    final item = await start().timeout(const Duration(seconds: 20));
    check(item.state != DownloadState.failed, 'Download accepted');
    for (var i = 0; i < 150 && (!item.isDone || item.subtitleFile == null); i++) {
      if (item.state == DownloadState.failed) break;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    check(item.isDone, 'Download completed (${item.state})');
    check(await start() == item, 'Duplicate prevented');
    check(downloads.playable(episode.id) == item, 'Offline lookup');
    final video = File(downloads.filePath(item)!);
    final sub = File(downloads.subtitlePath(item)!);
    final saved = await video.readAsBytes();
    check(saved.length == bytes.length && saved.asMap().entries.every((e) => e.value == bytes[e.key]), 'Bytes');
    check((await sub.readAsString()).contains('Teste'), 'Captions');
    await downloads.delete(item);
    check(!video.existsSync() && !sub.existsSync() && downloads.items.isEmpty, 'Delete');
    await server.close(force: true);
    check(true, 'Passed');
    exit(0);
  } catch (error, stack) {
    log.writeAsStringSync('$error\n$stack', mode: FileMode.append);
    exit(1);
  }
}
