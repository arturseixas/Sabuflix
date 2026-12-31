import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart' as bd;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'playback.dart';
import 'streams.dart';
import 'subtitles.dart';

/// Uma versão que dá para baixar, já com o tamanho real conferido no servidor.
class DownloadOption {
  const DownloadOption({required this.source, this.sizeBytes, this.acceptsRanges = false});
  final StreamSource source;
  final int? sizeBytes;
  final bool acceptsRanges;

  String? get sizeLabel => formatBytes(sizeBytes);
}

String? formatBytes(int? bytes) {
  if (bytes == null || bytes <= 0) return null;
  final gb = bytes / (1 << 30);
  if (gb >= 1) return '${gb.toStringAsFixed(gb >= 10 ? 0 : 1).replaceAll('.', ',')} GB';
  return '${(bytes / (1 << 20)).round()} MB';
}

/// Versões para baixar, **do menor arquivo para o maior** (arquivo menor = download
/// mais rápido e menos espaço). Tira o que não é arquivo (HLS), links mortos e
/// gravações de cinema, e junta o mesmo arquivo servido por sites diferentes.
/// Retorna também se o modo Dublado ficou sem opções (e caiu no original).
Future<(List<DownloadOption>, bool)> downloadOptions(
  Playback playback,
  String type,
  String id,
  AudioMode mode, {
  void Function(List<DownloadOption>, bool)? onOptions,
}) async {
  final dubbed = mode == AudioMode.dublado;
  final (all, _) = await playback.fetchAll(
    type, id,
    patience: Duration(seconds: dubbed ? 8 : 4),
    deadline: const Duration(seconds: 18),
  );
  final usable = all.where((s) => !s.isAdaptive && !s.camRip);
  final original = usable.where((s) => s.suitsSubbed());
  if (dubbed) {
    final versions = await _checkDownloadOptions(
      playback,
      usable.where((s) => s.fromDubbedAddon || s.hasPortugueseAudio),
      onOptions: (options) => onOptions?.call(options, false),
    );
    if (versions.isNotEmpty) return (versions, false);
  }
  final versions = await _checkDownloadOptions(
    playback, original,
    onOptions: (options) => onOptions?.call(options, dubbed),
  );
  return (versions, dubbed);
}

Future<List<DownloadOption>> _checkDownloadOptions(
  Playback playback,
  Iterable<StreamSource> pool, {
  required void Function(List<DownloadOption>) onOptions,
}) async {
  final candidates = pool.take(24).toList();
  final checked = List<DownloadOption?>.filled(candidates.length, null);

  List<DownloadOption> results() {
    final seen = <String>{};
    final indexed = checked.asMap().entries.where((entry) {
      final option = entry.value;
      if (option == null) return false;
      final size = option.sizeBytes;
      return size == null || seen.add('${option.source.height}-${(size / (1 << 20)).round()}');
    }).toList()
      ..sort((a, b) {
        final sa = a.value!.sizeBytes, sb = b.value!.sizeBytes;
        if (sa != null && sb != null && sa != sb) return sa.compareTo(sb);
        if (sa == null && sb != null) return 1;
        if (sa != null && sb == null) return -1;
        return a.key.compareTo(b.key);
      });
    return [for (final entry in indexed) entry.value!];
  }

  await Future.wait(candidates.indexed.map((entry) async {
    final (index, source) = entry;
    final check = await playback.client.inspect(source, timeout: const Duration(seconds: 8));
    if (!check.ok || check.hls) return;
    checked[index] = DownloadOption(
      source: source,
      sizeBytes: check.sizeBytes ?? source.sizeBytes,
      acceptsRanges: check.acceptsRanges,
    );
    onOptions(results());
  }));
  return results();
}

enum DownloadState { queued, running, paused, done, failed }

/// Um filme ou episódio baixado (ou baixando).
class DownloadItem {
  DownloadItem({
    required this.taskId,
    required this.videoId,
    required this.meta,
    required this.mode,
    required this.url,
    required this.fileName,
    required this.quality,
    required this.audioLabel,
    required this.created,
    this.headers = const {},
    this.season,
    this.episode,
    this.episodeTitle,
    this.episodeThumb,
    this.sizeBytes,
    this.parallelBytes,
    this.subtitleFile,
    this.state = DownloadState.queued,
    this.progress = 0,
  });

