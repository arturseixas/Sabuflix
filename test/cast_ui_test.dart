import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sabuflix/cast/devices.dart';
import 'package:sabuflix/cast/receiver.dart';
import 'package:sabuflix/cast/session.dart';
import 'package:sabuflix/core/theme.dart';
import 'package:sabuflix/data/models.dart';
import 'package:sabuflix/widgets/cast_ui.dart';

void main() {
  testWidgets('controle remoto e barrinha cabem no celular', (t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final c = CastController()
      ..device = const CastDevice(
        id: 'r',
        name: 'Roku do quarto com um nome bem comprido',
        kind: CastKind.roku,
        host: 'x',
        port: 1,
      )
      ..meta = const MetaPreview(id: 'tt0903747', type: 'series', name: 'Breaking Bad')
      ..episode = const Episode(
        id: 'tt0903747:1:1',
        season: 1,
        number: 1,
        title: 'Piloto com um título longo para testar',
      )
      ..phase = CastPhase.playing
      ..relayed = true
      ..status = const CastStatus(CastState.playing, position: Duration(minutes: 12), duration: Duration(minutes: 58));
    CastController.instance = c;
    await t.pumpWidget(
      MaterialApp(
        theme: Sx.theme(),
        home: const Scaffold(body: SizedBox.shrink(), bottomNavigationBar: CastMiniBar()),
      ),
    );
    expect(find.text('Na TV · Roku do quarto com um nome bem comprido'), findsOneWidget);
    await t.tap(find.text('Breaking Bad'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Tocando na TV'), findsOneWidget);
    expect(find.text('12:00'), findsOneWidget);
    expect(find.text('PARAR NA TV'), findsOneWidget);
    expect(find.textContaining('mantenha o Sabuflix aberto'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
