import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart' show rootBundle;

import 'remote_page.dart';

class PhoneRemote {
  Map<String, Object> Function()? snapshot;
  static final _slider = RegExp(r'^(seek|volume)/([0-9]{1,8})$');
  PhoneRemote._(this._server, this.url);
  final HttpServer _server;
  final String url;
  bool _closed = false;

  void close() {
    _closed = true;
    _server.close(force: true);
  }

  static bool _private(InternetAddress address) {
    final b = address.rawAddress;
    return b[0] == 10 || (b[0] == 192 && b[1] == 168) ||
        (b[0] == 172 && b[1] >= 16 && b[1] <= 31);
  }

  static Future<PhoneRemote> start(Future<void> Function(String) command) async {
    final nets = await NetworkInterface.list(type: InternetAddressType.IPv4);
    final addresses = nets.expand((n) => n.addresses).where(_private).toList()
      ..sort((a,b) => b.rawAddress.first.compareTo(a.rawAddress.first));
    if (addresses.isEmpty) throw const SocketException('Sem rede local');
    return bind(addresses.first, command);
  }

  static Future<PhoneRemote> bind(InternetAddress address, Future<void> Function(String) command) async {
    final rng = Random.secure();
    final token = base64Url.encode(List.generate(24, (_) => rng.nextInt(256)));
    final server = await HttpServer.bind(address, 0);
    final origin = 'http://${address.address}:${server.port}';
    final remote = PhoneRemote._(server, '$origin/#$token');
    server.listen((req) async {
      final res = req.response;
      try {
        res.headers.set('Cache-Control', 'no-store');
        res.headers.set('Content-Security-Policy', "frame-ancestors 'none'; default-src 'self'; img-src https:; style-src 'unsafe-inline'; script-src 'unsafe-inline'");
        final action = req.uri.path.substring(1);
        if (req.method == 'GET' && req.uri.path == '/') {
          res.headers.contentType = ContentType.html;
          res.write(remotePage);
        } else if (req.method == 'GET' && const {
          'Montserrat-300.ttf', 'Montserrat-500.ttf', 'Montserrat-600.ttf',
        }.contains(action)) {
          final data = await rootBundle.load('assets/fonts/$action');
          res.headers.contentType = ContentType('font', 'ttf');
          res.headers.set('Cache-Control', 'private, max-age=86400');
          res.add(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
        } else if (!remote._closed && req.method == 'POST' &&
            req.headers['origin']?.single == origin &&
            req.headers['authorization']?.single == 'Bearer $token') {
          if (action == 'state' && remote.snapshot != null) {
            res.headers.contentType = ContentType.json;
            res.write(jsonEncode(remote.snapshot!()));
          } else if (const {'toggle', 'back', 'next', 'down', 'up'}.contains(action) ||
              _slider.hasMatch(action)) {
            await command(action);
            res.statusCode = 204;
          } else {
            res.statusCode = 403;
          }
        } else {
          res.statusCode = 403;
        }
      } catch (_) {
        res.statusCode = 400;
      } finally {
        try { await res.close(); } catch (_) {}
      }
    }, onError: (_) => remote.close());
    return remote;
  }
}