  final String taskId;
  final String videoId;

  /// O filme, ou a série a que o episódio pertence.
  final MetaPreview meta;
  final AudioMode mode;
  final String url;
  final Map<String, String> headers;
  final String fileName;
  final String quality;
  final String audioLabel;
  final DateTime created;
  final int? season;
  final int? episode;
  final String? episodeTitle;
  final String? episodeThumb;
  int? sizeBytes;
  int? parallelBytes;

  String get transferId => parallelBytes == null ? taskId : '$taskId-parts';

  String? subtitleFile;
  DownloadState state;
  double progress;

  /// Velocidade atual em MB/s (só enquanto baixa; não é salva).
  double speed = -1;

  bool get isEpisode => season != null;
  bool get isDone => state == DownloadState.done;
  bool get isActive => state == DownloadState.queued || state == DownloadState.running;

  String get title => isEpisode ? '${meta.name} · T$season:E$episode' : meta.name;

  Episode? get asEpisode => isEpisode
      ? Episode(
          id: videoId,
          season: season!,
          number: episode!,
          title: episodeTitle ?? 'Episódio',
          thumbnail: episodeThumb,
        )
      : null;

  Map<String, dynamic> toJson() => {
    'taskId': taskId,
    'videoId': videoId,
    'meta': meta.toJson(),
    'mode': mode.name,
    'url': url,
    'headers': headers,
    'fileName': fileName,
    'quality': quality,
    'audioLabel': audioLabel,
    'created': created.millisecondsSinceEpoch,
    'season': season,
    'episode': episode,
    'episodeTitle': episodeTitle,
    'episodeThumb': episodeThumb,
    'sizeBytes': sizeBytes,
    if (parallelBytes != null) 'parallelBytes': parallelBytes,
    'subtitleFile': subtitleFile,
    'state': state.name,
    'progress': progress,
  };

