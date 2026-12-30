import 'dart:convert';
import 'dart:io';

import 'address.dart';
import 'geo.dart';

enum Precision {
  road('도로명주소 일치'),
  lot('지번 일치'),
  neighbor('같은 길의 이웃 번호');

  final String label;
  const Precision(this.label);
}

typedef Located = ({double lat, double lng, Precision precision});

/// 두 자료의 좌표가 이보다 다르면 어느 쪽도 믿지 않는다.
const sourceToleranceMeters = 200.0;

/// 출입구 자료를 먼저 쓰고, 상가 자료와 크게 다른지 함께 본다.
({Located? located, bool conflict}) chooseLocated(
  Located? entrance,
  Located? building,
) {
  if (entrance?.precision != Precision.road) {
    // 이웃 번호로 어림한 출입구보다 상가 자료의 일치가 낫다.
    return (located: building ?? entrance, conflict: false);
  }
  final conflict =
      building?.precision == Precision.road &&
      distanceMeters(entrance!.lat, entrance.lng, building!.lat, building.lng) >
          sourceToleranceMeters;
  return (located: entrance, conflict: conflict);
}

/// 주소별 건물 좌표. 여러 점이 흩어진 주소는 쓰지 않는다.
class AddressPoints {
  final _roads = <AddressKey, (double, double)>{};
  final _lots = <AddressKey, (double, double)>{};
  final _byRoad = <(String, String), List<AddressKey>>{};
  final _byVillage = <(String?, String), List<(double, double)>>{};

  int get length => _roads.length + _lots.length;

  void addRoad(AddressKey key, double lat, double lng) {
    if (_roads.containsKey(key)) return;
    _roads[key] = (lat, lng);
    _byRoad.putIfAbsent((key.region, key.name), () => []).add(key);
  }

  void addLot(AddressKey key, double lat, double lng) {
    if (_lots.containsKey(key)) return;
    _lots[key] = (lat, lng);
    final village = key.name.replaceFirst(RegExp(r'산$'), '');
    _byVillage.putIfAbsent((key.region, village), () => []).add((lat, lng));
  }

  /// 주소의 동·리에 있는 가장 가까운 건물까지의 거리.
  ///
  /// 동·리를 알 수 없거나 그곳에 아는 건물이 없으면 null.
  double? metersFromVillage(
    double lat,
    double lng,
    String road,
    String lot, {
    String? fallbackRegion,
  }) {
    final region = regionOf(road) ?? regionOf(lot) ?? fallbackRegion;
    final village = villageOf(lot) ?? villageInRoad(road);
    double? nearest;
    for (final (y, x)
        in _byVillage[(region, village ?? '')] ?? const <(double, double)>[]) {
      final meters = distanceMeters(lat, lng, y, x);
      if (nearest == null || meters < nearest) nearest = meters;
    }
    return nearest;
  }

  /// 도로명, 지번, 같은 길의 가까운 번호 순으로 찾는다.
  ///
  /// 주소에 시도가 빠져 있으면 [fallbackRegion] 을 쓴다.
  Located? locate(String road, String lot, {String? fallbackRegion}) {
    final region = regionOf(road) ?? regionOf(lot) ?? fallbackRegion;
    final roadKey = roadKeyOf(road, region) ?? roadKeyOf(lot, region);
    final lotKey = lotKeyOf(lot, region) ?? lotKeyOf(road, region);
    Located at((double, double) p, Precision precision) =>
        (lat: p.$1, lng: p.$2, precision: precision);

    final byRoad = _roads[roadKey];
    if (byRoad != null) return at(byRoad, Precision.road);
    final byLot = _lots[lotKey];
    if (byLot != null) return at(byLot, Precision.lot);
    if (roadKey == null) return null;

    AddressKey? best;
    var bestScore = 1 << 30;
    for (final key
        in _byRoad[(roadKey.region, roadKey.name)] ?? const <AddressKey>[]) {
      final gap = (key.main - roadKey.main).abs();
      if (gap > 4) continue;
      // 같은 쪽(홀짝이 같은 번호)을 먼저 본다.
      final subGap = (key.sub - roadKey.sub).abs();
      final score =
          (gap.isOdd ? 100000 : 0) + gap * 1000 + (subGap > 999 ? 999 : subGap);
      if (score < bestScore) (best, bestScore) = (key, score);
    }
    return best == null ? null : at(_roads[best]!, Precision.neighbor);
  }

  /// build_points.dart 가 만든 파일을 읽는다.
  static Future<AddressPoints> read(File file) async {
    final points = AddressPoints();
    final lines = file
        .openRead()
        .transform(utf8.decoder)
        .transform(const LineSplitter());
    await for (final line in lines) {
      final [kind, region, name, main, sub, lat, lng] = line.split('\t');
      final key = (
        region: region,
        name: name,
        main: int.parse(main),
        sub: int.parse(sub),
      );
      (kind == 'R' ? points.addRoad : points.addLot)(
        key,
        double.parse(lat),
        double.parse(lng),
      );
    }
    return points;
  }
}
