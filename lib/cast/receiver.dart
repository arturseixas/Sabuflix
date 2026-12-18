import 'devices.dart';

/// O que mandar para a TV.
class CastMedia {
  const CastMedia({
    required this.url,
    required this.container,
    required this.title,
    this.subtitle,
    this.image,
    this.vttUrl,
    this.srtUrl,
    this.start = Duration.zero,
    this.mimeOverride,
    this.textTracks = const [],
    this.activeTextTrack,
  });

  final String url;

  /// "mkv", "mp4" ou "m3u8".
  final String container;
  final String title;

  /// Linha de baixo (ex.: "T1:E3 · Piloto").
  final String? subtitle;
  final String? image;
  final String? vttUrl;
  final String? srtUrl;
  final Duration start;

  /// Tipo com o nome exato que a TV declarou aceitar (DLNA).
  final String? mimeOverride;

  /// Legendas para a TV poder trocar na hora (Google Cast). Vazio: só [vttUrl].
  final List<CastTrack> textTracks;

  /// Qual de [textTracks] começa ligada (null: nenhuma).
  final int? activeTextTrack;

  String get mime => mimeOverride ?? standardMime(container);

  static String standardMime(String container) => switch (container) {
    'mp4' => 'video/mp4',
    'm3u8' => 'application/x-mpegurl',
    'webm' => 'video/webm',
    _ => 'video/x-matroska',
  };
}

/// Faixa de legenda ou de áudio na TV.
class CastTrack {
  const CastTrack({required this.id, required this.name, this.language, this.url});
  final int id;
  final String name;
  final String? language;

  /// Legenda: endereço do arquivo (WebVTT).
  final String? url;
}

enum CastState { idle, loading, playing, paused, ended, error }

class CastStatus {
  const CastStatus(this.state, {this.position = Duration.zero, this.duration});
  final CastState state;
  final Duration position;
  final Duration? duration;

  @override
  String toString() => 'CastStatus($state, $position / $duration)';
}

class CastException implements Exception {
  CastException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Uma TV conectada. Cada protocolo implementa o que consegue.
abstract class CastReceiver {
  CastDevice get device;

  /// Pode ir para um ponto exato do vídeo (Roku não pode).
  bool get canSeek;

  /// Mostra legenda mandada pelo celular.
  bool get canSubtitle;

  /// Pode começar do ponto onde a pessoa parou.
  bool get canStartAt => canSeek;

  /// Nome do tipo que esta TV aceita para [container] ("mkv", "mp4"...), ou null
  /// se ela não toca esse formato. Por padrão, o nome comum.
  Future<String?> mimeFor(String container) async => CastMedia.standardMime(container);

  /// Troca a legenda sem recarregar o vídeo (Google Cast). As outras TVs
  /// recarregam do mesmo ponto com a legenda nova.
  bool get liveSubtitleSwitch => false;
  Future<void> setTextTrack(int? id) async {}

  /// Faixas de áudio que a TV expõe (Google Cast com HLS de vários áudios).
  List<CastTrack> get audioTracks => const [];
  int? get activeAudioTrack => null;
  Future<void> setAudioTrack(int id) async {}

  /// Manda o vídeo e começa a tocar. Lança [CastException] se a TV recusar.
  Future<void> load(CastMedia media);
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);

  /// Volta uns segundos (todas as TVs têm algum jeito).
  Future<void> replay(Duration amount);
  Future<void> stop();
  Future<CastStatus> status();
  Future<void> close();
}
