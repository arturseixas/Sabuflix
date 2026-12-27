import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:sabuflix/data/downloads.dart';
import 'package:sabuflix/data/models.dart';
import 'package:sabuflix/data/playback.dart';
import 'package:sabuflix/data/streams.dart';

class _Playback extends Playback {
  _Playback(this.sub);
  final String sub;
  @override
  Future<(List<StreamSource>, List<SubtitleSource>)> fetchAll(
    String type, String id, {Duration patience = const Duration(seconds: 8), Duration? deadline}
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
    const episode = Episode(id: 'tt1:1:2', season: 1, number: 2, title: 'Teste');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final bytes = Uint8List.fromList(List.generate(131072, (i) => i % 251));
    const largeSize = 64 * 1024 * 1024;
    final large = Uint8List(largeSize);
    for (var i = 0; i < large.length; i++) {
      large[i] = i % 251;
    }
    var activeRanges = 0;
    var peakRanges = 0;
    var totalRanges = 0;
    server.listen((req) async {
      final response = req.response;
      if (req.uri.path == '/sub') {
        response.write('WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nTeste\n');
      } else if (req.uri.path == '/large.mp4') {
        response.headers.set('accept-ranges', 'bytes');
        response.headers.contentType = ContentType('video', 'mp4');
        final range = RegExp(r'^bytes=([0-9]+)-([0-9]+)$').firstMatch(req.headers.value('range') ?? '');
        if (range == null) {
          response.contentLength = large.length;
          if (req.method == 'GET') response.add(large);
        } else {
          final from = int.parse(range.group(1)!);
          final to = int.parse(range.group(2)!);
          response.statusCode = 206;
          response.headers.set('content-range', 'bytes $from-$to/${large.length}');
          response.contentLength = to - from + 1;
          totalRanges++;
          activeRanges++;
          if (activeRanges > peakRanges) peakRanges = activeRanges;
          try {
            // Atraso local fixo para observar requisições simultâneas.
            await Future<void>.delayed(const Duration(milliseconds: 150));
            await response.addStream(Stream.value(Uint8List.sublistView(large, from, to + 1)));
            await response.close();
          } finally {
            activeRanges--;
          }
          return;
        }
      } else if (req.uri.path == '/fallback.mp4' && req.method == 'HEAD') {
        response.statusCode = HttpStatus.methodNotAllowed;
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
    Future<DownloadItem> startFixture(String file, String id) => downloads.start(
      meta: MetaPreview(id: id, type: 'movie', name: 'Teste $id'),
      option: DownloadOption(
        source: StreamSource(url: '$base/$file', addonId: 'local', fromDubbedAddon: false),
        acceptsRanges: true,
        sizeBytes: largeSize,
      ),
      mode: AudioMode.legendado,
    );
    Future<void> awaitDownload(DownloadItem item) async {
      for (var i = 0; i < 150 && item.isActive; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      check(item.isDone, '${item.videoId} completed (${item.state})');
    }
    final parallel = await startFixture('large.mp4', 'tt2');
    await awaitDownload(parallel);
    check(totalRanges == 3 && peakRanges >= 2, 'Three ranges, peak concurrency $peakRanges');
    final downloaded = File(downloads.filePath(parallel)!);
    check(await sha256.bind(downloaded.openRead()).first == sha256.convert(large), 'Parallel file bytes');
    await downloads.delete(parallel);

    final fallback = await startFixture('fallback.mp4', 'tt3');
    await awaitDownload(fallback);
    check(fallback.parallelBytes == null, 'Direct transfer after HEAD rejection');
    check(await sha256.bind(File(downloads.filePath(fallback)!).openRead()).first == sha256.convert(bytes),
        'Fallback file bytes');
    await downloads.delete(fallback);
    await server.close(force: true);
    check(true, 'Passed');
    exit(0);
  } catch (error, stack) {
    log.writeAsStringSync('$error\n$stack', mode: FileMode.append);
    exit(1);
  }
}
