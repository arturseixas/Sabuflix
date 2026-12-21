import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart' as bd;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'downloads.dart';

/// Uma versão nova publicada nas Releases do GitHub.
class AppUpdate {
  const AppUpdate({required this.build, required this.url, this.digest, this.notes = '', this.sizeBytes});
  final int build;
  final String url;
  final String? digest;

  /// O que mudou (a mensagem do commit da build), sem as linhas técnicas.
  final String notes;
  final int? sizeBytes;

  /// Lê `GET /repos/{repo}/releases/latest`. Só aceita tags "build-N" com o APK anexado.
  static AppUpdate? fromRelease(dynamic json, {bool windows = false}) {
    if (json is! Map) return null;
    if (json['draft'] == true || json['prerelease'] == true) return null;
    final prefix = windows ? 'windows-' : 'build-';
    final tag = RegExp('^${prefix}([0-9]+)' r'$').firstMatch('${json['tag_name'] ?? ''}');
    final filename = windows ? Updater.windowsInstaller : 'sabuflix.apk';
    if (tag == null) return null;
    final assets = json['assets'] is List ? json['assets'] as List : const [];
    for (final a in assets) {
      if (a is Map && a['name'] == filename && a['browser_download_url'] is String) {
        final url = a['browser_download_url'] as String;
        final digest = a['digest'];
        if (windows) {
          final expected = 'https://github.com/${Updater.repo}/releases/download/${tag.group(0)}/$filename';
          if (url.toLowerCase() != expected.toLowerCase() ||
              digest is! String || !RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(digest)) continue;
        }
        final build = int.tryParse(tag.group(1)!);
        if (build == null) return null;
        return AppUpdate(
          build: build,
          url: url,
          digest: digest is String ? digest : null,
          notes: releaseNotes('${json['body'] ?? ''}'),
          sizeBytes: (a['size'] as num?)?.toInt(),
        );
      }
    }
    return null;
  }
}

/// Tira do texto da release só o que interessa a quem usa: o título e os itens
/// do commit, sem as instruções de instalação e as linhas de autoria.
String releaseNotes(String body) {
  final head = body.split(RegExp(r'\n-{3,}\s*\n')).first;
  final lines = head
      .split('\n')
      .map((l) => l.trimRight())
      .where(
        (l) => !RegExp(
          r'^(Co-Authored-By|Claude-Session|APK do Sabuflix|\*\*Instalar|\(permita)',
          caseSensitive: false,
        ).hasMatch(l.trim()),
      )
      .toList();
  final text = lines.join('\n').trim().replaceAll(RegExp(r'\n{3,}'), '\n\n');
  return text.length > 900 ? '${text.substring(0, 900).trimRight()}…' : text;
}

/// Consulta as versões publicadas e abre o instalador de cada plataforma.
class Updater extends ChangeNotifier {
  Updater({http.Client? client, int? currentBuild, bool? windows})
    : isWindows = windows ?? Platform.isWindows,
      _client = client ?? http.Client(),
      currentBuild = currentBuild ?? const int.fromEnvironment('BUILD_NUMBER');

  static final instance = Updater();

  static const repo = 'arturseixas/sabuflix';
  static const windowsInstaller = 'Sabuflix-Setup-x64.exe';
  static const _snoozeKey = 'sabuflix.update_snooze';
  static const _snooze = Duration(hours: 12);

  final http.Client _client;
  final bool isWindows;
  String get _snoozePref => isWindows ? '${_snoozeKey}_windows' : _snoozeKey;

  /// Número desta build (vem do workflow). 0 = compilado à mão: não procura.
  final int currentBuild;

  AppUpdate? available;
  DateTime? _lastCheck;

  /// Progresso do download do instalador (0–1), ou null se não está baixando.
  double? progress;
  String? error;
  bool checkFailed = false;
  Future<AppUpdate?>? _checking;

  bool get enabled => currentBuild > 0;

  /// Consulta o GitHub (no máximo uma vez por hora, a menos que [force]).
  Future<AppUpdate?> check({bool force = false}) async {
    if (!enabled) return null;
    if (_checking case final pending?) return pending;
    final now = DateTime.now();
    if (!force && _lastCheck != null && now.difference(_lastCheck!) < const Duration(hours: 1)) return available;
    final pending = _fetchUpdate();
    _checking = pending;
    try {
      return await pending;
    } finally {
      _checking = null;
    }
  }