  static DownloadItem? fromJson(dynamic j) {
    if (j is! Map) return null;
    try {
      return DownloadItem(
        taskId: j['taskId'] as String,
        videoId: j['videoId'] as String,
        meta: MetaPreview.fromJson(Map<String, dynamic>.from(j['meta'] as Map)),
        mode: AudioMode.values.asNameMap()[j['mode']] ?? AudioMode.legendado,
        url: j['url'] as String,
        headers: Map<String, String>.from((j['headers'] as Map?) ?? const {}),
        fileName: j['fileName'] as String,
        quality: (j['quality'] as String?) ?? 'HD',
        audioLabel: (j['audioLabel'] as String?) ?? '',
        created: DateTime.fromMillisecondsSinceEpoch((j['created'] as num?)?.toInt() ?? 0),
        season: (j['season'] as num?)?.toInt(),
        episode: (j['episode'] as num?)?.toInt(),
        episodeTitle: j['episodeTitle'] as String?,
        episodeThumb: j['episodeThumb'] as String?,
        sizeBytes: (j['sizeBytes'] as num?)?.toInt(),
        parallelBytes: (j['parallelBytes'] as num?)?.toInt(),
        subtitleFile: j['subtitleFile'] as String?,
        state: DownloadState.values.asNameMap()[j['state']] ?? DownloadState.failed,
        progress: (j['progress'] as num?)?.toDouble() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }
}

/// No Windows, a janela pode ficar minimizada durante as transferências.
class Downloads extends ChangeNotifier {
  Downloads({Playback? playback}) : _playback = playback ?? Playback.instance;
  static final instance = Downloads();

  final Playback _playback;
  static const _key = 'sabuflix.downloads';
  static const _group = 'sabuflix';
  static const _chunks = 3;
  static const _minParallelBytes = 64 * 1024 * 1024;
  static const _folder = 'downloads';
  static const _agent =
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36';

  final _items = <String, DownloadItem>{};
  SharedPreferences? _prefs;
  String? _dir;
  bool _ready = false;
  Timer? _saveDebounce;
  Future<void>? _initialization;
  static const _window = MethodChannel('sabuflix/downloads');
  bool get hasActive => _items.values.any((i) => i.isActive);
  bool _reportedActive = false;

  Future<void> _syncWindow() async {
    final active = hasActive;
    if (active == _reportedActive) return;
    _reportedActive = active;
    try {
      await _window.invokeMethod<void>(active ? 'active' : 'idle');
    } on PlatformException catch (e) {
      debugPrint('Janela de downloads: $e');
    } on MissingPluginException {
      // Testes sem a janela nativa.
    }
  }

  Future<bool> openFolder() async {
    await init();
    if (!Platform.isWindows || _dir == null) return false;
    try {
      final folder = await Directory(_dir!).create(recursive: true);
      await Process.start('explorer.exe', [folder.absolute.path], mode: ProcessStartMode.detached);
      return true;
    } on IOException {
      return false;
    }
  }


  List<DownloadItem> get items => _items.values.toList()..sort((a, b) => b.created.compareTo(a.created));

  /// Espaço ocupado pelos downloads concluídos.
  int get usedBytes => _items.values.where((i) => i.isDone).fold(0, (sum, i) => sum + (i.sizeBytes ?? 0));

  DownloadItem? forVideo(String videoId) {
    DownloadItem? found;
    for (final i in _items.values) {
      if (i.videoId != videoId) continue;
      if (i.isDone) return i;
      found ??= i;
    }
    return found;
  }

  /// Download concluído e com o arquivo ainda no aparelho.
  DownloadItem? playable(String videoId) {
    final i = forVideo(videoId);
    if (i == null || !i.isDone) return null;
    final path = filePath(i);
    return path != null && File(path).existsSync() ? i : null;
  }

  String? filePath(DownloadItem i) => _dir == null ? null : '$_dir${Platform.pathSeparator}${i.fileName}';
  String? subtitlePath(DownloadItem i) => _dir == null || i.subtitleFile == null ? null : '$_dir${Platform.pathSeparator}${i.subtitleFile}';

  /// Idioma da legenda baixada ("pob", "por", "eng"), tirado do nome do arquivo.
  String? subtitleLang(DownloadItem i) {
    final parts = i.subtitleFile?.split('.');
    return parts != null && parts.length >= 3 ? parts[parts.length - 2] : null;
  }

  Future<void> init() => _initialization ??= _initialize();

  Future<void> _initialize() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      final raw = jsonDecode(_prefs!.getString(_key) ?? '[]');
      if (raw is List) {
        for (final j in raw) {
          if (DownloadItem.fromJson(j) case final item?) _items[item.taskId] = item;
        }
      }
      final docs = await getApplicationDocumentsDirectory();
      _dir = '${docs.path}${Platform.pathSeparator}$_folder';
      if (Platform.isWindows) {
        addListener(_syncWindow);
        await Directory(_dir!).create(recursive: true);
      }
      notifyListeners();

      final fd = bd.FileDownloader();
      if (Platform.isWindows) {
        await fd.configure(desktopConfig: [
          // Dois vídeos e até três partes por vídeo. Cada pai também ocupa
          // um slot enquanto espera as partes terminarem.
          (bd.Config.holdingQueue, (2 * (_chunks + 1), 2 * (_chunks + 1), 2)),
          (bd.Config.tempFilePath, (await getTemporaryDirectory()).path),
        ]);
      } else {
        fd.configureNotification(
          running: const bd.TaskNotification('Baixando', '{displayName}'),
          complete: const bd.TaskNotification('Pronto para assistir', '{displayName}'),
          error: const bd.TaskNotification('O download falhou', '{displayName}'),
          paused: const bd.TaskNotification('Download pausado', '{displayName}'),
          progressBar: true,
        );
        // Filmes passam de 9 minutos para baixar: roda como serviço em primeiro plano.
        await fd.configure(androidConfig: [(bd.Config.runInForeground, bd.Config.always)]);
      }
      fd.updates.listen(_onUpdate);
      await fd.start(autoCleanDatabase: true);
      _ready = true;
      await _reconcile();
    } catch (e) {
      debugPrint('Downloads indisponíveis: $e');
    }
  }

