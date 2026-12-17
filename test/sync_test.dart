import 'package:flutter_test/flutter_test.dart';
import 'package:sabuflix/data/cloud.dart';
import 'package:sabuflix/data/library.dart';
import 'package:sabuflix/data/models.dart';
import 'package:sabuflix/data/playback.dart';
import 'package:sabuflix/data/ratings.dart';
import 'package:sabuflix/data/streams.dart';
import 'package:shared_preferences/shared_preferences.dart';

const stalker = MetaPreview(id: 'tt0079944', type: 'movie', name: 'Stalker', genres: ['Sci-Fi']);
const mirror = MetaPreview(id: 'tt0072443', type: 'movie', name: 'O Espelho');
const bb = MetaPreview(id: 'tt0903747', type: 'series', name: 'Breaking Bad');

/// Banco de mentira que guarda o que recebe.
class FakeStore implements CloudStore {
  List<MetaPreview> list = [];
  List<WatchEntry> history = [];
  List<Rating> ratings = [];
  String? mode;
  final calls = <String>[];

  @override
  Future<List<MetaPreview>> fetchList() async => [...list];
  @override
  Future<void> upsertList(List<MetaPreview> items) async {
    calls.add('upsertList ${items.length}');
    for (final m in items) {
      if (!list.contains(m)) list.add(m);
    }
  }

  @override
  Future<void> deleteList(Iterable<String> metaIds) async {
    if (metaIds.isEmpty) return;
    calls.add('deleteList ${metaIds.join(',')}');
    list.removeWhere((m) => metaIds.contains(m.id));
  }

  @override
  Future<List<WatchEntry>> fetchHistory() async => [...history];
  @override
  Future<void> upsertHistory(List<WatchEntry> entries) async {
    calls.add('upsertHistory ${entries.length}');
    for (final e in entries) {
      history
        ..removeWhere((h) => h.videoId == e.videoId)
        ..add(e);
    }
  }

  @override
  Future<List<Rating>> fetchRatings() async => [...ratings];
  @override
  Future<void> upsertRatings(List<Rating> r) async {
    for (final x in r) {
      ratings
        ..removeWhere((y) => y.meta.id == x.meta.id)
        ..add(x);
    }
  }

  @override
  Future<void> deleteRatings(Iterable<String> metaIds) async {
    if (metaIds.isEmpty) return;
    calls.add('deleteRatings ${metaIds.join(',')}');
    ratings.removeWhere((r) => metaIds.contains(r.meta.id));
  }

