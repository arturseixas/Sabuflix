import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sabuflix/cast/chromecast.dart';
import 'package:sabuflix/cast/devices.dart';
import 'package:sabuflix/cast/dlna.dart';
import 'package:sabuflix/cast/receiver.dart';
import 'package:sabuflix/cast/relay.dart';
import 'package:sabuflix/cast/roku.dart';
import 'package:sabuflix/data/streams.dart';

const samsungXml = '''<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
 <device>
  <deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>
  <friendlyName>[TV] Samsung Sala</friendlyName>
  <manufacturer>Samsung Electronics</manufacturer>
  <modelName>UN55TU8000</modelName>
  <UDN>uuid:samsung-1</UDN>
  <serviceList>
   <service><serviceType>urn:schemas-upnp-org:service:RenderingControl:1</serviceType><controlURL>/upnp/control/RenderingControl1</controlURL></service>
   <service><serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType><controlURL>/upnp/control/AVTransport1</controlURL></service>
  </serviceList>
 </device>
</root>''';

const lgXml = '''<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
 <URLBase>http://192.168.0.20:1857/</URLBase>
 <device>
  <friendlyName>LG webOS TV</friendlyName><manufacturer>LG Electronics</manufacturer><UDN>uuid:lg-1</UDN>
  <serviceList><service><serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType><controlURL>AVTransport/control</controlURL></service></serviceList>
 </device>
</root>''';

const rokuXml = '''<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0"><device>
 <friendlyName>Roku do quarto</friendlyName><manufacturer>Roku</manufacturer><modelName>Roku Express</modelName><UDN>uuid:roku:ecp:X1</UDN>
</device></root>''';

StreamSource source(String url, {Map<String, String> headers = const {}, String desc = ''}) => StreamSource.fromJson(
  {
    'name': 'X 1080p',
    'description': desc,
    'url': url,
    'behaviorHints': {
      'proxyHeaders': {'request': headers},
    },
  },
  addonId: 'x',
  dubbed: false,
)!;

