import 'dart:math' as math;

import 'package:daeddong/data/models/toilet_model.dart';

/// 지도에 한 번에 올리는 마커 최대 개수.
/// 도심 줌아웃(반경 2km)에서 수백 건이 한꺼번에 올라가 메인 스레드가
/// 막히는 것(ANR)을 막는다. 화면 중심에서 가까운 순으로 자른다.
const int kMaxMarkers = 300;

/// 마커 id. seq 가 없으면 좌표로 만든다(매번 랜덤 id 를 쓰면 차분 갱신이 안 됨).
String markerIdFor(ToiletModel t) {
  if (t.seq != null) return 'toilet_${t.seq}';
  return 'toilet_${t.latitude!.toStringAsFixed(6)}_${t.longitude!.toStringAsFixed(6)}';
}

/// 유효한 좌표가 있는 화장실을 중심에서 가까운 [maxCount] 개로 제한한다.
/// 결과는 id 기준으로 중복이 제거된 Map.
Map<String, ToiletModel> selectMarkerTargets(
  List<ToiletModel> toilets, {
  required double centerLat,
  required double centerLng,
  int maxCount = kMaxMarkers,
}) {
  final valid = toilets.where((t) {
    final lat = t.latitude;
    final lng = t.longitude;
    return lat != null &&
        lng != null &&
        lat >= -90 &&
        lat <= 90 &&
        lng >= -180 &&
        lng <= 180;
  }).toList();

  if (valid.length > maxCount) {
    // 위도 1도 ≈ 경도 1도·cos(lat). 정렬용이므로 근사 거리로 충분하다.
    final cosLat = math.cos(centerLat * math.pi / 180);
    double dist2(ToiletModel t) {
      final dy = t.latitude! - centerLat;
      final dx = (t.longitude! - centerLng) * cosLat;
      return dx * dx + dy * dy;
    }

    valid.sort((a, b) => dist2(a).compareTo(dist2(b)));
  }

  final result = <String, ToiletModel>{};
  for (final t in valid) {
    if (result.length >= maxCount) break;
    result.putIfAbsent(markerIdFor(t), () => t);
  }
  return result;
}

/// 현재 지도에 있는 마커와 원하는 마커의 차이.
class MarkerDiff {
  /// 지도에서 지울 마커 id.
  final Set<String> toRemove;

  /// 새로 올릴 마커 id.
  final Set<String> toAdd;

  /// 지울 것이 많으면 개별 삭제(채널 호출 N 번) 대신 전체 삭제 후 다시 올린다.
  final bool clearAll;

  const MarkerDiff({
    required this.toRemove,
    required this.toAdd,
    required this.clearAll,
  });

  bool get isEmpty => toRemove.isEmpty && toAdd.isEmpty;
}

/// [current] 를 [next] 로 바꾸는 데 필요한 변경을 계산한다.
/// 같은 id 라도 좌표가 바뀌었으면 지우고 다시 올린다.
MarkerDiff diffMarkers(
  Map<String, ToiletModel> current,
  Map<String, ToiletModel> next, {
  int clearThreshold = 100,
}) {
  final toRemove = <String>{};
  final toAdd = <String>{};

  for (final entry in current.entries) {
    final n = next[entry.key];
    if (n == null) {
      toRemove.add(entry.key);
    } else if (n.latitude != entry.value.latitude ||
        n.longitude != entry.value.longitude) {
      toRemove.add(entry.key);
      toAdd.add(entry.key);
    }
  }
  for (final id in next.keys) {
    if (!current.containsKey(id)) toAdd.add(id);
  }

  final clearAll = toRemove.length > clearThreshold &&
      toRemove.length >= current.length ~/ 2;
  if (clearAll) {
    return MarkerDiff(
      toRemove: current.keys.toSet(),
      toAdd: next.keys.toSet(),
      clearAll: true,
    );
  }
  return MarkerDiff(toRemove: toRemove, toAdd: toAdd, clearAll: false);
}