  /// Acerta o estado do que mudou com o app fechado.
  Future<void> _reconcile() async {
    final db = bd.FileDownloader().database;
    for (final item in _items.values.toList()) {
      if (item.isDone) {
        if (Platform.isWindows && !await File(filePath(item)!).exists()) {
          item.state = DownloadState.failed;
          item.progress = 0;
          await db.deleteRecordWithId(item.transferId);
        }
        continue;
      }
      final rec = await db.recordForId(item.transferId);
      if (rec != null) {
        if (_needsParallelCheck(item, rec.status)) {
          await _finishParallel(item, rec.status);
          continue;
        }
        _applyStatus(item, rec.status);
        if (rec.progress >= 0) item.progress = rec.progress;
      } else if (item.parallelBytes != null && item.progress >= 1) {
        // Sem registro, 100% pode significar que o app fechou durante a montagem.
        await _finishParallel(item, bd.TaskStatus.complete);
      } else if (item.state != DownloadState.failed) {
        final path = filePath(item);
        item.state = path != null && File(path).existsSync() && item.progress >= 1
            ? DownloadState.done
            : DownloadState.failed;
      }
    }
    _save();
    notifyListeners();
  }

  void _applyStatus(DownloadItem item, bd.TaskStatus status) {
    item.state = switch (status) {
      bd.TaskStatus.enqueued || bd.TaskStatus.waitingToRetry => DownloadState.queued,
      bd.TaskStatus.running => DownloadState.running,
      bd.TaskStatus.paused => DownloadState.paused,
      bd.TaskStatus.complete => DownloadState.done,
      bd.TaskStatus.notFound || bd.TaskStatus.failed || bd.TaskStatus.canceled => DownloadState.failed,
    };
    if (item.state == DownloadState.done) item.progress = 1;
    if (item.state != DownloadState.running) item.speed = -1;
  }

  bool _needsParallelCheck(DownloadItem item, bd.TaskStatus status) =>
      item.parallelBytes != null && const {bd.TaskStatus.complete, bd.TaskStatus.failed,
        bd.TaskStatus.notFound}.contains(status);

  Future<void> _finishParallel(DownloadItem item, bd.TaskStatus status) async {
    final expectedBytes = item.parallelBytes;
    if (expectedBytes == null) return;
    final path = filePath(item);
    final file = path == null ? null : File(path);
    var complete = false;
    if (status == bd.TaskStatus.complete && file != null) {
      try {
        complete = await file.length() == expectedBytes;
      } on FileSystemException {
        // O tamanho não pôde ser confirmado.
      }
    }
    if (_items[item.taskId] != item || item.parallelBytes != expectedBytes) return;
    if (complete) {
      _applyStatus(item, bd.TaskStatus.complete);
      _save();
      notifyListeners();
      return;
    }

    final previousId = item.transferId;
    item
      ..parallelBytes = null
      ..state = DownloadState.queued
      ..progress = 0
      ..speed = -1;
    _save();
    notifyListeners();
    try {
      if (file != null && await file.exists()) await file.delete();
      await bd.FileDownloader().database.deleteRecordWithId(previousId);
    } catch (_) {
      // O download direto substitui o arquivo ao terminar.
    }
    if (_items[item.taskId] == item) await _enqueue(item);
  }

  void _onUpdate(bd.TaskUpdate u) {
    final id = u.task.taskId;
    final item = _items[id] ?? (id.endsWith('-parts') ? _items[id.substring(0, id.length - 6)] : null);
    if (item == null || item.transferId != id) return;
    switch (u) {
      case bd.TaskStatusUpdate():
        if (_needsParallelCheck(item, u.status)) {
          unawaited(_finishParallel(item, u.status));
          return;
        }
        _applyStatus(item, u.status);
        _save();
      case bd.TaskProgressUpdate():
        if (u.progress >= 0 && u.progress <= 1) {
          item.progress = u.progress;
          if (item.state == DownloadState.queued) item.state = DownloadState.running;
        }
        if (u.expectedFileSize > 0) item.sizeBytes = u.expectedFileSize;
        item.speed = u.networkSpeed;
        _saveSoon();
    }
    notifyListeners();
  }

