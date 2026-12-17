import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'library.dart';
import 'models.dart';
import 'playback.dart';
import 'ratings.dart';
import 'recommend.dart';
import 'streams.dart';

/// Projeto Supabase do Sabuflix (endereço e chave pública: não são segredos).
const supabaseUrl = 'https://grlunwedhpdypurlaxps.supabase.co';
const supabasePublishableKey = 'sb_publishable_3n98HHyq7Xiqa7f5Z_xNCQ_G829ekqG';

bool _ready = false;

/// Liga o Supabase. Sem rede, o app segue funcionando só no aparelho.
Future<void> initCloud() async {
  try {
    await Supabase.initialize(url: supabaseUrl, publishableKey: supabasePublishableKey);
    _ready = true;
  } catch (e) {
    debugPrint('Supabase indisponível: $e');
  }
}

SupabaseClient? get _supabase => _ready ? Supabase.instance.client : null;

// ============================================================================ dados

/// Uma linha de histórico na nuvem (tabela watch_progress).
WatchEntry? entryFromRow(Map<String, dynamic> r) {
  final meta = r['meta'];
  final m = meta is Map && meta.isNotEmpty
      ? MetaPreview.fromJson({...Map<String, dynamic>.from(meta), 'type': r['type']})
      : MetaPreview(id: '${r['meta_id']}', type: '${r['type']}', name: '');
  if (m.id.isEmpty) return null;
  return WatchEntry(
    videoId: '${r['video_id']}',
    meta: m,
    position: Duration(milliseconds: (r['position_ms'] as num?)?.toInt() ?? 0),
    duration: Duration(milliseconds: (r['duration_ms'] as num?)?.toInt() ?? 0),
    finished: r['finished'] == true,
    updated: DateTime.tryParse('${r['updated_at']}') ?? DateTime.fromMillisecondsSinceEpoch(0),
  );
}

Map<String, dynamic> entryToRow(WatchEntry e) => {
  'video_id': e.videoId,
  'meta_id': e.metaId,
  'type': e.meta.type,
  'position_ms': e.position.inMilliseconds,
  'duration_ms': e.duration.inMilliseconds,
  'finished': e.finished,
  'meta': e.meta.toJson(),
  'updated_at': e.updated.toUtc().toIso8601String(),
};

/// O que a sincronização precisa do banco (o Supabase, ou um falso nos testes).
abstract class CloudStore {
  Future<List<MetaPreview>> fetchList();
  Future<void> upsertList(List<MetaPreview> items);
  Future<void> deleteList(Iterable<String> metaIds);
  Future<List<WatchEntry>> fetchHistory();
  Future<void> upsertHistory(List<WatchEntry> entries);
  Future<List<Rating>> fetchRatings();
  Future<void> upsertRatings(List<Rating> ratings);
  Future<void> deleteRatings(Iterable<String> metaIds);
  Future<String?> fetchAudioMode();
  Future<void> saveAudioMode(String mode);
}

class SupabaseStore implements CloudStore {
  SupabaseStore(this.db);
  final SupabaseClient db;

  @override
  Future<List<MetaPreview>> fetchList() async {
    final rows = await db.from('my_list').select().order('added_at', ascending: false);
    return [
      for (final r in rows)
        MetaPreview.fromJson({
          ...Map<String, dynamic>.from((r['meta'] as Map?) ?? const {}),
          'id': r['meta_id'],
          'type': r['type'],
        }),
    ];
  }

  @override
  Future<void> upsertList(List<MetaPreview> items) async {
    if (items.isEmpty) return;
    final now = DateTime.now().toUtc();
    await db.from('my_list').upsert([
      for (final (i, m) in items.indexed)
        {
          'meta_id': m.id,
          'type': m.type,
          'meta': m.toJson(),
          // A ordem da lista vai no horário (o primeiro é o mais recente).
          'added_at': now.subtract(Duration(seconds: i)).toIso8601String(),
        },
    ], onConflict: 'user_id,meta_id');
  }

