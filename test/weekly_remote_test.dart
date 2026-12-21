import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sabuflix/data/models.dart';
import 'package:sabuflix/data/phone_remote.dart';
import 'package:sabuflix/data/weekly.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Seleção por semana, sem repetições ou títulos bloqueados', () async {
    SharedPreferences.setMockInitialValues({});
    final pool = List.generate(10, (i) => MetaPreview(id: 'tt$i', type: 'movie', name: 'Filme $i'));
    final day = DateTime(2026, 12, 21);
    final picks = await weeklyPicks([...pool, ...pool], {'tt0', 'tt1'}, 'a', day);
    expect(picks.map((m) => m.id).toSet(), hasLength(7));
    expect(picks.any((m) => m.id == 'tt0' || m.id == 'tt1'), isFalse);
    expect(await weeklyPicks([], {}, 'a', day.add(const Duration(days: 6))), picks);
    expect(await weeklyPicks([], {}, 'b', day), isEmpty);
    expect(await weeklyPicks([], {}, 'a', day.add(const Duration(days: 7))), isEmpty);
  });

  test('Controle aceita somente comandos autorizados da sessão', () async {
    final commands = <String>[];
    final remote = await PhoneRemote.bind(InternetAddress.loopbackIPv4, (action) async {
      commands.add(action);
    });
    addTearDown(remote.close);
    remote.snapshot = () => {'title': 'Teste'};
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final uri = Uri.parse(remote.url);
    Future<int> send(String action, String token) async {
      final req = await client.postUrl(uri.resolve('/$action'));
      req.headers.set('origin', uri.origin);
      req.headers.set('authorization', 'Bearer $token');
      final response = await req.close();
      await response.drain<void>();
      return response.statusCode;
    }
    expect(await send('toggle', 'invalid'), 403);
    expect(await send('invalid', uri.fragment), 403);
    expect(await send('toggle', uri.fragment), 204);
    expect(await send('state', 'invalid'), 403);
    expect(await send('state', uri.fragment), 200);
    expect(await send('seek/25', uri.fragment), 204);
    expect(await send('volume/60', uri.fragment), 204);
    expect(await send('seek/invalid', uri.fragment), 403);
    expect(commands, ['toggle', 'seek/25', 'volume/60']);
  });
}
