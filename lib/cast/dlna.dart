import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import 'devices.dart';
import 'receiver.dart';

/// Samsung, LG e outras TVs com DLNA (UPnP AVTransport).
class DlnaReceiver extends CastReceiver {
  DlnaReceiver(this.device, {http.Client? client}) : _client = client ?? http.Client();

  @override
  final CastDevice device;
  final http.Client _client;

  static const _av = 'urn:schemas-upnp-org:service:AVTransport:1';

  @override
  bool get canSeek => true;

  @override
  bool get canSubtitle => true;

  Future<XmlDocument> _soap(String action, Map<String, String> args) async {
    final url = device.avTransportUrl;
    if (url == null) throw CastException('Esta TV não aceita vídeo por DLNA.');
    final body = soapEnvelope(action, args);
    final res = await _client
        .post(
          Uri.parse(url),
          headers: {'Content-Type': 'text/xml; charset="utf-8"', 'SOAPACTION': '"$_av#$action"'},
          body: body,
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw CastException('A TV recusou "$action" (${res.statusCode}).');
    }
    return XmlDocument.parse(res.body);
  }

  @override
  Future<void> load(CastMedia media) async {
    try {
      await _soap('Stop', {'InstanceID': '0'}); // algumas TVs não trocam de vídeo tocando
    } catch (_) {}
    await _soap('SetAVTransportURI', {'InstanceID': '0', 'CurrentURI': media.url, 'CurrentURIMetaData': didl(media)});
    await _soap('Play', {'InstanceID': '0', 'Speed': '1'});
    if (media.start > const Duration(seconds: 5)) unawaited(_seekWhenPlaying(media.start));
  }

  /// TVs só aceitam avançar depois que o vídeo começou.
  Future<void> _seekWhenPlaying(Duration to) async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 750));
      try {
        if ((await status()).state == CastState.playing) {
          await seek(to);
          return;
        }
      } catch (_) {}
    }
  }

  @override
  Future<void> play() => _soap('Play', {'InstanceID': '0', 'Speed': '1'});

  @override
  Future<void> pause() => _soap('Pause', {'InstanceID': '0'});

  @override
  Future<void> seek(Duration position) =>
      _soap('Seek', {'InstanceID': '0', 'Unit': 'REL_TIME', 'Target': formatDlnaTime(position)});

  @override
  Future<void> replay(Duration amount) async {
    final s = await status();
    final to = s.position - amount;
    await seek(to.isNegative ? Duration.zero : to);
  }

  @override
  Future<void> stop() => _soap('Stop', {'InstanceID': '0'});

  @override
  Future<CastStatus> status() async {
    final info = await _soap('GetTransportInfo', {'InstanceID': '0'});
    final pos = await _soap('GetPositionInfo', {'InstanceID': '0'});
    String? value(XmlDocument d, String name) => d.findAllElements(name).firstOrNull?.innerText.trim();
    final state = switch (value(info, 'CurrentTransportState')) {
      'PLAYING' => CastState.playing,
      'PAUSED_PLAYBACK' || 'PAUSED_RECORDING' => CastState.paused,
      'TRANSITIONING' => CastState.loading,
      'STOPPED' => CastState.idle,
      _ => CastState.idle,
    };
    final errorStatus = value(info, 'CurrentTransportStatus');
    return CastStatus(
      errorStatus == 'ERROR_OCCURRED' ? CastState.error : state,
      position: parseDlnaTime(value(pos, 'RelTime')) ?? Duration.zero,
      duration: parseDlnaTime(value(pos, 'TrackDuration')),
    );
  }

  @override
  Future<void> close() async {}
}

String _escape(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

String soapEnvelope(String action, Map<String, String> args) {
  final params = args.entries.map((e) => '<${e.key}>${_escape(e.value)}</${e.key}>').join();
  return '<?xml version="1.0" encoding="utf-8"?>'
      '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
      '<s:Body><u:$action xmlns:u="urn:schemas-upnp-org:service:AVTransport:1">$params</u:$action></s:Body>'
      '</s:Envelope>';
}

/// Metadados DIDL-Lite do vídeo, com a legenda nos formatos que Samsung e LG leem.
String didl(CastMedia media) {
  final flags = 'DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000';
  final srt = media.srtUrl;
  final subtitleAttrs = srt == null ? '' : ' pv:subtitleFileUri="${_escape(srt)}" pv:subtitleFileType="srt"';
  final title = media.subtitle == null ? media.title : '${media.title} · ${media.subtitle}';
  return '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" '
      'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/" '
      'xmlns:sec="http://www.sec.co.kr/" xmlns:pv="http://www.pv.com/pvns/">'
      '<item id="0" parentID="-1" restricted="1">'
      '<dc:title>${_escape(title)}</dc:title>'
      '<upnp:class>object.item.videoItem.movie</upnp:class>'
      '${media.image == null ? '' : '<upnp:albumArtURI>${_escape(media.image!)}</upnp:albumArtURI>'}'
      '<res protocolInfo="http-get:*:${media.mime}:$flags"$subtitleAttrs>${_escape(media.url)}</res>'
      '${srt == null ? '' : '<res protocolInfo="http-get:*:text/srt:*">${_escape(srt)}</res>'
                '<sec:CaptionInfoEx sec:type="srt">${_escape(srt)}</sec:CaptionInfoEx>'
                '<sec:CaptionInfo sec:type="srt">${_escape(srt)}</sec:CaptionInfo>'}'
      '</item></DIDL-Lite>';
}

String formatDlnaTime(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

Duration? parseDlnaTime(String? t) {
  if (t == null || t.isEmpty || t == 'NOT_IMPLEMENTED') return null;
  final parts = t.split(':');
  if (parts.length != 3) return null;
  final secs = double.tryParse(parts[2]) ?? 0;
  return Duration(
    hours: int.tryParse(parts[0]) ?? 0,
    minutes: int.tryParse(parts[1]) ?? 0,
    milliseconds: (secs * 1000).round(),
  );
}