  @override
  Future<void> deleteList(Iterable<String> metaIds) async {
    if (metaIds.isEmpty) return;
    await db.from('my_list').delete().inFilter('meta_id', metaIds.toList());
  }

  @override
  Future<List<WatchEntry>> fetchHistory() async {
    final rows = await db.from('watch_progress').select().order('updated_at', ascending: false).limit(500);
    return rows.map(entryFromRow).whereType<WatchEntry>().toList();
  }

  @override
  Future<void> upsertHistory(List<WatchEntry> entries) async {
    if (entries.isEmpty) return;
    await db.from('watch_progress').upsert(entries.map(entryToRow).toList(), onConflict: 'user_id,video_id');
  }

  @override
  Future<List<Rating>> fetchRatings() async {
    final rows = await db.from('ratings').select();
    return [
      for (final r in rows)
        Rating(
          meta: MetaPreview.fromJson({
            ...Map<String, dynamic>.from((r['meta'] as Map?) ?? const {}),
            'id': r['meta_id'],
            'type': r['type'],
          }),
          value: (r['value'] as num).toInt(),
          updated: DateTime.tryParse('${r['updated_at']}') ?? DateTime.fromMillisecondsSinceEpoch(0),
        ),
    ];
  }

  @override
  Future<void> upsertRatings(List<Rating> ratings) async {
    if (ratings.isEmpty) return;
    await db.from('ratings').upsert([
      for (final r in ratings)
        {
          'meta_id': r.meta.id,
          'type': r.meta.type,
          'value': r.value,
          'meta': r.meta.toJson(),
          'updated_at': r.updated.toUtc().toIso8601String(),
        },
    ], onConflict: 'user_id,meta_id');
  }

  @override
  Future<void> deleteRatings(Iterable<String> metaIds) async {
    if (metaIds.isEmpty) return;
    await db.from('ratings').delete().inFilter('meta_id', metaIds.toList());
  }

  @override
  Future<String?> fetchAudioMode() async {
    final row = await db.from('profiles').select('audio_mode').maybeSingle();
    return row?['audio_mode'] as String?;
  }

  @override
  Future<void> saveAudioMode(String mode) async {
    final id = db.auth.currentUser?.id;
    if (id == null) return;
    await db
        .from('profiles')
        .update({'audio_mode': mode, 'updated_at': DateTime.now().toUtc().toIso8601String()})
        .eq('id', id);
  }
}

// ============================================================================ sincronização

/// Mantém Minha Lista, histórico, avaliações e Legendado/Dublado iguais no
/// aparelho e na conta. Local primeiro: o app nunca espera a nuvem.
class CloudSync {
  CloudSync({required this.store, Library? library, Playback? playback, Ratings? ratings})
    : library = library ?? Library.instance,
      playback = playback ?? Playback.instance,
      ratings = ratings ?? Ratings.instance;

  final CloudStore store;
  final Library library;
  final Playback playback;
  final Ratings ratings;

  // O que a nuvem tem (para saber o que foi apagado aqui).
  Set<String> _syncedList = {};
  Set<String> _syncedRatings = {};
  final Map<String, DateTime> _syncedHistory = {};
  String? _syncedMode;
  Timer? _debounce;
  bool _running = false;
  bool _pulling = false;

  /// Primeira sincronização ao entrar: junta os dois lados e sobe o que faltar.
  Future<void> pullAndMerge() async {
    _pulling = true;
    try {
      final (list, history, rates, mode) = await (
        store.fetchList(),
        store.fetchHistory(),
        store.fetchRatings(),
        store.fetchAudioMode(),
      ).wait;
      library.merge(list);
      playback.mergeHistory(history);
      ratings.merge(rates);
      final m = AudioMode.values.asNameMap()[mode];
      if (m != null) playback.setMode(m);
      _syncedList = {for (final x in list) x.id};
      _syncedRatings = {for (final r in rates) r.meta.id};
      _syncedHistory
        ..clear()
        ..addEntries(history.map((e) => MapEntry(e.videoId, e.updated)));
      _syncedMode = mode;
    } finally {
      _pulling = false;
    }
    await push();
  }

