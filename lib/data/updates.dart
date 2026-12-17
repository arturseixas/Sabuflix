import 'dart:async';
import 'dart:convert';

import 'package:background_downloader/background_downloader.dart' as bd;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Uma versão nova publicada nas Releases do GitHub.
class AppUpdate {
  const AppUpdate({required this.build, required this.apkUrl, this.notes = '', this.sizeBytes});
  final int build;
  final String apkUrl;

  /// O que mudou (a mensagem do commit da build), sem as linhas técnicas.
  final String notes;
  final int? sizeBytes;

  /// Lê `GET /repos/{repo}/releases/latest`. Só aceita tags "build-N" com o APK anexado.
  static AppUpdate? fromRelease(dynamic json) {
    if (json is! Map) return null;
    final tag = RegExp(r'^build-(\d+)$').firstMatch('${json['tag_name'] ?? ''}');
    if (tag == null) return null;
    final assets = json['assets'] is List ? json['assets'] as List : const [];
    for (final a in assets) {
      if (a is Map && a['name'] == 'sabuflix.apk' && a['browser_download_url'] is String) {
        return AppUpdate(
          build: int.parse(tag.group(1)!),
          apkUrl: a['browser_download_url'] as String,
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

/// Procura versão nova no GitHub e instala baixando o APK e abrindo o instalador.
class Updater extends ChangeNotifier {
  Updater({http.Client? client, int? currentBuild})
    : _client = client ?? http.Client(),
      currentBuild = currentBuild ?? const int.fromEnvironment('BUILD_NUMBER');

  static final instance = Updater();

  static const repo = 'arturseixas/sabuflix';
  static const releasesPage = 'https://github.com/$repo/releases/latest';
  static const _snoozeKey = 'sabuflix.update_snooze';
  static const _snooze = Duration(hours: 12);

  final http.Client _client;

  /// Número da build deste APK (vem do workflow). 0 = compilado à mão: não procura.
  final int currentBuild;

  AppUpdate? available;
  DateTime? _lastCheck;

  /// Progresso do download do APK (0–1), ou null se não está baixando.
  double? progress;
  String? error;

  bool get enabled => currentBuild > 0;

  /// Consulta o GitHub (no máximo uma vez por hora, a menos que [force]).
  Future<AppUpdate?> check({bool force = false}) async {
    if (!enabled) return null;
    final now = DateTime.now();
    if (!force && _lastCheck != null && now.difference(_lastCheck!) < const Duration(hours: 1)) return available;
    _lastCheck = now;
    try {
      final res = await _client
          .get(
            Uri.parse('https://api.github.com/repos/$repo/releases/latest'),
            headers: {'Accept': 'application/vnd.github+json'},
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return available;
      final update = AppUpdate.fromRelease(jsonDecode(utf8.decode(res.bodyBytes)));
      available = update != null && update.build > currentBuild ? update : null;
      notifyListeners();
    } catch (_) {}
    return available;
  }

  /// Mostrar o aviso agora? Não, se o usuário disse "Depois" para esta build há pouco.
  Future<bool> shouldPrompt() async {
    final u = available;
    if (u == null) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_snoozeKey)?.split(':');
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
      await prefs.setString(_snoozeKey, '${u.build}:${DateTime.now().add(_snooze).millisecondsSinceEpoch}');
    } catch (_) {}
  }

  /// Baixa o APK (com notificação) e abre o instalador do Android.
  /// Retorna false se não conseguiu; [error] diz o porquê.
  Future<bool> install() async {
    final u = available;
    if (u == null || progress != null) return false;
    progress = 0;
    error = null;
    notifyListeners();
    try {
      final task = bd.DownloadTask(
        taskId: 'update-${u.build}',
        url: u.apkUrl,
        filename: 'sabuflix-build-${u.build}.apk',
        directory: 'updates',
        baseDirectory: bd.BaseDirectory.temporary,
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
      progress = null;
      notifyListeners();
    }
  }
}
