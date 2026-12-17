import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// "Minha Lista" e o histórico de títulos abertos, salvos no aparelho.
class Library extends ChangeNotifier {
  Library._();
  static final instance = Library._();

  static const _listKey = 'sabuflix.my_list';
  static const _recentKey = 'sabuflix.recent';
  static const _maxRecent = 24;

  SharedPreferences? _prefs;
  List<MetaPreview> _list = [];
  List<MetaPreview> _recent = [];

  List<MetaPreview> get myList => List.unmodifiable(_list);
  List<MetaPreview> get recent => List.unmodifiable(_recent);

  Future<void> load() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      _list = _read(_listKey);
      _recent = _read(_recentKey);
    } catch (_) {
      // Sem armazenamento: a lista funciona só nesta sessão.
    }
    notifyListeners();
  }

  bool contains(MetaPreview m) => _list.contains(m);

  /// Retorna true se o título ficou na lista.
  bool toggle(MetaPreview m) {
    final added = !_list.remove(m);
    if (added) _list.insert(0, m);
    _write(_listKey, _list);
    notifyListeners();
    return added;
  }

  void markViewed(MetaPreview m) {
    _recent.remove(m);
    _recent.insert(0, m);
    if (_recent.length > _maxRecent) _recent = _recent.sublist(0, _maxRecent);
    _write(_recentKey, _recent);
    notifyListeners();
  }

  /// Junta a lista vinda da conta (o que já está aqui fica na frente).
  void merge(Iterable<MetaPreview> remote) {
    var changed = false;
    for (final m in remote) {
      if (_list.contains(m)) continue;
      _list.add(m);
      changed = true;
    }
    if (!changed) return;
    _write(_listKey, _list);
    notifyListeners();
  }

  /// Ao sair da conta: a lista e o histórico ficam na conta, não no aparelho.
  void clearAll() {
    _list = [];
    _recent = [];
    _write(_listKey, _list);
    _write(_recentKey, _recent);
    notifyListeners();
  }

  void clearRecent() {
    _recent = [];
    _write(_recentKey, _recent);
    notifyListeners();
  }

  List<MetaPreview> _read(String key) {
    final raw = _prefs?.getString(key);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List).whereType<Map<String, dynamic>>().map(MetaPreview.fromJson).toList();
    } catch (_) {
      return [];
    }
  }

  void _write(String key, List<MetaPreview> items) {
    _prefs?.setString(key, jsonEncode(items.map((e) => e.toJson()).toList()));
  }
}