  /// Sobe as diferenças: novos, mudados e apagados.
  Future<void> push() async {
    if (_running) return;
    _running = true;
    try {
      final list = library.myList;
      final listIds = {for (final m in list) m.id};
      final removedList = _syncedList.difference(listIds);
      if (!setEquals(listIds, _syncedList) || removedList.isNotEmpty) {
        await store.upsertList(list);
        await store.deleteList(removedList);
        _syncedList = listIds;
      }

      final changed = playback.history.where((e) {
        final at = _syncedHistory[e.videoId];
        return at == null || e.updated.isAfter(at);
      }).toList();
      if (changed.isNotEmpty) {
        await store.upsertHistory(changed);
        for (final e in changed) {
          _syncedHistory[e.videoId] = e.updated;
        }
      }

      final rated = ratings.all.toList();
      final ratedIds = {for (final r in rated) r.meta.id};
      final removedRatings = _syncedRatings.difference(ratedIds);
      await store.upsertRatings(rated);
      await store.deleteRatings(removedRatings);
      _syncedRatings = ratedIds;

      final mode = playback.mode.name;
      if (mode != _syncedMode) {
        await store.saveAudioMode(mode);
        _syncedMode = mode;
      }
    } catch (e) {
      debugPrint('Sincronização adiada: $e');
    } finally {
      _running = false;
    }
  }

  void _schedule() {
    if (_pulling) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 3), push);
  }

  void attach() {
    library.addListener(_schedule);
    playback.addListener(_schedule);
    ratings.addListener(_schedule);
  }

  void detach() {
    _debounce?.cancel();
    library.removeListener(_schedule);
    playback.removeListener(_schedule);
    ratings.removeListener(_schedule);
  }
}

// ============================================================================ conta

/// A conta da pessoa (Supabase Auth, e-mail e senha). Sem conta, tudo funciona
/// só no aparelho; com conta, sincroniza e melhora a recomendação.
class Account extends ChangeNotifier {
  Account._();
  static final instance = Account._();

  StreamSubscription<AuthState>? _sub;
  CloudSync? _sync;
  String? displayName;

  bool get available => _supabase != null;
  User? get user => _supabase?.auth.currentUser;
  bool get signedIn => user != null;
  String? get email => user?.email;
  String get name => displayName ?? (user?.userMetadata?['name'] as String?) ?? email?.split('@').first ?? '';

  /// Liga a conta: retoma a sessão salva e sincroniza.
  void start() {
    final db = _supabase;
    if (db == null) return;
    _sub = db.auth.onAuthStateChange.listen((s) async {
      switch (s.event) {
        case AuthChangeEvent.initialSession:
        case AuthChangeEvent.signedIn:
          if (s.session != null && _sync == null) await _startSync(db);
        case AuthChangeEvent.signedOut:
          _sync?.detach();
          _sync = null;
          displayName = null;
        default:
          break;
      }
      notifyListeners();
    });
  }

  Future<void> _startSync(SupabaseClient db) async {
    final sync = CloudSync(store: SupabaseStore(db))..attach();
    _sync = sync;
    try {
      final row = await db.from('profiles').select('display_name').maybeSingle();
      displayName = row?['display_name'] as String?;
    } catch (_) {}
    notifyListeners();
    unawaited(sync.pullAndMerge());
  }

  /// Cria a conta. Retorna true se já entrou; false se precisa confirmar o e-mail.
  Future<bool> signUp({required String name, required String email, required String password}) async {
    final db = _require();
    try {
      final res = await db.auth.signUp(email: email.trim(), password: password, data: {'name': name.trim()});
      displayName = name.trim();
      notifyListeners();
      return res.session != null;
    } on AuthException catch (e) {
      throw AccountException(_explain(e));
    }
  }