  @override
  Future<String?> fetchAudioMode() async => mode;
  @override
  Future<void> saveAudioMode(String m) async {
    calls.add('mode $m');
    mode = m;
  }
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Library.instance.load();
    await Playback.instance.load();
    await Ratings.instance.load();
    Library.instance.clearAll();
    Playback.instance.clearUserData();
    Ratings.instance.clear();
  });

  group('histórico', () {
    test('guarda o título, marca terminado e monta "Continuar assistindo"', () {
      final p = Playback.instance;
      p.saveProgress('tt0079944', const Duration(minutes: 30), const Duration(minutes: 160), meta: stalker);
      p.saveProgress(
        'tt0903747:1:2',
        const Duration(minutes: 10),
        const Duration(minutes: 47),
        seriesId: bb.id,
        meta: bb,
      );
      p.saveProgress(
        'tt0903747:1:1',
        const Duration(minutes: 46),
        const Duration(minutes: 47),
        seriesId: bb.id,
        meta: bb,
      );
      expect(p.history.firstWhere((e) => e.videoId == 'tt0903747:1:1').finished, isTrue);
      // A série aparece uma vez, pelo episódio mais recente; terminado não aparece.
      final cont = p.continueWatching();
      expect(cont.map((e) => e.metaId), ['tt0079944']);
      p.saveProgress(
        'tt0903747:1:2',
        const Duration(minutes: 12),
        const Duration(minutes: 47),
        seriesId: bb.id,
        meta: bb,
      );
      expect(p.continueWatching().map((e) => e.videoId), ['tt0903747:1:2', 'tt0079944']);
      expect(p.continueWatching().first.episode!.number, 2);
    });

    test('junta histórico da nuvem: fica o mais recente e acerta o progresso', () {
      final p = Playback.instance;
      p.saveProgress('tt0079944', const Duration(minutes: 30), const Duration(minutes: 160), meta: stalker);
      final later = DateTime.now().add(const Duration(minutes: 5));
      p.mergeHistory([
        WatchEntry(
          videoId: 'tt0079944',
          meta: stalker,
          position: const Duration(minutes: 90),
          duration: const Duration(minutes: 160),
          finished: false,
          updated: later,
        ),
        WatchEntry(
          videoId: 'tt0903747:2:3',
          meta: bb,
          position: const Duration(minutes: 5),
          duration: const Duration(minutes: 47),
          finished: false,
          updated: later,
        ),
      ]);
      expect(p.progress('tt0079944')!.position, const Duration(minutes: 90));
      expect(p.lastEpisode(bb.id), 'tt0903747:2:3');
    });
  });

  group('sincronização', () {
    test('ao entrar: junta os dois lados e sobe o que só existia no aparelho', () async {
      final store = FakeStore()
        ..list = [mirror]
        ..mode = 'dublado'
        ..ratings = [Rating(meta: stalker, value: 1, updated: DateTime(2026))];
      Library.instance.toggle(bb); // estava no aparelho, sem conta
      Playback.instance.saveProgress(
        'tt0079944',
        const Duration(minutes: 30),
        const Duration(minutes: 160),
        meta: stalker,
      );

      final sync = CloudSync(store: store);
      await sync.pullAndMerge();

      expect(Library.instance.myList.map((m) => m.id), containsAll([mirror.id, bb.id]));
      expect(store.list.map((m) => m.id), containsAll([mirror.id, bb.id]));
      expect(Ratings.instance.valueOf(stalker.id), 1);
      expect(Playback.instance.mode, AudioMode.dublado);
      expect(store.history.single.videoId, 'tt0079944');
      expect(store.calls.where((c) => c.startsWith('mode')), isEmpty); // veio da nuvem, não sobe de volta
    });

    test('depois: sobe só o que mudou e apaga o que saiu', () async {
      final store = FakeStore()..list = [mirror, stalker];
      final sync = CloudSync(store: store);
      await sync.pullAndMerge();
      store.calls.clear();

      Library.instance.toggle(mirror); // tirou da lista
      Ratings.instance.rate(bb, -1);
      Playback.instance.saveProgress(
        'tt0903747:1:1',
        const Duration(minutes: 3),
        const Duration(minutes: 47),
        meta: bb,
      );
      Playback.instance.setMode(AudioMode.dublado);
      await sync.push();
      expect(store.list.map((m) => m.id), [stalker.id]);
      expect(store.calls, contains('deleteList ${mirror.id}'));
      expect(store.ratings.single.value, -1);
      expect(store.history.single.videoId, 'tt0903747:1:1');
      expect(store.mode, 'dublado');

      store.calls.clear();
      await sync.push(); // nada mudou
      expect(store.calls.where((c) => c.startsWith('upsertHistory') || c.startsWith('upsertList')), isEmpty);

      Ratings.instance.rate(bb, -1); // desmarcou
      await sync.push();
      expect(store.ratings, isEmpty);
    });

    test('linha do banco ↔ histórico', () {
      final e = WatchEntry(
        videoId: 'tt0903747:1:2',
        meta: bb,
        position: const Duration(minutes: 12),
        duration: const Duration(minutes: 47),
        finished: false,
        updated: DateTime.utc(2026, 12, 17, 15),
      );
      final row = entryToRow(e);
      expect(row['meta_id'], bb.id);
      expect(row['type'], 'series');
      final back = entryFromRow({...row, 'user_id': 'x'})!;
      expect(back.videoId, e.videoId);
      expect(back.meta.name, 'Breaking Bad');
      expect(back.position, e.position);
      expect(back.updated, e.updated);
      expect(back.episode!.season, 1);
    });
  });
}
