import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sabuflix/data/updates.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> release(int build, {String body = '', bool apk = true}) => {
  'tag_name': 'build-$build',
  'body': body,
  'assets': [
    if (apk)
      {
        'name': 'sabuflix.apk',
        'size': 79045698,
        'browser_download_url': 'https://github.com/arturseixas/sabuflix/releases/download/build-$build/sabuflix.apk',
      },
    {'name': 'sabuflix.apk.sha256', 'size': 79, 'browser_download_url': 'https://x.test/sha'},
  ],
};

Updater updater(int current, Map<String, dynamic> latest, {List<Uri>? calls}) => Updater(
  currentBuild: current,
  client: MockClient((req) async {
    calls?.add(req.url);
    return http.Response(jsonEncode(latest), 200, headers: {'content-type': 'application/json; charset=utf-8'});
  }),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('acha versão nova e ignora a mesma ou antiga', () async {
    final calls = <Uri>[];
    final u = updater(7, release(8), calls: calls);
    final found = await u.check();
    expect(found!.build, 8);
    expect(found.apkUrl, endsWith('/build-8/sabuflix.apk'));
    expect(found.sizeBytes, 79045698);
    expect(calls.single.toString(), 'https://api.github.com/repos/arturseixas/sabuflix/releases/latest');

    expect(await updater(8, release(8)).check(), isNull);
    expect(await updater(9, release(8)).check(), isNull);
  });

  test('build de desenvolvimento (sem número) nunca procura', () async {
    final calls = <Uri>[];
    final u = updater(0, release(99), calls: calls);
    expect(u.enabled, isFalse);
    expect(await u.check(force: true), isNull);
    expect(calls, isEmpty);
  });

  test('release sem APK ou com tag estranha não vira atualização', () {
    expect(AppUpdate.fromRelease(release(9, apk: false)), isNull);
    expect(AppUpdate.fromRelease({...release(9), 'tag_name': 'v1.0'}), isNull);
    expect(AppUpdate.fromRelease('lixo'), isNull);
  });

  test('consulta no máximo uma vez por hora, a menos que peça', () async {
    final calls = <Uri>[];
    final u = updater(7, release(8), calls: calls);
    await u.check();
    await u.check();
    expect(calls, hasLength(1));
    await u.check(force: true);
    expect(calls, hasLength(2));
  });

  test('"Depois" silencia esta build por um tempo, mas não a próxima', () async {
    final u = updater(7, release(8));
    await u.check();
    expect(await u.shouldPrompt(), isTrue);
    await u.snooze();
    expect(await u.shouldPrompt(), isFalse);

    final next = updater(7, release(9));
    await next.check();
    expect(await next.shouldPrompt(), isTrue);
  });

  test('o que mudou: só a mensagem do commit, sem autoria nem instruções', () {
    const body = '''Leitor de fontes ultrarrápido (SourceRace)

- Corrida contínua em vez de etapas.
- Respostas salvas no aparelho.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_x

---
APK do Sabuflix gerado a partir de `main` (abc).

**Instalar:** baixe `sabuflix.apk` no celular Android e abra o arquivo
(permita "instalar apps desconhecidos" para o navegador na primeira vez).''';
    expect(
      releaseNotes(body),
      'Leitor de fontes ultrarrápido (SourceRace)\n\n- Corrida contínua em vez de etapas.\n- Respostas salvas no aparelho.',
    );
    // Releases antigas (só instruções) não mostram nada.
    expect(releaseNotes('APK do Sabuflix gerado a partir de `x` (y).\n\n**Instalar:** baixe'), isEmpty);
  });
}