void main() {
  group('descoberta', () {
    test('lê resposta SSDP e descrições de Samsung, LG e Roku', () {
      final h = parseSsdp(
        'HTTP/1.1 200 OK\r\nCACHE-CONTROL: max-age=1800\r\nST: roku:ecp\r\nLocation: http://192.168.0.30:8060/\r\n\r\n',
      );
      expect(h['ST'], 'roku:ecp');
      expect(h['LOCATION'], 'http://192.168.0.30:8060/');

      final samsung = parseDescription(samsungXml, 'http://192.168.0.10:9197/dmr', roku: false)!;
      expect(samsung.kind, CastKind.dlna);
      expect(samsung.name, '[TV] Samsung Sala');
      expect(samsung.brand, 'Samsung');
      expect(samsung.avTransportUrl, 'http://192.168.0.10:9197/upnp/control/AVTransport1');
      expect(samsung.renderingControlUrl, 'http://192.168.0.10:9197/upnp/control/RenderingControl1');

      final lg = parseDescription(lgXml, 'http://192.168.0.20:1857/desc.xml', roku: false)!;
      expect(lg.brand, 'LG');
      expect(lg.avTransportUrl, 'http://192.168.0.20:1857/AVTransport/control');

      final roku = parseDescription(rokuXml, 'http://192.168.0.30:8060/', roku: true)!;
      expect(roku.kind, CastKind.roku);
      expect(roku.port, 8060);
      expect(roku.brand, 'Roku');

      // Renderizador sem AVTransport (só áudio, por ex.) não entra.
      expect(parseDescription(rokuXml, 'http://x/', roku: false), isNull);
      expect(parseTxt('id=abc\nfn=Google TV da sala\nmd=Chromecast'), {
        'id': 'abc',
        'fn': 'Google TV da sala',
        'md': 'Chromecast',
      });
    });
  });

  group('ponte no celular', () {
    late HttpServer upstream;
    late CastRelay relay;
    final bytes = List<int>.generate(1000, (i) => i % 256);
    final seenHeaders = <String, String?>{};

    setUp(() async {
      upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      upstream.listen((req) async {
        seenHeaders['referer'] = req.headers.value('referer');
        seenHeaders['range'] = req.headers.value('range');
        final res = req.response;
        if (req.headers.value('referer') != 'https://origem.test/') {
          res.statusCode = 403;
          await res.close();
          return;
        }
        final p = req.uri.path;
        if (p == '/assinado' || p == '/play/123') {
          // Como um link assinado do R2: só GET; e o servidor não diz o tipo.
          if (req.method == 'HEAD') {
            res.statusCode = 403;
          } else {
            final m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(req.headers.value('range') ?? 'bytes=0-999')!;
            final a = int.parse(m[1]!), b = int.parse(m[2]!);
            res.statusCode = 206;
            res.headers.contentType = ContentType.binary;
            res.headers.set('content-range', 'bytes $a-$b/${bytes.length}');
            res.add(bytes.sublist(a, b + 1));
          }
          await res.close();
          return;
        }
        if (p == '/master.m3u8') {
          res.headers.contentType = ContentType.parse('application/vnd.apple.mpegurl');
          res.write('#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=3000000\nhd/index.m3u8\n');
        } else if (p == '/hd/index.m3u8') {
          res.write(
            '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="key.bin"\n#EXTINF:6.0,\nseg0.ts\n#EXTINF:6.0,\nhttps://cdn.test/abs/seg1.ts\n#EXT-X-ENDLIST\n',
          );
        } else if (p == '/hd/seg0.ts') {
          res.add([1, 2, 3]);
        } else {
          final range = req.headers.value('range');
          if (range != null) {
            final m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(range)!;
            final a = int.parse(m[1]!), b = int.parse(m[2]!);
            res.statusCode = 206;
            res.headers.set('content-range', 'bytes $a-$b/${bytes.length}');
            res.headers.contentLength = b - a + 1;
            res.add(bytes.sublist(a, b + 1));
          } else {
            res.headers.contentLength = bytes.length;
            res.add(bytes);
          }
        }
        await res.close();
      });
      relay = CastRelay(bindAddress: InternetAddress.loopbackIPv4);
    });

    tearDown(() async {
      await relay.stop();
      await upstream.close(force: true);
    });

    String up(String path) => 'http://127.0.0.1:${upstream.port}$path';

    test('repassa o vídeo com os cabeçalhos da fonte e o Range da TV', () async {
      final s = source(up('/filme.mkv'), headers: {'Referer': 'https://origem.test/'});
      final url = await relay.mediaUrl(s, tvHost: '127.0.0.1', captionUrl: 'http://127.0.0.1/s/x.srt');
      expect(url, endsWith('/video.mkv'));
      final res = await http.get(Uri.parse(url), headers: {'Range': 'bytes=10-19'});
      expect(res.statusCode, 206);
      expect(res.bodyBytes, bytes.sublist(10, 20));
      expect(res.headers['content-range'], 'bytes 10-19/1000');
      expect(res.headers['content-type'], 'video/x-matroska');
      expect(res.headers['contentfeatures.dlna.org'], contains('DLNA.ORG_OP=01'));
      expect(res.headers['captioninfo.sec'], 'http://127.0.0.1/s/x.srt');
      expect(res.headers['access-control-allow-origin'], '*');
      expect(seenHeaders['referer'], 'https://origem.test/');
    });

    test('TV pergunta com HEAD: a ponte pergunta à fonte com GET de 1 byte (link assinado só aceita GET)', () async {
      final s = source(up('/assinado'), headers: {'Referer': 'https://origem.test/'}, desc: 'Filme.1080p.mkv');
      final url = await relay.mediaUrl(s, tvHost: '127.0.0.1');
      final head = await http.head(Uri.parse(url));
      expect(head.statusCode, 200);
      expect(head.headers['content-length'], '1000');
      expect(head.headers['content-type'], 'video/x-matroska');
      expect(head.headers['accept-ranges'], 'bytes');
      expect(seenHeaders['range'], 'bytes=0-0');
      // E o GET normal continua igual.
      final get = await http.get(Uri.parse(url), headers: {'Range': 'bytes=5-9'});
      expect(get.statusCode, 206);
      expect(get.bodyBytes, bytes.sublist(5, 10));
    });

    test('sem extensão e sem tipo na fonte: usa o que se sabe (MP4), não "MKV" por padrão', () async {
      final s = source(up('/play/123'), headers: {'Referer': 'https://origem.test/'}, desc: '1080p • MP4 • x264');
      final url = await relay.mediaUrl(s, tvHost: '127.0.0.1');
      expect(url, endsWith('/video.mp4'));
      final res = await http.get(Uri.parse(url), headers: {'Range': 'bytes=0-9'});
      expect(res.headers['content-type'], 'video/mp4');
    });

    test('HLS: reescreve a playlist e os pedaços passam pela ponte', () async {
      final s = source(up('/master.m3u8'), headers: {'Referer': 'https://origem.test/'});
      final url = await relay.mediaUrl(s, tvHost: '127.0.0.1');
      expect(url, endsWith('/index.m3u8'));
      final master = await http.get(Uri.parse(url));
      expect(master.statusCode, 200);
      final variant = master.body.split('\n').firstWhere((l) => l.startsWith('http'));
      expect(variant, contains('/p?u='));
      final media = await http.get(Uri.parse(variant));
      expect(media.body, contains('URI="http://127.0.0.1:'));
      final seg = media.body.split('\n').firstWhere((l) => l.contains('seg0.ts'));
      expect(seg, contains('/seg?u='));
      expect(media.body, contains(Uri.encodeComponent('https://cdn.test/abs/seg1.ts')));
      final segRes = await http.get(Uri.parse(seg));
      expect(segRes.bodyBytes, [1, 2, 3]);
    });

    test('legenda em VTT (Google Cast) e SRT (DLNA)', () async {
      const vtt =
          'WEBVTT\n\n00:00:01.500 --> 00:00:03.000 align:start\nOlá.\n\n01:02:03.000 --> 01:02:04.250\nTchau.\n';
      final (vttUrl, srtUrl) = await relay.subtitleUrls(vtt, tvHost: '127.0.0.1');
      final a = await http.get(Uri.parse(vttUrl));
      expect(a.body, vtt);
      expect(a.headers['content-type'], startsWith('text/vtt'));
      expect(a.headers['access-control-allow-origin'], '*');
      final b = await http.get(Uri.parse(srtUrl));
      expect(b.body, '1\n00:00:01,500 --> 00:00:03,000\nOlá.\n\n2\n01:02:03,000 --> 01:02:04,250\nTchau.\n');
    });

    test('token desconhecido não abre nada', () async {
      await relay.mediaUrl(source(up('/x.mkv')), tvHost: '127.0.0.1');
      final url = (await relay.mediaUrl(
        source(up('/x.mkv')),
        tvHost: '127.0.0.1',
      )).replaceAll(RegExp(r'/v/\w+/'), '/v/naoexiste/');
      expect((await http.get(Uri.parse(url))).statusCode, 404);
    });
  });

  group('Roku', () {
    test('manda o vídeo para o Play on Roku e lê o estado', () async {
      final calls = <Uri>[];
      var state = 'play';
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        calls.add(req.uri);
        if (req.uri.path == '/query/media-player') {
          req.response.write(
            '<?xml version="1.0"?><player error="false" state="$state"><position>61000 ms</position><duration>7200000 ms</duration></player>',
          );
        }
        await req.response.close();
      });
      addTearDown(() => server.close(force: true));
      final roku = RokuReceiver(
        CastDevice(id: 'r', name: 'Roku', kind: CastKind.roku, host: '127.0.0.1', port: server.port),
      );
      await roku.load(
        const CastMedia(url: 'http://192.168.0.5:4000/v/a/video.mkv', container: 'mkv', title: 'Stalker'),
      );
      final load = calls.first;
      expect(load.path, '/input/15985');
      expect(load.queryParameters['t'], 'v');
      expect(load.queryParameters['u'], 'http://192.168.0.5:4000/v/a/video.mkv');
      expect(load.queryParameters['videoFormat'], 'mkv');
      expect(load.queryParameters['videoName'], 'Stalker');

      final s = await roku.status();
      expect(s.state, CastState.playing);
      expect(s.position, const Duration(seconds: 61));
      expect(s.duration, const Duration(hours: 2));

      await roku.pause(); // tocando → aperta Play (alterna)
      expect(calls.last.path, '/keypress/Play');
      state = 'pause';
      calls.clear();
      await roku.pause(); // já pausado → não aperta
      expect(calls.where((u) => u.path.startsWith('/keypress')), isEmpty);
      await roku.replay(const Duration(seconds: 10));
      expect(calls.last.path, '/keypress/InstantReplay');
    });

    test('Roku com controle bloqueado explica o que fazer', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        req.response.statusCode = 403;
        await req.response.close();
      });
      addTearDown(() => server.close(force: true));
      final roku = RokuReceiver(
        CastDevice(id: 'r', name: 'Roku', kind: CastKind.roku, host: '127.0.0.1', port: server.port),
      );
      expect(
        () => roku.load(const CastMedia(url: 'http://x/v.mp4', container: 'mp4', title: 'X')),
        throwsA(isA<CastException>().having((e) => e.message, 'message', contains('Controle por aplicativos móveis'))),
      );
    });

    test('estados do Roku', () {
      expect(parseRokuStatus('<player error="true" state="play"/>').state, CastState.error);
      expect(parseRokuStatus('<player error="false" state="buffer"/>').state, CastState.loading);
      expect(parseRokuStatus('<player error="false" state="finished"/>').state, CastState.ended);
      expect(parseRokuStatus('lixo').state, CastState.idle);
    });
  });

  group('DLNA (Samsung/LG)', () {
    test('para, manda o vídeo com legenda, toca e lê o estado', () async {
      final actions = <String>[];
      final bodies = <String, String>{};
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final action = (req.headers.value('soapaction') ?? '').split('#').last.replaceAll('"', '');
        actions.add(action);
        bodies[action] = await utf8.decoder.bind(req).join();
        final out = switch (action) {
          'GetTransportInfo' =>
            '<CurrentTransportState>PLAYING</CurrentTransportState><CurrentTransportStatus>OK</CurrentTransportStatus>',
          'GetPositionInfo' => '<RelTime>0:01:05</RelTime><TrackDuration>1:58:00</TrackDuration>',
          _ => '',
        };
        req.response.write(
          '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body><u:${action}Response>$out</u:${action}Response></s:Body></s:Envelope>',
        );
        await req.response.close();
      });
      addTearDown(() => server.close(force: true));
      final tv = DlnaReceiver(
        CastDevice(
          id: 'd',
          name: 'Samsung',
          kind: CastKind.dlna,
          host: '127.0.0.1',
          port: server.port,
          avTransportUrl: 'http://127.0.0.1:${server.port}/av',
        ),
      );
      await tv.load(
        const CastMedia(
          url: 'http://192.168.0.5:4000/v/a/video.mkv',
          container: 'mkv',
          title: 'Breaking Bad',
          subtitle: 'T1:E1',
          srtUrl: 'http://192.168.0.5:4000/s/b.srt',
        ),
      );
      expect(actions.take(3), ['Stop', 'SetAVTransportURI', 'Play']);
      final set = bodies['SetAVTransportURI']!;
      expect(set, contains('<CurrentURI>http://192.168.0.5:4000/v/a/video.mkv</CurrentURI>'));
      // DIDL vai escapado dentro do SOAP.
      expect(set, contains('http-get:*:video/x-matroska:DLNA.ORG_OP=01'));
      expect(set, contains('sec:CaptionInfoEx sec:type=&quot;srt&quot;'));
      expect(set, contains('Breaking Bad · T1:E1'));

      final s = await tv.status();
      expect(s.state, CastState.playing);
      expect(s.position, const Duration(minutes: 1, seconds: 5));
      expect(s.duration, const Duration(hours: 1, minutes: 58));

      await tv.seek(const Duration(hours: 1, minutes: 2, seconds: 3));
      expect(bodies['Seek'], contains('<Target>1:02:03</Target>'));
    });

    test('pergunta à TV os formatos e usa o nome que ela usa', () async {
      // Lista no estilo LG webOS: MKV como video/x-mkv.
      const lgSink =
          'http-get:*:video/mp4:DLNA.ORG_PN=AVC_MP4_MP_HD_AAC;DLNA.ORG_OP=01,http-get:*:video/x-mkv:*,'
          'http-get:*:video/mpeg:*,http-get:*:audio/mpeg:*,http-get:*:image/jpeg:*';
      expect(parseSinkMimes(lgSink), containsAll(['video/mp4', 'video/x-mkv', 'video/mpeg']));
      expect(pickMime('mkv', parseSinkMimes(lgSink)), 'video/x-mkv');
      expect(pickMime('mp4', parseSinkMimes(lgSink)), 'video/mp4');
      // TV que não toca MKV: null (o app pula para outra versão).
      expect(pickMime('mkv', {'video/mp4', 'video/mpeg'}), isNull);
      // TV que não disse nada: o nome comum.
      expect(pickMime('mkv', const {}), 'video/x-matroska');

      var calls = 0;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        calls++;
        expect(req.headers.value('soapaction'), contains('ConnectionManager:1#GetProtocolInfo'));
        req.response.write(
          '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body>'
          '<u:GetProtocolInfoResponse><Source></Source><Sink>$lgSink</Sink></u:GetProtocolInfoResponse>'
          '</s:Body></s:Envelope>',
        );
        await req.response.close();
      });
      addTearDown(() => server.close(force: true));
      final lg = DlnaReceiver(
        CastDevice(
          id: 'lg',
          name: 'LG',
          kind: CastKind.dlna,
          host: '127.0.0.1',
          port: server.port,
          avTransportUrl: 'http://127.0.0.1:${server.port}/av',
          connectionManagerUrl: 'http://127.0.0.1:${server.port}/cm',
        ),
      );
      expect(await lg.mimeFor('mkv'), 'video/x-mkv');
      expect(await lg.mimeFor('mp4'), 'video/mp4');
      expect(calls, 1); // pergunta uma vez só
      expect(
        didl(const CastMedia(url: 'http://x/v', container: 'mkv', title: 'T', mimeOverride: 'video/x-mkv')),
        contains('http-get:*:video/x-mkv:'),
      );
    });

    test('ponte usa o nome que a TV aceita', () async {
      final relay = CastRelay(bindAddress: InternetAddress.loopbackIPv4);
      addTearDown(relay.stop);
      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      upstream.listen((req) async {
        req.response.headers.contentType = ContentType.parse('video/x-matroska');
        req.response.add([1, 2, 3]);
        await req.response.close();
      });
      addTearDown(() => upstream.close(force: true));
      final url = await relay.mediaUrl(
        source('http://127.0.0.1:${upstream.port}/f.mkv'),
        tvHost: '127.0.0.1',
        mime: 'video/x-mkv',
      );
      expect((await http.get(Uri.parse(url))).headers['content-type'], 'video/x-mkv');
    });

    test('tempo DLNA', () {
      expect(formatDlnaTime(const Duration(seconds: 59)), '0:00:59');
      expect(parseDlnaTime('1:02:03.500'), const Duration(hours: 1, minutes: 2, seconds: 3, milliseconds: 500));
      expect(parseDlnaTime('NOT_IMPLEMENTED'), isNull);
    });
  });

  group('Google Cast', () {
    test('mensagem protobuf vai e volta, mesmo chegando em pedaços', () async {
      const m = CastMessage(source: 'a', destination: 'b', namespace: 'urn:x', payload: '{"type":"PING","ç":"ã"}');
      final bytes = m.encode();
      final chunks = Stream<List<int>>.fromIterable([
        bytes.sublist(0, 3),
        bytes.sublist(3, 10),
        bytes.sublist(10),
        m.encode(),
      ]);
      final out = await chunks.transform(CastFramer()).toList();
      expect(out, hasLength(2));
      expect(out.first.payload, m.payload);
      expect(out.first.namespace, 'urn:x');
      expect(out.first.json['type'], 'PING');
    });

    test('abre o player do Google na TV, carrega com legenda e controla', () async {
      final toTv = StreamController<List<int>>();
      final fromTv = StreamController<List<int>>();
      final received = <Map<String, dynamic>>[];
      void reply(CastMessage to, Map<String, dynamic> payload) => fromTv.add(
        CastMessage(
          source: to.destination,
          destination: to.source,
          namespace: to.namespace,
          payload: jsonEncode(payload),
        ).encode(),
      );
      toTv.stream.transform(CastFramer()).listen((m) {
        final j = m.json;
        received.add({...j, '_ns': m.namespace, '_to': m.destination});
        final id = j['requestId'];
        switch (j['type']) {
          case 'LAUNCH':
            reply(m, {
              'type': 'RECEIVER_STATUS',
              'requestId': id,
              'status': {
                'applications': [
                  {'appId': 'CC1AD845', 'transportId': 'web-5', 'sessionId': 'sess-1'},
                ],
              },
            });
          case 'LOAD':
          case 'GET_STATUS':
          case 'PAUSE':
            reply(m, {
              'type': 'MEDIA_STATUS',
              'requestId': id,
              'status': [
                {
                  'mediaSessionId': 7,
                  'playerState': j['type'] == 'PAUSE' ? 'PAUSED' : 'PLAYING',
                  'currentTime': 125.5,
                  'media': {'duration': 7000.0},
                },
              ],
            });
        }
      });
      final cast = ChromecastReceiver(
        const CastDevice(id: 'c', name: 'Google TV', kind: CastKind.chromecast, host: 'x', port: 8009),
        connector: () async => (fromTv.stream, toTv.sink, () async {}),
      );
      await cast.load(
        const CastMedia(
          url: 'http://192.168.0.5:4000/h/a/index.m3u8',
          container: 'm3u8',
          title: 'Stalker',
          vttUrl: 'http://192.168.0.5:4000/s/b.vtt',
          start: Duration(minutes: 10),
        ),
      );
      final load = received.firstWhere((j) => j['type'] == 'LOAD');
      expect(load['_to'], 'web-5');
      expect(load['media']['contentType'], 'application/x-mpegurl');
      expect(load['media']['tracks'][0]['trackContentId'], 'http://192.168.0.5:4000/s/b.vtt');
      expect(load['activeTrackIds'], [1]);
      expect(load['currentTime'], 600);
      expect(received.where((j) => j['type'] == 'CONNECT').map((j) => j['_to']), containsAll(['receiver-0', 'web-5']));

      final s = await cast.status();
      expect(s.state, CastState.playing);
      expect(s.position, const Duration(milliseconds: 125500));
      expect(s.duration, const Duration(seconds: 7000));

      await cast.pause();
      expect(received.last['type'], 'PAUSE');
      expect(received.last['mediaSessionId'], 7);
      await cast.close();
    });

    test('várias legendas na carga, troca de legenda e de áudio na hora', () async {
      final payload = ChromecastReceiver.loadPayload(
        const CastMedia(
          url: 'http://x/v.mp4',
          container: 'mp4',
          title: 'T',
          textTracks: [
            CastTrack(id: 1, name: 'Português (Brasil)', language: 'pt-BR', url: 'http://x/1.vtt'),
            CastTrack(id: 2, name: 'English', language: 'en', url: 'http://x/2.vtt'),
          ],
          activeTextTrack: 2,
        ),
      );
      expect((payload['media'] as Map)['tracks'], hasLength(2));
      expect(payload['activeTrackIds'], [2]);

      final toTv = StreamController<List<int>>();
      final fromTv = StreamController<List<int>>();
      final sent = <Map<String, dynamic>>[];
      toTv.stream.transform(CastFramer()).listen((m) {
        final j = m.json;
        sent.add(j);
        Map<String, dynamic>? reply;
        if (j['type'] == 'LAUNCH') {
          reply = {
            'type': 'RECEIVER_STATUS',
            'requestId': j['requestId'],
            'status': {
              'applications': [
                {'appId': 'CC1AD845', 'transportId': 't', 'sessionId': 's'},
              ],
            },
          };
        } else if (j['type'] == 'LOAD' || j['type'] == 'EDIT_TRACKS_INFO') {
          reply = {
            'type': 'MEDIA_STATUS',
            'requestId': j['requestId'],
            'status': [
              {
                'mediaSessionId': 3,
                'playerState': 'PLAYING',
                'activeTrackIds': j['activeTrackIds'] ?? [1, 10],
                'media': {
                  'tracks': [
                    {'trackId': 1, 'type': 'TEXT'},
                    {'trackId': 10, 'type': 'AUDIO', 'name': 'English', 'language': 'en'},
                    {'trackId': 11, 'type': 'AUDIO', 'name': 'Português', 'language': 'pt'},
                  ],
                },
              },
            ],
          };
        }
        if (reply != null) {
          fromTv.add(
            CastMessage(
              source: m.destination,
              destination: m.source,
              namespace: m.namespace,
              payload: jsonEncode(reply),
            ).encode(),
          );
        }
      });
      final cast = ChromecastReceiver(
        const CastDevice(id: 'c', name: 'TV', kind: CastKind.chromecast, host: 'x', port: 8009),
        connector: () async => (fromTv.stream, toTv.sink, () async {}),
      );
      await cast.load(const CastMedia(url: 'http://x/v.m3u8', container: 'm3u8', title: 'T'));
      expect(cast.audioTracks.map((a) => a.name), ['English', 'Português']);
      expect(cast.activeAudioTrack, 10);
      await cast.setAudioTrack(11);
      expect(sent.last['type'], 'EDIT_TRACKS_INFO');
      expect(sent.last['activeTrackIds'], [11, 1]); // mantém a legenda ligada
      expect(cast.activeAudioTrack, 11);
      await cast.setTextTrack(null);
      expect(sent.last['activeTrackIds'], [11]);
      await cast.close();
    });

    test('TV que não abre o vídeo vira erro claro', () async {
      final toTv = StreamController<List<int>>();
      final fromTv = StreamController<List<int>>();
      toTv.stream.transform(CastFramer()).listen((m) {
        final j = m.json;
        final payload = switch (j['type']) {
          'LAUNCH' => {
            'type': 'RECEIVER_STATUS',
            'requestId': j['requestId'],
            'status': {
              'applications': [
                {'appId': 'CC1AD845', 'transportId': 't', 'sessionId': 's'},
              ],
            },
          },
          'LOAD' => {'type': 'LOAD_FAILED', 'requestId': j['requestId']},
          _ => null,
        };
        if (payload != null) {
          fromTv.add(
            CastMessage(
              source: m.destination,
              destination: m.source,
              namespace: m.namespace,
              payload: jsonEncode(payload),
            ).encode(),
          );
        }
      });
      final cast = ChromecastReceiver(
        const CastDevice(id: 'c', name: 'TV', kind: CastKind.chromecast, host: 'x', port: 8009),
        connector: () async => (fromTv.stream, toTv.sink, () async {}),
      );
      expect(
        () => cast.load(const CastMedia(url: 'http://x/v.mkv', container: 'mkv', title: 'X')),
        throwsA(isA<CastException>()),
      );
    });
  });

  test('tipo de arquivo para a TV', () {
    expect(containerOf(source('https://a.test/x.mkv')), 'mkv');
    expect(containerOf(source('https://a.test/x.mp4')), 'mp4');
    expect(containerOf(source('https://a.test/play/123', desc: '1080p • MP4 • x264')), 'mp4');
    expect(containerOf(source('https://a.test/play/123', desc: '1080p • HLS')), 'm3u8');
    expect(Uint8List(0), isEmpty);
  });
}
