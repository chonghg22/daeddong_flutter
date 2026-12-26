import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import 'package:daeddong/core/analytics/analytics.dart';
import 'package:daeddong/core/utils/opening_hours.dart';
import 'package:daeddong/data/models/toilet_model.dart';
import 'package:daeddong/features/map/presentation/first_run_card.dart';
import 'package:daeddong/features/map/providers/map_provider.dart';

typedef NearbyPick = ({
  ToiletModel toilet,
  double meters,
  OperatingStatus status,
});

/// 지금 닫힌 것으로 확인된 곳은 뒤로 미루고 가장 가까운 곳을 고른다.
NearbyPick? pickNearby(
  Iterable<ToiletModel> toilets, {
  required double latitude,
  required double longitude,
  required DateTime now,
}) {
  NearbyPick? usable;
  NearbyPick? closed;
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
    final pick = (
      toilet: toilet,
      meters: Geolocator.distanceBetween(latitude, longitude, lat, lng),
      status: OpeningHours.of(toilet).statusAt(now),
    );
    if (pick.status == OperatingStatus.closed) {
      if (closed == null || pick.meters < closed.meters) closed = pick;
    } else if (usable == null || pick.meters < usable.meters) {
      usable = pick;
    }
  }
  return usable ?? closed;
}

String distanceLabel(double meters) => meters.round() < 1000
    ? '${meters.round()} m'
    : '${(meters / 1000).toStringAsFixed(1)} km';

/// 두 번째 실행부터 현재 위치를 찾은 뒤 보여 주는 카드.
///
/// 첫 실행 카드와 모양은 같고, 측정 이벤트(`nearby_card`, `nearby_action`)만 따로 쓴다.
/// 위치마다 새로 세도록 [origin] 을 key 로 준다.
class NearbyReturnCard extends StatefulWidget {
  const NearbyReturnCard({
    super.key,
    required this.origin,
    required this.state,
    required this.radius,
    required this.onDirections,
    required this.onInfo,
    required this.onRetry,
    required this.onClearFilter,
    required this.onClose,
    this.onWiden,
    this.now = DateTime.now,
  });

  final ({double latitude, double longitude}) origin;
  final MapState state;

  /// 이번에 찾은 반경(m).
  final double radius;
  final ValueChanged<ToiletModel> onDirections;
  final ValueChanged<ToiletModel> onInfo;
  final VoidCallback onRetry;
  final VoidCallback onClearFilter;
  final VoidCallback onClose;

  /// 더 넓힐 수 없으면 null.
  final VoidCallback? onWiden;
  final DateTime Function() now;

  @override
  State<NearbyReturnCard> createState() => _NearbyReturnCardState();
}

class _NearbyReturnCardState extends State<NearbyReturnCard> {
  final _reported = <String>{};

  void _report(String result) {
    if (_reported.add(result)) Analytics.instance.nearbyCard(result);
  }

  VoidCallback _act(String action, VoidCallback run) => () {
    Analytics.instance.nearbyAction(action);
    run();
  };

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final origin = widget.origin;
    final center = state.loadedCenter;
    final close = _act('close', widget.onClose);

    if (state.isLoading ||
        center == null ||
        Geolocator.distanceBetween(
              origin.latitude,
              origin.longitude,
              center.latitude,
              center.longitude,
            ) >
            25) {
      return FirstRunCard(
        icon: Icons.wc_rounded,
        title: '근처 화장실을 찾는 중이에요',
        description: '현재 위치 주변의 화장실 정보를 불러오고 있어요.',
        loading: true,
        onClose: widget.onClose,
      );
    }

    if (state.error != null) {
      _report('error');
      return FirstRunCard(
        icon: Icons.cloud_off_outlined,
        title: '화장실 정보를 불러오지 못했어요',
        description: '연결을 확인하고 다시 시도해 주세요.',
        primaryLabel: '다시 시도',
        primaryIcon: Icons.refresh,
        onPrimary: widget.onRetry,
        onClose: close,
      );
    }

    final pick = pickNearby(
      state.filteredToiletList,
      latitude: origin.latitude,
      longitude: origin.longitude,
      now: widget.now(),
    );
    if (pick == null) {
      _report('empty');
      final radius = distanceLabel(widget.radius);
      if (state.filterState.hasAnyFilter) {
        return FirstRunCard(
          icon: Icons.search_off_rounded,
          title: '$radius 안에 필터에 맞는 화장실이 없어요',
          description: '필터를 해제하면 다른 화장실을 볼 수 있어요.',
          primaryLabel: '필터 해제',
          primaryIcon: Icons.filter_alt_off_outlined,
          onPrimary: _act('clear_filter', widget.onClearFilter),
          onClose: close,
        );
      }
      final widen = widget.onWiden;
      return FirstRunCard(
        icon: Icons.search_off_rounded,
        title: '$radius 안에 등록된 화장실이 없어요',
        description: widen == null
            ? '아는 곳이 있다면 아래 “내 화장실”에 저장해 두세요.'
            : '조금 더 멀리 있는 화장실을 찾아볼까요?',
        primaryLabel: widen == null ? null : '범위 넓히기',
        primaryIcon: Icons.zoom_out_map,
        onPrimary: widen == null ? null : _act('widen', widen),
        onClose: close,
      );
    }

    _report('found');
    final name = pick.toilet.name?.trim() ?? '';
    final status = switch (pick.status) {
      OperatingStatus.open => '지금 운영중',
      OperatingStatus.closed => '지금은 운영시간이 아니에요',
      OperatingStatus.unknown => '시간 미확인',
    };
    return FirstRunCard(
      icon: Icons.wc_rounded,
      title: name.isEmpty ? '가까운 화장실' : name,
      description: '$status · 직선거리 약 ${distanceLabel(pick.meters)}',
      primaryLabel: '길 안내',
      primaryIcon: Icons.directions_outlined,
      onPrimary: _act('directions', () => widget.onDirections(pick.toilet)),
      secondaryLabel: '화장실 정보',
      onSecondary: _act('info', () => widget.onInfo(pick.toilet)),
      onClose: close,
    );
  }
}
