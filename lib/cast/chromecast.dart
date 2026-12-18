import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'devices.dart';
import 'receiver.dart';

/// Mensagem do protocolo Google Cast (CASTV2), codificada em protobuf à mão:
/// só os campos de texto que o app usa.
class CastMessage {
  const CastMessage({required this.source, required this.destination, required this.namespace, required this.payload});
  final String source;
  final String destination;
  final String namespace;
  final String payload;

  Map<String, dynamic> get json {
    try {
      final j = jsonDecode(payload);
      return j is Map<String, dynamic> ? j : const {};
    } catch (_) {
      return const {};
    }
  }

  /// Com o prefixo de 4 bytes (tamanho) que vai no socket.
  Uint8List encode() {
    final b = BytesBuilder();
    void varint(int v) {
      while (v >= 0x80) {
        b.addByte((v & 0x7f) | 0x80);
        v >>= 7;
      }
      b.addByte(v);
    }

    void str(int field, String s) {
      final bytes = utf8.encode(s);
      varint((field << 3) | 2);
      varint(bytes.length);
      b.add(bytes);
    }

    varint(1 << 3); // protocol_version = CASTV2_1_0 (0)
    varint(0);
    str(2, source);
    str(3, destination);
    str(4, namespace);
    varint(5 << 3); // payload_type = STRING (0)
    varint(0);
    str(6, payload);
    final body = b.toBytes();
    final out = Uint8List(body.length + 4);
    ByteData.view(out.buffer).setUint32(0, body.length);
    out.setRange(4, out.length, body);
    return out;
  }

  /// Lê o corpo (sem o prefixo de tamanho).
  static CastMessage decode(Uint8List body) {
    var i = 0;
    int varint() {
      var result = 0, shift = 0;
      while (true) {
        final byte = body[i++];
        result |= (byte & 0x7f) << shift;
        if (byte & 0x80 == 0) return result;
        shift += 7;
      }
    }

    final strings = <int, String>{};
    while (i < body.length) {
      final tag = varint();
      final field = tag >> 3, wire = tag & 7;
      if (wire == 0) {
        varint();
      } else if (wire == 2) {
        final len = varint();
        if (field >= 2 && field <= 6) strings[field] = utf8.decode(body.sublist(i, i + len), allowMalformed: true);
        i += len;
      } else {
        break; // tipo que não usamos
      }
    }
    return CastMessage(
      source: strings[2] ?? '',
      destination: strings[3] ?? '',
      namespace: strings[4] ?? '',
      payload: strings[6] ?? '',
    );
  }
}

/// Junta os bytes do socket em mensagens inteiras.
class CastFramer extends StreamTransformerBase<List<int>, CastMessage> {
  @override
  Stream<CastMessage> bind(Stream<List<int>> stream) async* {
    final buffer = BytesBuilder(copy: false);
    var pending = Uint8List(0);
    await for (final chunk in stream) {
      buffer
        ..add(pending)
        ..add(chunk);
      var data = buffer.takeBytes();
      var offset = 0;
      while (data.length - offset >= 4) {
        final len = ByteData.view(data.buffer, data.offsetInBytes + offset, 4).getUint32(0);
        if (data.length - offset - 4 < len) break;
        yield CastMessage.decode(Uint8List.sublistView(data, offset + 4, offset + 4 + len));
        offset += 4 + len;
      }
      pending = Uint8List.fromList(data.sublist(offset));
    }
  }
}

typedef CastConnector = Future<(Stream<List<int>>, StreamSink<List<int>>, Future<void> Function())> Function();

/// Google TV / Chromecast: abre o "Default Media Receiver" do Google e manda o vídeo.
class ChromecastReceiver extends CastReceiver {
  ChromecastReceiver(this.device, {CastConnector? connector}) : _connector = connector ?? _tls(device);

  @override
  final CastDevice device;
  final CastConnector _connector;

  static const defaultMediaReceiver = 'CC1AD845';
  static const nsConnection = 'urn:x-cast:com.google.cast.tp.connection';
  static const nsHeartbeat = 'urn:x-cast:com.google.cast.tp.heartbeat';
  static const nsReceiver = 'urn:x-cast:com.google.cast.receiver';
  static const nsMedia = 'urn:x-cast:com.google.cast.media';
  static const _sender = 'sender-sabuflix';

  StreamSink<List<int>>? _sink;
  Future<void> Function()? _closeSocket;
  StreamSubscription<CastMessage>? _sub;
  Timer? _heartbeat;
  String? _transport;
  String? _sessionId;
  int? _mediaSession;
  var _requestId = 1;
  final _waiting = <int, Completer<Map<String, dynamic>>>{};
  final _receiverStatus = StreamController<Map<String, dynamic>>.broadcast();
  CastStatus _last = const CastStatus(CastState.idle);

  @override
  bool get canSeek => true;

  @override
  bool get canSubtitle => true;