  Future<void> signIn({required String email, required String password}) async {
    final db = _require();
    try {
      await db.auth.signInWithPassword(email: email.trim(), password: password);
    } on AuthException catch (e) {
      throw AccountException(_explain(e));
    }
  }

  Future<void> resetPassword(String email) async {
    final db = _require();
    try {
      await db.auth.resetPasswordForEmail(email.trim());
    } on AuthException catch (e) {
      throw AccountException(_explain(e));
    }
  }

  Future<void> rename(String name) async {
    final db = _require();
    final id = user?.id;
    if (id == null) return;
    await db.from('profiles').update({'display_name': name.trim()}).eq('id', id);
    displayName = name.trim();
    notifyListeners();
  }

  /// Sai da conta. A lista e o histórico continuam na conta; o aparelho fica limpo.
  Future<void> signOut() async {
    final db = _require();
    await _sync?.push();
    _sync?.detach();
    _sync = null;
    await db.auth.signOut();
    Library.instance.clearAll();
    Playback.instance.clearUserData();
    Ratings.instance.clear();
    notifyListeners();
  }

  /// Apaga a conta e tudo dela na nuvem.
  Future<void> deleteAccount() async {
    final db = _require();
    await db.rpc<void>('delete_my_account');
    _sync?.detach();
    _sync = null;
    try {
      await db.auth.signOut();
    } catch (_) {}
    Library.instance.clearAll();
    Playback.instance.clearUserData();
    Ratings.instance.clear();
    notifyListeners();
  }

  SupabaseClient _require() {
    final db = _supabase;
    if (db == null) throw AccountException('Sem conexão com o servidor de contas.');
    return db;
  }

  static String _explain(AuthException e) {
    final m = e.message.toLowerCase();
    if (m.contains('invalid login')) return 'E-mail ou senha incorretos.';
    if (m.contains('email not confirmed')) return 'Confirme seu e-mail pelo link que enviamos e tente de novo.';
    if (m.contains('already registered') || m.contains('already been registered')) {
      return 'Este e-mail já tem conta. Entre com ele.';
    }
    if (m.contains('password') && (m.contains('6') || m.contains('short') || m.contains('weak'))) {
      return 'A senha precisa ter pelo menos 6 caracteres.';
    }
    if (m.contains('rate limit') || m.contains('too many')) {
      return 'Muitas tentativas. Espere um pouco e tente de novo.';
    }
    if (m.contains('invalid') && m.contains('email')) return 'Este e-mail não parece válido.';
    if (m.contains('signups not allowed')) return 'Cadastros estão fechados no momento.';
    return 'Não deu certo: ${e.message}';
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

class AccountException implements Exception {
  AccountException(this.message);
  final String message;
  @override
  String toString() => message;
}

// ============================================================================ colaborativo

/// Funções de recomendação do banco (also_watched, recommend_for_me).
class SupabaseCollaborative implements CollaborativeSource {
  const SupabaseCollaborative();

  List<(MetaPreview, double)> _parse(dynamic rows) {
    if (rows is! List) return const [];
    return [
      for (final r in rows.whereType<Map>())
        if (r['meta'] is Map && (r['meta'] as Map).isNotEmpty)
          (
            MetaPreview.fromJson({
              ...Map<String, dynamic>.from(r['meta'] as Map),
              'id': r['meta_id'],
              'type': r['type'],
            }),
            (r['score'] as num?)?.toDouble() ?? 0,
          ),
    ];
  }

  @override
  Future<List<(MetaPreview, double)>> alsoWatched(String metaId) async {
    final db = _supabase;
    if (db == null) return const [];
    return _parse(await db.rpc<dynamic>('also_watched', params: {'p_meta_id': metaId, 'p_limit': 20}));
  }

  @override
  Future<List<(MetaPreview, double)>> forMe() async {
    final db = _supabase;
    if (db == null || db.auth.currentUser == null) return const [];
    return _parse(await db.rpc<dynamic>('recommend_for_me', params: {'p_limit': 40}));
  }
}
