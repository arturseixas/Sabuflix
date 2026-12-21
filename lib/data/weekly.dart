import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

DateTime monday(DateTime now) => DateTime(now.year, now.month, now.day - now.weekday + 1);

Future<List<MetaPreview>> weeklyPicks(
  List<MetaPreview> pool,
  Set<String> excluded,
  String user,
  DateTime now,
) async {
  final week = monday(now).toIso8601String();
  final key = 'sabuflix.weekly.$user';
  final used = {...excluded};
  final picks = <MetaPreview>[];
  SharedPreferences? prefs;
  try {
    prefs = await SharedPreferences.getInstance();
    final saved = jsonDecode(prefs.getString(key) ?? '{}');
    if (saved['week'] == week) {
      for (final item in saved['items']) {
        final m = MetaPreview.fromJson(item);
        if (used.add(m.id)) picks.add(m);
      }
    }
  } catch (_) {
    // A seleção também funciona sem cache.
  }
  final candidates = pool.take(21).toList()..shuffle(Random(week.hashCode));
  for (final m in candidates) {
    if (picks.length >= 7) break;
    if (used.add(m.id)) picks.add(m);
  }
  if (picks.isNotEmpty) {
    try {
      await prefs?.setString(key, jsonEncode({'week': week, 'items': picks}));
    } catch (_) {
      // Mantém as sugestões em memória.
    }
  }
  return picks;
}
