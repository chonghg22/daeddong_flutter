import 'dart:math';

/// 두 좌표 사이의 직선거리(m).
double distanceMeters(double lat1, double lng1, double lat2, double lng2) {
  const rad = pi / 180;
  final a =
      pow(sin((lat2 - lat1) * rad / 2), 2) +
      cos(lat1 * rad) * cos(lat2 * rad) * pow(sin((lng2 - lng1) * rad / 2), 2);
  return 12742000 * asin(sqrt(a));
}

/// 시군구 경계. GeoJSON Polygon / MultiPolygon 한 개.
class Boundary {
  /// 고리마다 [경도, 위도] 목록. 구멍도 고리로 두고 홀짝 규칙으로 판정한다.
  final List<List<List<double>>> rings;

  Boundary(this.rings);

  factory Boundary.fromGeometry(Map<String, dynamic> geometry) {
    final coordinates = geometry['coordinates'] as List;
    final polygons = geometry['type'] == 'MultiPolygon'
        ? coordinates
        : [coordinates];
    return Boundary([
      for (final polygon in polygons)
        for (final ring in polygon as List)
          [
            for (final p in ring as List)
              [(p[0] as num).toDouble(), (p[1] as num).toDouble()],
          ],
    ]);
  }

  bool contains(double lat, double lng) {
    var inside = false;
    for (final ring in rings) {
      for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
        final a = ring[i], b = ring[j];
        if ((a[1] > lat) != (b[1] > lat) &&
            lng < (b[0] - a[0]) * (lat - a[1]) / (b[1] - a[1]) + a[0]) {
          inside = !inside;
        }
      }
    }
    return inside;
  }

  /// 경계 안이면 0, 밖이면 경계선까지의 거리(m).
  double metersOutside(double lat, double lng) {
    if (contains(lat, lng)) return 0;
    final kx = 111320 * cos(lat * pi / 180);
    const ky = 110574.0;
    var best = double.infinity;
    for (final ring in rings) {
      for (var i = 1; i < ring.length; i++) {
        final ax = (ring[i - 1][0] - lng) * kx,
            ay = (ring[i - 1][1] - lat) * ky;
        final bx = (ring[i][0] - lng) * kx, by = (ring[i][1] - lat) * ky;
        final dx = bx - ax, dy = by - ay;
        final length = dx * dx + dy * dy;
        final t = length == 0
            ? 0.0
            : (-(ax * dx + ay * dy) / length).clamp(0.0, 1.0);
        final x = ax + t * dx, y = ay + t * dy;
        best = min(best, sqrt(x * x + y * y));
      }
    }
    return best;
  }
}
