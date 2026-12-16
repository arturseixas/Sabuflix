import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sabuflix/core/theme.dart';
import 'package:sabuflix/data/models.dart';
import 'package:sabuflix/data/playback.dart';
import 'package:sabuflix/screens/details.dart';
import 'package:sabuflix/widgets/playback_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final w in [320.0, 360.0, 412.0, 900.0]) {
    testWidgets('detalhes cabem em ${w.toInt()} px e o seletor troca o modo', (t) async {
      SharedPreferences.setMockInitialValues({});
      await Playback.instance.load();
      t.view.physicalSize = Size(w, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: Sx.theme(),
          home: const DetailsScreen(
            preview: MetaPreview(
              id: 'tt0079944',
              type: 'movie',
              name: 'Stalker',
              description: 'Um guia leva dois homens à Zona.',
            ),
          ),
        ),
      );
      await t.pump(const Duration(seconds: 1));
      expect(find.byType(AudioModeToggle), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.tap(find.text('Dublado'));
      await t.pump();
      expect(Playback.instance.mode.name, 'dublado');
    });
  }
}