  static CastConnector _tls(CastDevice d) => () async {
    // O Chromecast usa certificado próprio, sem cadeia pública.
    final socket = await SecureSocket.connect(
      d.host,
      d.port,
      onBadCertificate: (_) => true,
      timeout: const Duration(seconds: 6),
    );
    return (socket as Stream<List<int>>, socket as StreamSink<List<int>>, () => socket.close());
  };

  void _send(String destination, String namespace, Map<String, dynamic> payload) {
    _sink?.add(
      CastMessage(
        source: _sender,
        destination: destination,
        namespace: namespace,
        payload: jsonEncode(payload),
      ).encode(),
    );
  }

  Future<Map<String, dynamic>> _request(
    String destination,
    String namespace,
    Map<String, dynamic> payload, {
    Duration timeout = const Duration(seconds: 12),
  }) {
    final id = _requestId++;
    final c = Completer<Map<String, dynamic>>();
    _waiting[id] = c;
    _send(destination, namespace, {...payload, 'requestId': id});
    return c.future.timeout(
      timeout,
      onTimeout: () {
        _waiting.remove(id);
        throw CastException('A TV não respondeu.');
      },
    );
  }

  Future<void> _connect() async {
    if (_sink != null) return;
    final (stream, sink, close) = await _connector();
    _sink = sink;
    _closeSocket = close;
    _sub = stream.transform(CastFramer()).listen(_onMessage, onError: (_) {}, onDone: _onClosed);
    _send('receiver-0', nsConnection, {'type': 'CONNECT'});
    _heartbeat = Timer.periodic(const Duration(seconds: 5), (_) => _send('receiver-0', nsHeartbeat, {'type': 'PING'}));
  }

  void _onClosed() {
    _sink = null;
    _heartbeat?.cancel();
    _last = const CastStatus(CastState.idle);
  }

  void _onMessage(CastMessage m) {
    final j = m.json;
    final type = j['type'];
    if (m.namespace == nsHeartbeat && type == 'PING') {
      _send(m.source, nsHeartbeat, {'type': 'PONG'});
      return;
    }
    if (type == 'RECEIVER_STATUS') _receiverStatus.add(j);
    if (type == 'MEDIA_STATUS') {
      final list = j['status'];
      if (list is List && list.isNotEmpty && list.first is Map) _applyMediaStatus(list.first as Map);
    }
    final id = j['requestId'];
    if (id is int && id != 0) _waiting.remove(id)?.complete(j);
  }

  final _audio = <CastTrack>[];
  final _textIds = <int>{};
  List<int> _active = const [];

  @override
  bool get liveSubtitleSwitch => true;

  @override
  List<CastTrack> get audioTracks => List.unmodifiable(_audio);

  @override
  int? get activeAudioTrack => _active.where((id) => _audio.any((a) => a.id == id)).firstOrNull;

  @override
  Future<void> setTextTrack(int? id) async {
    final audio = activeAudioTrack;
    await _media('EDIT_TRACKS_INFO', {
      'activeTrackIds': [?id, ?audio],
    });
  }

  @override
  Future<void> setAudioTrack(int id) async {
    final text = _active.where(_textIds.contains).firstOrNull;
    await _media('EDIT_TRACKS_INFO', {
      'activeTrackIds': [id, ?text],
    });
  }

  void _applyMediaStatus(Map s) {
    final session = s['mediaSessionId'];
    if (session is int) _mediaSession = session;
    final active = s['activeTrackIds'];
    if (active is List) _active = active.whereType<int>().toList();
    final media = s['media'];
    final tracks = media is Map ? media['tracks'] : null;
    if (tracks is List) {
      _audio
        ..clear()
        ..addAll([
          for (final t in tracks.whereType<Map>())
            if (t['type'] == 'AUDIO' && t['trackId'] is int)
              CastTrack(
                id: t['trackId'] as int,
                name: (t['name'] as String?) ?? (t['language'] as String?) ?? 'Áudio ${t['trackId']}',
                language: t['language'] as String?,
              ),
        ]);
      _textIds
        ..clear()
        ..addAll([
          for (final t in tracks.whereType<Map>())
            if (t['type'] == 'TEXT' && t['trackId'] is int) t['trackId'] as int,
        ]);
    }
    final duration = media is Map && media['duration'] is num ? media['duration'] as num : null;
    final state = switch (s['playerState']) {
      'PLAYING' => CastState.playing,
      'PAUSED' => CastState.paused,
      'BUFFERING' || 'LOADING' => CastState.loading,
      'IDLE' when s['idleReason'] == 'FINISHED' => CastState.ended,
      'IDLE' when s['idleReason'] == 'ERROR' => CastState.error,
      _ => CastState.idle,
    };
    final time = s['currentTime'] is num ? s['currentTime'] as num : 0;
    _last = CastStatus(
      state,
      position: Duration(milliseconds: (time * 1000).round()),
      duration: duration == null ? _last.duration : Duration(milliseconds: (duration * 1000).round()),
    );
  }