  Future<AppUpdate?> _fetchUpdate() async {
    try {
      final update = isWindows ? await _windowsRelease() : AppUpdate.fromRelease(await _releaseJson('/latest'));
      available = update != null && update.build > currentBuild ? update : null;
      _lastCheck = DateTime.now();
      checkFailed = false;
    } catch (_) {
      checkFailed = true;
      _lastCheck = DateTime.now().subtract(const Duration(minutes: 55));
    }
    notifyListeners();
    return available;
  }

  Future<dynamic> _releaseJson(String suffix) async {
    final response = await _client.get(
      Uri.parse('https://api.github.com/repos/$repo/releases$suffix'),
      headers: {'Accept': 'application/vnd.github+json'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) throw HttpException('GitHub HTTP ${response.statusCode}');
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  Future<AppUpdate?> _windowsRelease() async {
    for (var page = 1; ; page++) {
      final releases = await _releaseJson('?per_page=100&page=$page') as List;
      AppUpdate? newest;
      for (final release in releases) {
        final candidate = AppUpdate.fromRelease(release, windows: true);
        if (candidate != null && (newest == null || candidate.build > newest.build)) newest = candidate;
      }
      if (newest != null || releases.length < 100) return newest;
    }
  }

  /// Mostrar o aviso agora? Não, se o usuário disse "Depois" para esta build há pouco.
  Future<bool> shouldPrompt() async {
    final u = available;
    if (u == null) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_snoozePref)?.split(':');
      if (raw != null && raw.length == 2 && int.tryParse(raw[0]) == u.build) {
        final until = DateTime.fromMillisecondsSinceEpoch(int.tryParse(raw[1]) ?? 0);
        if (DateTime.now().isBefore(until)) return false;
      }
    } catch (_) {}
    return true;
  }

  Future<void> snooze() async {
    final u = available;
    if (u == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_snoozePref, '${u.build}:${DateTime.now().add(_snooze).millisecondsSinceEpoch}');
    } catch (_) {}
  }

  /// Baixa e abre o instalador. No Windows, encerra o app para liberar os arquivos.
  /// Retorna false se não conseguiu; [error] diz o porquê.
  Future<bool> install() async {
    final u = available;
    if (u == null || progress != null) return false;
    if (_windowsDownloadsActive()) return false;
    progress = 0;
    error = null;
    notifyListeners();
    Directory? staging;
    try {
      if (isWindows) staging = await Directory.systemTemp.createTemp('sabuflix-update-');
      final task = bd.DownloadTask(
        taskId: 'update-${u.build}',
        url: u.url,
        filename: isWindows ? windowsInstaller : 'sabuflix-build-${u.build}.apk',
        directory: staging?.absolute.path ?? 'updates',
        baseDirectory: isWindows ? bd.BaseDirectory.root : bd.BaseDirectory.temporary,
        group: 'sabuflix-update',
        updates: bd.Updates.statusAndProgress,
        retries: 2,
        displayName: 'Sabuflix build ${u.build}',
      );
      final result = await bd.FileDownloader().download(
        task,
        onProgress: (p) {
          if (p >= 0 && p <= 1) {
            progress = p;
            notifyListeners();
          }
        },
      );
      if (result.status != bd.TaskStatus.complete) {
        error = 'O download não terminou. Verifique a internet.';
        return false;
      }
      progress = 1;
      notifyListeners();
      if (isWindows) {
        final file = File(await task.filePath());
        final digest = await sha256.bind(file.openRead()).first;
        if ('sha256:$digest' != u.digest) {
          error = 'O instalador baixado não passou na verificação de integridade.';
          return false;
        }
        if (_windowsDownloadsActive()) return false;
        await Process.start(file.path, ['/NORESTART'], mode: ProcessStartMode.detached);
        exit(0);
      }
      final opened = await bd.FileDownloader().openFile(
        task: task,
        mimeType: 'application/vnd.android.package-archive',
      );
      if (!opened) error = 'Não foi possível abrir o instalador.';
      return opened;
    } catch (_) {
      error = 'Não foi possível baixar a atualização.';
      return false;
    } finally {
      if (staging != null) {
        try {
          await staging.delete(recursive: true);
        } on IOException {
          // A limpeza do cache não altera o resultado da instalação.
        }
      }
      progress = null;
      notifyListeners();
    }
  }
  bool _windowsDownloadsActive() {
    if (!isWindows || !Downloads.instance.hasActive) return false;
    error = 'Pause os downloads de vídeo antes de atualizar.';
    notifyListeners();
    return true;
  }
}
