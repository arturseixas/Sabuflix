import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sabuflix/data/streams.dart';
import 'package:sabuflix/widgets/external_ui.dart';

StreamSource source(String url, {Map<String, String> headers = const {}}) => StreamSource.fromJson(
  {
    'name': 'X 1080p',
    'url': url,
    'behaviorHints': {
      'proxyHeaders': {'request': headers},
    },
  },
  addonId: 'x',
  dubbed: false,
)!;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Web Video Caster recebe link, título, legenda, cabeçalhos e o pacote certo', () async {
    MethodCall? call;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('sabuflix/external'),
      (c) async {
        call = c;
        return 'opened';
      },
    );
    final r = await ExternalPlayer.openInWebVideoCaster(
      source: source('https://cdn.test/x.mkv', headers: {'Referer': 'https://origem.test/'}),
      title: 'Stalker',
      poster: 'https://img.test/p.jpg',
      subtitleUrl: 'https://subs.test/pt.vtt',
    );
    expect(r, 'opened');
    final args = call!.arguments as Map;
    expect(args['url'], 'https://cdn.test/x.mkv');
    expect(args['package'], 'com.instantbits.cast.webvideo');
    expect(args['headers'], {'Referer': 'https://origem.test/'});
    expect(args['subtitle'], 'https://subs.test/pt.vtt');
    expect(args['title'], 'Stalker');
  });
}