  /// Abre o player padrão do Google na TV e conecta nele.
  Future<void> _launch() async {
    final status = await _request('receiver-0', nsReceiver, {'type': 'LAUNCH', 'appId': defaultMediaReceiver});
    Map? app;
    for (var tries = 0; tries < 2 && app == null; tries++) {
      final apps = (status['status'] is Map ? status['status']['applications'] : null) as List?;
      app = apps?.whereType<Map>().where((a) => a['appId'] == defaultMediaReceiver).firstOrNull;
      if (app == null) {
        final next = await _receiverStatus.stream.first.timeout(const Duration(seconds: 10));
        final apps2 = (next['status'] is Map ? next['status']['applications'] : null) as List?;
        app = apps2?.whereType<Map>().where((a) => a['appId'] == defaultMediaReceiver).firstOrNull;
      }
    }
    if (app == null) throw CastException('Não foi possível abrir o player na TV.');
    _transport = app['transportId'] as String?;
    _sessionId = app['sessionId'] as String?;
    if (_transport == null) throw CastException('Não foi possível abrir o player na TV.');
    _send(_transport!, nsConnection, {'type': 'CONNECT'});
  }

  /// Corpo do LOAD, com legenda em WebVTT como faixa de texto ativa.
  static Map<String, dynamic> loadPayload(CastMedia media, {String? sessionId}) => {
    'type': 'LOAD',
    'sessionId': ?sessionId,
    'autoplay': true,
    'currentTime': media.start.inMilliseconds / 1000,
    if (media.textTracks.isNotEmpty)
      'activeTrackIds': [?media.activeTextTrack]
    else if (media.vttUrl != null)
      'activeTrackIds': [1],
    'media': {
      'contentId': media.url,
      'contentUrl': media.url,
      'contentType': media.mime,
      'streamType': 'BUFFERED',
      'metadata': {
        'metadataType': 1,
        'title': media.title,
        'subtitle': ?media.subtitle,
        if (media.image != null)
          'images': [
            {'url': media.image},
          ],
      },
      if (media.textTracks.isNotEmpty)
        'tracks': [
          for (final t in media.textTracks)
            {
              'trackId': t.id,
              'type': 'TEXT',
              'subtype': 'SUBTITLES',
              'trackContentId': t.url,
              'trackContentType': 'text/vtt',
              'name': t.name,
              'language': ?t.language,
            },
        ]
      else if (media.vttUrl != null)
        'tracks': [
          {
            'trackId': 1,
            'type': 'TEXT',
            'subtype': 'SUBTITLES',
            'trackContentId': media.vttUrl,
            'trackContentType': 'text/vtt',
            'name': 'Português',
            'language': 'pt-BR',
          },
        ],
      'textTrackStyle': {'backgroundColor': '#00000000', 'edgeType': 'DROP_SHADOW', 'fontScale': 1.1},
    },
  };

  @override
  Future<void> load(CastMedia media) async {
    await _connect();
    if (_transport == null) await _launch();
    final reply = await _request(
      _transport!,
      nsMedia,
      loadPayload(media, sessionId: _sessionId),
      timeout: const Duration(seconds: 25),
    );
    final type = reply['type'];
    if (type != 'MEDIA_STATUS') {
      throw CastException(
        type == 'LOAD_FAILED' ? 'A TV não conseguiu abrir este vídeo.' : 'A TV recusou o vídeo ($type).',
      );
    }
  }

  Future<void> _media(String type, [Map<String, dynamic> extra = const {}]) async {
    final session = _mediaSession;
    if (_transport == null || session == null) return;
    await _request(_transport!, nsMedia, {'type': type, 'mediaSessionId': session, ...extra});
  }

  @override
  Future<void> play() => _media('PLAY');

  @override
  Future<void> pause() => _media('PAUSE');

  @override
  Future<void> seek(Duration position) => _media('SEEK', {'currentTime': position.inMilliseconds / 1000});

  @override
  Future<void> replay(Duration amount) async {
    final to = _last.position - amount;
    await seek(to.isNegative ? Duration.zero : to);
  }

  @override
  Future<void> stop() async {
    try {
      await _media('STOP');
    } catch (_) {}
    if (_sessionId != null) {
      _send('receiver-0', nsReceiver, {'type': 'STOP', 'sessionId': _sessionId, 'requestId': _requestId++});
    }
  }

  @override
  Future<CastStatus> status() async {
    if (_transport != null && _sink != null) {
      try {
        await _request(_transport!, nsMedia, {'type': 'GET_STATUS'}, timeout: const Duration(seconds: 5));
      } catch (_) {}
    }
    return _last;
  }

  @override
  Future<void> close() async {
    _heartbeat?.cancel();
    if (_transport != null) _send(_transport!, nsConnection, {'type': 'CLOSE'});
    await _sub?.cancel();
    await _closeSocket?.call();
    _sink = null;
  }
}
