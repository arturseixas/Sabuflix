import 'package:flutter_test/flutter_test.dart';
import 'package:sabuflix/data/downloads.dart';
import 'package:sabuflix/data/models.dart';

void main() {
  const episode = Episode(id: 'tt1:1:2', season: 1, number: 2, title: 'Teste');
  test('nome de episódio válido no Windows', () {
    expect(windowsVideoName('A: B / C?', episode, 'sx1', '.mp4'), 'Sabuflix - A B C T1E2 [sx1].mp4');
  });

}
