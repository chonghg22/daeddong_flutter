import 'package:geolocator/geolocator.dart';

import 'package:daeddong/core/utils/opening_hours.dart';
import 'package:daeddong/data/models/toilet_model.dart';

/// 첫 실행 카드가 추천할 화장실.
typedef FirstRunPick = ({
  ToiletModel toilet,
  double meters,
  OperatingStatus status,
});

/// 지금 갈 만한 가장 가까운 화장실. 없으면 null.
///
/// 운영중인 곳을 먼저 고르고, 없으면 시간 미확인인 곳을 고른다. 지금 닫힌 곳
/// (운영종료·미개방)은 가까워도 추천하지 않는다.
FirstRunPick? pickFirstRunToilet(
  List<ToiletModel> toilets, {
  required double latitude,
  required double longitude,
  required DateTime now,
}) {
  FirstRunPick? open;
  FirstRunPick? unknown;
  for (final toilet in toilets) {
    final lat = toilet.latitude;
    final lng = toilet.longitude;
    if (lat == null ||
        lng == null ||
        !lat.isFinite ||
        !lng.isFinite ||
        lat.abs() > 90 ||
        lng.abs() > 180 ||
        (lat == 0 && lng == 0)) {
      continue;
    }
    final status = OpeningHours.of(toilet).statusAt(now);
    if (status == OperatingStatus.closed) continue;
    final best = status == OperatingStatus.open ? open : unknown;
    final meters = Geolocator.distanceBetween(latitude, longitude, lat, lng);
    if (best != null && best.meters <= meters) continue;
    final pick = (toilet: toilet, meters: meters, status: status);
    if (status == OperatingStatus.open) {
      open = pick;
    } else {
      unknown = pick;
    }
  }
  return open ?? unknown;
}