  /// Começa a baixar. Se o vídeo já estiver baixado ou baixando, devolve o existente.
  Future<DownloadItem> start({
    required MetaPreview meta,
    Episode? episode,
    required DownloadOption option,
    required AudioMode mode,
  }) async {
    await init();
    final videoId = episode?.id ?? meta.id;
    final existing = forVideo(videoId);
    if (existing != null && existing.state != DownloadState.failed) return existing;
    if (existing != null) {
      await delete(existing);
      final replacement = forVideo(videoId);
      if (replacement != null) return replacement;
    }

    final s = option.source;
    final taskId = 'sx${DateTime.now().microsecondsSinceEpoch}';
    final ext =
        RegExp(
          r'\.(mkv|mp4|avi|webm|mov|m4v)$',
          caseSensitive: false,
        ).firstMatch(Uri.parse(s.url).path)?.group(0)?.toLowerCase() ??
        '.mkv';
    final headers = {'User-Agent': _agent, ...s.headers};
    final item = DownloadItem(
      taskId: taskId,
      videoId: videoId,
      meta: meta,
      mode: mode,
      url: s.url,
      headers: headers,
      fileName: Platform.isWindows
          ? windowsVideoName(meta.name, episode, taskId, ext)
          : '$taskId$ext',
      quality: s.qualityLabel,
      audioLabel: s.audioLabel,
      created: DateTime.now(),
      season: episode?.season,
      episode: episode?.number,
      episodeTitle: episode?.title,
      episodeThumb: episode?.thumbnail,
      sizeBytes: option.sizeBytes,
      parallelBytes: option.acceptsRanges &&
              (option.sizeBytes ?? 0) >= _minParallelBytes &&
              !headers.keys.any((key) => key.toLowerCase() == 'range') &&
              (Platform.isWindows || Platform.isAndroid)
          ? option.sizeBytes
          : null,
    );
    _items[taskId] = item;
    _save();
    notifyListeners();
    if (Platform.isAndroid) await _askNotifications();
    await _enqueue(item);
    if (_items[taskId] == item) unawaited(_fetchSubtitle(item, meta.type, s));
    return item;
  }

  Future<void> _enqueue(DownloadItem item) async {
    if (!_ready || _items[item.taskId] != item) {
      if (_items[item.taskId] == item) {
        _applyStatus(item, bd.TaskStatus.failed);
        _save();
        notifyListeners();
      }
      return;
    }
    final parallel = item.parallelBytes != null;
    var ok = false;
    try {
      final directory = Platform.isWindows ? _dir! : _folder;
      final base = Platform.isWindows ? bd.BaseDirectory.root : bd.BaseDirectory.applicationDocuments;
      final task = parallel
          ? bd.ParallelDownloadTask(
              taskId: item.transferId,
              url: item.url,
              filename: item.fileName,
              headers: item.headers,
              chunks: _chunks,
              directory: directory,
              baseDirectory: base,
              allowPause: true,
              group: _group,
              updates: bd.Updates.statusAndProgress,
              displayName: item.title,
              metaData: item.videoId,
            )
          : bd.DownloadTask(
              taskId: item.transferId,
              url: item.url,
              filename: item.fileName,
              headers: item.headers,
              directory: directory,
              baseDirectory: base,
              allowPause: true,
              group: _group,
              updates: bd.Updates.statusAndProgress,
              retries: 3,
              displayName: item.title,
              metaData: item.videoId,
              transferHints: const {bd.TransferHint.userInitiated, bd.TransferHint.largeFile},
            );
      ok = await bd.FileDownloader().enqueue(task);
    } catch (_) {
      ok = false;
    }
    if (ok || _items[item.taskId] != item) return;
    if (parallel) {
      await _finishParallel(item, bd.TaskStatus.failed);
      return;
    }
    _applyStatus(item, bd.TaskStatus.failed);
    _save();
    notifyListeners();
  }

