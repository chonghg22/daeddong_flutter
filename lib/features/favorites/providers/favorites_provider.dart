import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daeddong/core/analytics/analytics.dart';
import 'package:daeddong/data/models/toilet_model.dart';

class FavoritesNotifier extends StateNotifier<List<ToiletModel>> {
  static const _key = 'favorites_json';

  FavoritesNotifier() : super([]) {
    unawaited(
      loadFavorites().catchError((Object e) {
        debugPrint('[Favorites] 불러오기 실패: $e');
      }),
    );
  }

  Future<void> _pending = Future.value();
  bool _loaded = false;

  /// 해석하지 못한 저장 항목. 화면에는 안 보이지만 저장할 때 원문 그대로 남긴다.
  List<String> _unreadable = const [];

  /// 읽기·쓰기를 차례로 실행한다. 겹치면 나중 저장이 앞선 변경을 지운다.
  Future<void> _serialize(Future<void> Function() operation) {
    final result = _pending.then((_) => operation());
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> loadFavorites() => _serialize(_load);

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final favorites = <ToiletModel>[];
    final unreadable = <String>[];
    for (final raw in prefs.getStringList(_key) ?? const <String>[]) {
      try {
        favorites.add(
          ToiletModel.fromJson(jsonDecode(raw) as Map<String, dynamic>),
        );
      } catch (_) {
        unreadable.add(raw);
      }
    }
    _unreadable = unreadable;
    _loaded = true;
    state = favorites;
  }

  /// 저장하지 못하면 throw 하고 목록은 그대로 둔다.
  Future<void> addFavorite(ToiletModel toilet) => _serialize(() async {
    // 저장된 목록을 못 읽은 채로 쓰면 기존 즐겨찾기를 덮어쓴다.
    if (!_loaded) await _load();
    if (isFavorite(toilet.seq)) return;
    final updated = [...state, toilet];
    await _save(updated);
    state = updated;
    Analytics.instance.favoriteAdd();
  });

  /// 저장하지 못하면 throw 하고 목록은 그대로 둔다.
  Future<void> removeFavorite(int seq) => _serialize(() async {
    if (!_loaded) await _load();
    if (!isFavorite(seq)) return;
    final updated = state.where((t) => t.seq != seq).toList();
    await _save(updated);
    state = updated;
    Analytics.instance.favoriteRemove();
  });

  bool isFavorite(int? seq) {
    if (seq == null) return false;
    return state.any((t) => t.seq == seq);
  }

  Future<void> clearAll() => _serialize(() async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.remove(_key)) throw StateError('즐겨찾기 삭제 실패');
    _unreadable = const [];
    _loaded = true;
    state = [];
  });

  Future<void> _save(List<ToiletModel> list) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = await prefs.setStringList(_key, [
      for (final toilet in list) jsonEncode(toilet.toJson()),
      ..._unreadable,
    ]);
    if (!saved) throw StateError('즐겨찾기 저장 실패');
  }
}

final favoritesProvider =
    StateNotifierProvider<FavoritesNotifier, List<ToiletModel>>(
      (ref) => FavoritesNotifier(),
    );
