import 'dart:convert';
import 'dart:io';
import 'dart:math';

class PhoneRemote {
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
        res.headers.set('Content-Security-Policy', "frame-ancestors 'none'; default-src 'self'; style-src 'unsafe-inline'; script-src 'unsafe-inline'");
        final action = req.uri.path.substring(1);
        if (req.method == 'GET' && req.uri.path == '/') {
          res.headers.contentType = ContentType.html;
          res.write(_page);
        } else if (!remote._closed && req.method == 'POST' &&
            req.headers['origin']?.single == origin &&
            req.headers['authorization']?.single == 'Bearer $token' &&
            const {'toggle', 'back', 'next', 'down', 'up'}.contains(action)) {
          await command(action);
          res.statusCode = 204;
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

const _page = '''
<!doctype html><html lang="pt-BR"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Sabuflix • Controle</title>
<style>
body{background:#101014;color:#fff;font:17px system-ui;margin:12vh auto;text-align:center;max-width:420px}
h1{letter-spacing:-1px}button{background:#26262e;color:white;border:none;border-radius:22px;font:inherit;width:43%;padding:26px 0;margin:6px}
button:first-of-type{background:#fff;color:#111;width:90%;font-weight:bold}
button:active{opacity:.65}p{color:#ccc}
</style><h1>Sabuflix</h1><p>Controle remoto</p>
<button id="toggle">▶  Reproduzir / Pausar</button>
<button id="back">−10 s</button><button id="next">+10 s</button>
<button id="down">Volume −</button><button id="up">Volume +</button>
<p role="status"></p>
<script>
for(const b of document.querySelectorAll('button')) b.onclick=async()=>{
 const status=document.querySelector('[role=status]');
 try{
 const r=await fetch('/'+b.id,{method:'POST',headers:{Authorization:'Bearer '+location.hash.slice(1)}});
 status.textContent=r.ok?'Comando enviado':'Leia o QR Code novamente';
 }catch{status.textContent='Confira o Wi-Fi e o player'}
}
</script></html>
''';
