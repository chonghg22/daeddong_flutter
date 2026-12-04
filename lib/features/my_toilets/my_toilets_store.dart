import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:daeddong/core/analytics/analytics.dart';
import 'package:daeddong/features/my_toilets/my_toilet.dart';

class MyToiletsStorage {
  const MyToiletsStorage();

  static const _channel = MethodChannel('daeddong/my_toilets');

  Future<List<MyToilet>> read() async {
    final raw = await _channel.invokeMethod<String>('read');
    if (raw == null) return [];
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      if (decoded['version'] != 1) throw const FormatException();
      return (decoded['places'] as List)
          .map((entry) => MyToilet.fromJson(entry as Map<String, dynamic>))
          .toList();
    } catch (_) {
      // Keep the file intact on a read failure, and omit personal content from errors.
      throw const FormatException('Invalid my toilets file');
    }
  }

  Future<void> write(List<MyToilet> places) => _channel.invokeMethod<void>(
    'write',
    jsonEncode({
      'version': 1,
      'places': places.map((place) => place.toJson()).toList(),
    }),
  );
}

final myToiletsStorageProvider = Provider((ref) => const MyToiletsStorage());
final myToiletsAnalyticsProvider = Provider((ref) => Analytics.instance);
final myToiletsProvider = AsyncNotifierProvider<MyToilets, List<MyToilet>>(
  MyToilets.new,
);

class DuplicateMyToilet implements Exception {
  const DuplicateMyToilet();
}

class MyToilets extends AsyncNotifier<List<MyToilet>> {
  Future<void> _pending = Future.value();
  final _random = Random.secure();

  MyToiletsStorage get _storage => ref.read(myToiletsStorageProvider);

  @override
  Future<List<MyToilet>> build() async =>
      List.unmodifiable(await ref.watch(myToiletsStorageProvider).read());

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final result = _pending.then((_) => operation());
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<({MyToilet place, bool created})> add({
    required double latitude,
    required double longitude,
    required String name,
    required String memo,
  }) => _serialize(() async {
    final places = await future;
    final place = _validated(
      id: List.generate(
        16,
        (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join(),
      latitude: latitude,
      longitude: longitude,
      name: name,
      memo: memo,
    );
    for (final existing in places) {
      if (existing.sameContents(place)) {
        return (place: existing, created: false);
      }
    }
    await _commit([place, ...places]);
    ref.read(myToiletsAnalyticsProvider).myToiletAdd();
    return (place: place, created: true);
  });

  Future<MyToilet> edit(MyToilet value) => _serialize(() async {
    final places = await future;
    final index = places.indexWhere((place) => place.id == value.id);
    if (index == -1) throw StateError('Missing my toilet');
    final updated = _validated(
      id: value.id,
      latitude: value.latitude,
      longitude: value.longitude,
      name: value.name,
      memo: value.memo,
    );
    if (places[index].sameContents(updated)) return places[index];
    if (places.any(
      (place) => place.id != updated.id && place.sameContents(updated),
    )) {
      throw const DuplicateMyToilet();
    }
    await _commit([...places]..[index] = updated);
    return updated;
  });

  Future<bool> remove(String id) => _serialize(() async {
    final places = await future;
    final next = places.where((place) => place.id != id).toList();
    if (next.length == places.length) return false;
    await _commit(next);
    ref.read(myToiletsAnalyticsProvider).myToiletDelete();
    return true;
  });

  Future<void> _commit(List<MyToilet> next) async {
    await _storage.write(next);
    state = AsyncData(List.unmodifiable(next));
  }

  MyToilet _validated({
    required String id,
    required double latitude,
    required double longitude,
    required String name,
    required String memo,
  }) {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty ||
        !latitude.isFinite ||
        latitude.abs() > 90 ||
        !longitude.isFinite ||
        longitude.abs() > 180) {
      throw const FormatException('Invalid my toilet');
    }
    return MyToilet(
      id: id,
      latitude: latitude,
      longitude: longitude,
      name: trimmedName,
      memo: memo.trim(),
    );
  }
}
