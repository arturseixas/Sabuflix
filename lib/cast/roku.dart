import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import 'devices.dart';
import 'receiver.dart';

/// Roku pelo ECP (External Control Protocol, porta 8060): o vídeo toca no
/// player do próprio Roku ("Play on Roku", canal 15985), e o celular vira controle.
///
/// O Roku precisa permitir controle pela rede: Configurações > Sistema >
/// Configurações avançadas do sistema > Controle por aplicativos móveis >
/// Acesso à rede: Padrão (ou Permissivo).
class RokuReceiver extends CastReceiver {
  RokuReceiver(this.device, {http.Client? client}) : _client = client ?? http.Client();

  @override
  final CastDevice device;
  final http.Client _client;

  static const playOnRoku = '15985';

  String get _base => 'http://${device.host}:${device.port}';

  @override
  bool get canSeek => false;

  @override
  bool get canSubtitle => false;

  /// O "Play on Roku" só abre MP4 (e HLS). MKV ele não reconhece: nem tenta.
  @override
  Future<String?> mimeFor(String container) async => switch (container) {
    'mp4' => 'video/mp4',
    'm3u8' => 'application/x-mpegurl',
    _ => null,
  };

  static String formatFor(String container) => switch (container) {
    'm3u8' => 'hls',
    'mp4' => 'mp4',
    _ => 'mkv',
  };

  /// Link que o Roku entende para tocar um vídeo.
  Uri playUri(CastMedia media, {String verb = 'input'}) => Uri.parse('$_base/$verb/$playOnRoku').replace(
    queryParameters: {
      't': 'v',
      'u': media.url,
      'videoName': media.subtitle == null ? media.title : '${media.title} · ${media.subtitle}',
      'videoFormat': formatFor(media.container),
      'k': '(null)',
    },
  );

  @override
  Future<void> load(CastMedia media) async {
    var res = await _client.post(playUri(media)).timeout(const Duration(seconds: 8));
    // Alguns modelos só aceitam pelo "launch".
    if (res.statusCode >= 400) {
      res = await _client.post(playUri(media, verb: 'launch')).timeout(const Duration(seconds: 8));
    }
    if (res.statusCode == 403) {
      throw CastException(
        'O Roku recusou o controle pelo celular. Ative em Configurações > Sistema > Configurações avançadas > Controle por aplicativos móveis.',
      );
    }
    if (res.statusCode >= 400) throw CastException('O Roku não aceitou o vídeo (${res.statusCode}).');
  }

  Future<void> _key(String key) async {
    await _client.post(Uri.parse('$_base/keypress/$key')).timeout(const Duration(seconds: 5));
  }

  @override
  Future<void> play() async {
    if ((await status()).state != CastState.playing) await _key('Play');
  }

  @override
  Future<void> pause() async {
    if ((await status()).state == CastState.playing) await _key('Play');
  }

  @override
  Future<void> seek(Duration position) async => throw UnsupportedError('Roku não avança para um ponto exato');

  @override
  Future<void> replay(Duration amount) => _key('InstantReplay');

  @override
  Future<void> stop() => _key('Home');

  @override
  Future<CastStatus> status() async {
    final res = await _client.get(Uri.parse('$_base/query/media-player')).timeout(const Duration(seconds: 5));
    if (res.statusCode != 200) return const CastStatus(CastState.idle);
    return parseRokuStatus(res.body);
  }

  @override
  Future<void> close() async {}
}

/// Lê `GET /query/media-player`:
/// `<player error="false" state="play"><position>12000 ms</position><duration>...</duration></player>`
CastStatus parseRokuStatus(String xml) {
  try {
    final player = XmlDocument.parse(xml).rootElement;
    Duration? ms(String name) {
      final t = player.getElement(name)?.innerText ?? '';
      final n = int.tryParse(t.replaceAll(RegExp(r'[^0-9]'), ''));
      return n == null ? null : Duration(milliseconds: n);
    }

    final error = player.getAttribute('error') == 'true';
    final state = switch (player.getAttribute('state')) {
      _ when error => CastState.error,
      'play' => CastState.playing,
      'pause' => CastState.paused,
      'buffer' || 'startup' || 'open' => CastState.loading,
      'finished' => CastState.ended,
      _ => CastState.idle, // close, stop, none
    };
    return CastStatus(state, position: ms('position') ?? Duration.zero, duration: ms('duration'));
  } catch (_) {
    return const CastStatus(CastState.idle);
  }
}
