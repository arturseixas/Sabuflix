import 'dart:async';

import 'package:flutter/foundation.dart';

import 'cinemeta.dart';
import 'cloud.dart';
import 'downloads.dart';
import 'library.dart';
import 'models.dart';
import 'playback.dart';
import 'ratings.dart';
import 'recommend.dart';
import 'weekly.dart';

/// Fileiras personalizadas da tela inicial.
class HomeRecs {
  const HomeRecs({this.weekly = const [], this.forYou = const [], this.because, this.alsoWatched});
  final List<MetaPreview> weekly;
  final List<MetaPreview> forYou;
  final RecoRow? because;
  final RecoRow? alsoWatched;

  bool get isEmpty => weekly.isEmpty && forYou.isEmpty && because == null && alsoWatched == null;
}

/// Liga o algoritmo ([Recommender]) aos dados do app e guarda o resultado.
/// Recalcula quando o gosto muda (assistiu, avaliou, pôs na lista), sem pressa.
class RecoService extends ChangeNotifier {
  RecoService._();
  static final instance = RecoService._();

  final recommender = Recommender(
    catalog: (type, id, {genre}) => Cinemeta.instance.catalog(type, id, genre: genre),
    details: (type, id) async {
      try {
        return await Cinemeta.instance.meta(type, id);
      } catch (_) {
        return null;
      }
    },
    collaborative: const SupabaseCollaborative(),
  );

  HomeRecs? home;
  bool loading = false;
  Timer? _debounce;
  bool _listening = false;
  DateTime? _builtAt;

  TasteInputs inputs() => TasteInputs(
    history: [
      for (final e in Playback.instance.history)
        (meta: e.meta, fraction: e.fraction, finished: e.finished, at: e.updated, episode: e.isEpisode),
    ],
    myList: Library.instance.myList,
    ratings: [for (final r in Ratings.instance.all) (meta: r.meta, value: r.value, at: r.updated)],
    recent: Library.instance.recent,
    downloads: [for (final d in Downloads.instance.items.where((d) => d.isDone)) d.meta],
  );

  Future<TasteProfile> profile() async {
    final signals = await recommender.enrich(collectSignals(inputs()));
    return TasteProfile.from(signals);
  }

  void _listen() {
    if (_listening) return;
    _listening = true;
    Account.instance.addListener(() {
      home = null;
      _builtAt = null;
      notifyListeners();
      refresh(force: true);
    });
    final changed = Listenable.merge([Playback.instance, Library.instance, Ratings.instance]);
    changed.addListener(() {
      _debounce?.cancel();
      // Mudanças em sequência (progresso a cada 10 s) viram um recálculo só.
      _debounce = Timer(const Duration(seconds: 20), () => refresh());
    });
  }

  /// Monta (ou remonta) as fileiras.
  Future<void> refresh({bool force = false}) async {
    _listen();
    if (loading) return;
    if (!force && _builtAt != null && DateTime.now().difference(_builtAt!) < const Duration(seconds: 30)) return;
    final user = Account.instance.user?.id;
    loading = true;
    notifyListeners();
    try {
      final taste = await profile();
      if (taste.isEmpty) {
        home = const HomeRecs();
        return;
      }
      final inList = {for (final m in Library.instance.myList) m.id};
      final seed = Recommender.seedOf(taste);
      final (forYou, seedRows) = await (
        recommender.forYou(taste, exclude: inList, take: 28),
        seed == null
            ? Future.value((const <MetaPreview>[], const <MetaPreview>[]))
            : recommender.becauseYouWatched(seed, taste: taste, exclude: inList),
      ).wait;
      final (similar, also) = seedRows;
      final signals = inputs();
      final weekly = signals.history.isEmpty && signals.myList.isEmpty
          ? <MetaPreview>[]
          : await weeklyPicks(forYou, {...inList, for (final e in signals.history) e.meta.id},
              user ?? 'local', DateTime.now());
      if (user != Account.instance.user?.id) return;
      final remaining = forYou.where((m) => !weekly.contains(m));
      final shown = {for (final m in remaining.take(10)) m.id};
      home = HomeRecs(
        weekly: weekly,
        forYou: remaining.take(20).toList(),
        because: seed == null || similar.isEmpty
            ? null
            : RecoRow(
                title: 'Porque você viu ${seed.name}',
                // Não repete o começo de "Para você".
                items: [...similar.where((m) => !shown.contains(m.id)), ...similar.where((m) => shown.contains(m.id))],
                seed: seed,
              ),
        alsoWatched: seed == null || also.length < 4
            ? null
            : RecoRow(title: 'Quem viu ${seed.name} também viu', items: also, seed: seed),
      );
      _builtAt = DateTime.now();
    } catch (e) {
      debugPrint('Recomendação indisponível: $e');
    } finally {
      loading = false;
      if (user != Account.instance.user?.id) refresh(force: true);
      notifyListeners();
    }
  }

  /// "Semelhantes" na página de um título: parecidos com ele, do jeito da pessoa.
  Future<List<MetaPreview>> similarTo(MetaDetail detail) async {
    TasteProfile? taste;
    try {
      taste = await profile();
    } catch (_) {}
    final (similar, also) = await recommender.becauseYouWatched(
      detail.preview,
      seedDetail: detail,
      taste: taste == null || taste.isEmpty ? null : taste,
    );
    // "Quem viu também viu" na frente quando houver: é o sinal mais forte.
    final seen = <String>{};
    return [...also.take(6), ...similar].where((m) => seen.add(m.id)).take(20).toList();
  }
}