  Future<void> _askNotifications() async {
    try {
      final p = bd.FileDownloader().permissions;
      if (await p.status(bd.PermissionType.notifications) != bd.PermissionStatus.granted) {
        await p.request(bd.PermissionType.notifications);
      }
    } catch (_) {}
  }

  /// Baixa junto a legenda em português (ou inglês), para o modo legendado sem internet.
  Future<void> _fetchSubtitle(DownloadItem item, String type, StreamSource source) async {
    try {
      final (_, subs) = await _playback.fetchAll(type, item.videoId);
      // A do mesmo lançamento do arquivo baixado (sincronia), já limpa.
      final choices = [...source.subtitles, ...subs];
      final best = pickSubtitle(choices, source);
      if (best == null || _dir == null) return;
      final result = await SubtitleTexts.loadWithFallback(best, choices, source);
      if (result == null) return;
      final (selected, text) = result;
      await Directory(_dir!).create(recursive: true);
      if (!_items.containsKey(item.taskId)) return;
      final stem = Platform.isWindows ? item.fileName.substring(0, item.fileName.lastIndexOf('.')) : item.taskId;
      final lang = selected.lang.replaceAll(RegExp('[^a-zA-Z0-9-]'), '');
      final name = '$stem.$lang.vtt';
      await File('$_dir/$name').writeAsString(text);
      if (!_items.containsKey(item.taskId)) {
        await File('$_dir/$name').delete();
        return;
      }
      item.subtitleFile = name;
      notifyListeners();
      _save();
    } catch (_) {}
  }

  Future<bd.Task?> _task(DownloadItem item) async =>
      await bd.FileDownloader().taskForId(item.transferId) ??
      (await bd.FileDownloader().database.recordForId(item.transferId))?.task;

  Future<void> pause(DownloadItem item) async {
    final t = await _task(item);
    if (t is bd.DownloadTask) await bd.FileDownloader().pause(t);
  }

  Future<void> resume(DownloadItem item) async {
    final t = await _task(item);
    if (t is bd.DownloadTask && await bd.FileDownloader().resume(t)) return;
    await retry(item);
  }

  /// Recomeça um download que falhou, com o mesmo link.
  Future<void> retry(DownloadItem item) async {
    if (item.isActive || _items[item.taskId] != item) return;
    if (item.parallelBytes != null) {
      await bd.FileDownloader().cancelTaskWithId(item.transferId);
      await _finishParallel(item, bd.TaskStatus.failed);
      return;
    }
    item
      ..state = DownloadState.queued
      ..progress = 0;
    notifyListeners();
    try {
      await bd.FileDownloader().database.deleteRecordWithId(item.transferId);
    } catch (_) {}
    await _enqueue(item);
  }

  Future<void> delete(DownloadItem item) async {
    _items.remove(item.taskId);
    _save();
    notifyListeners();
    try {
      await bd.FileDownloader().cancelTaskWithId(item.transferId);
      await bd.FileDownloader().database.deleteRecordWithId(item.transferId);
    } catch (_) {}
    for (final path in [filePath(item), subtitlePath(item)]) {
      if (path == null) continue;
      try {
        final f = File(path);
        if (f.existsSync()) await f.delete();
      } catch (_) {}
    }
  }

  void _saveSoon() {
    if (_saveDebounce?.isActive == true) return;
    _saveDebounce = Timer(const Duration(seconds: 3), _save);
  }

  void _save() {
    _saveDebounce?.cancel();
    _prefs?.setString(_key, jsonEncode(_items.values.map((i) => i.toJson()).toList()));
  }
}

String windowsVideoName(String title, Episode? episode, String id, String extension) {
  final clean = title.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  final name = String.fromCharCodes(clean.runes.take(56));
  final suffix = episode == null ? '' : ' T${episode.season}E${episode.number}';
  return 'Sabuflix - $name$suffix [$id]$extension';
}
