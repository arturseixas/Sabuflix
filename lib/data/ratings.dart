import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Uma avaliação: gostei (1) ou não é pra mim (-1).
class Rating {
  const Rating({required this.meta, required this.value, required this.updated});
  final MetaPreview meta;
  final int value;
  final DateTime updated;

  Map<String, dynamic> toJson() => {'m': meta.toJson(), 'v': value, 't': updated.millisecondsSinceEpoch};

  static Rating? fromJson(dynamic j) {
    if (j is! Map || j['m'] is! Map || (j['v'] != 1 && j['v'] != -1)) return null;
    return Rating(
      meta: MetaPreview.fromJson(Map<String, dynamic>.from(j['m'] as Map)),
      value: j['v'] as int,
      updated: DateTime.fromMillisecondsSinceEpoch((j['t'] as num?)?.toInt() ?? 0),
    );
  }
}

/// "Gostei" / "Não é pra mim", salvos no aparelho (e na conta, se houver).
class Ratings extends ChangeNotifier {
  Ratings._();
  static final instance = Ratings._();

  static const _key = 'sabuflix.ratings';
  SharedPreferences? _prefs;
  Map<String, Rating> _items = {};

  Iterable<Rating> get all => _items.values;
  int? valueOf(String metaId) => _items[metaId]?.value;

  Future<void> load() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      final raw = jsonDecode(_prefs!.getString(_key) ?? '[]');
      if (raw is List) {
        _items = {for (final r in raw.map(Rating.fromJson).whereType<Rating>()) r.meta.id: r};
      }
    } catch (_) {}
    notifyListeners();
  }

  /// Marca [value]; tocar de novo no mesmo desmarca.
  void rate(MetaPreview meta, int value) {
    if (_items[meta.id]?.value == value) {
      _items.remove(meta.id);
    } else {
      _items[meta.id] = Rating(meta: meta, value: value, updated: DateTime.now());
    }
    _save();
    notifyListeners();
  }

  /// Junta as avaliações da nuvem: fica a mais recente de cada título.
  void merge(Iterable<Rating> remote) {
    var changed = false;
    for (final r in remote) {
      final local = _items[r.meta.id];
      if (local != null && !r.updated.isAfter(local.updated)) continue;
      _items[r.meta.id] = r;
      changed = true;
    }
    if (!changed) return;
    _save();
    notifyListeners();
  }

  void clear() {
    _items = {};
    _save();
    notifyListeners();
  }

  void _save() => _prefs?.setString(_key, jsonEncode(_items.values.map((r) => r.toJson()).toList()));
}
