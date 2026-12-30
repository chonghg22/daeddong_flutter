import 'package:flutter_naver_map/flutter_naver_map.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daeddong/data/models/toilet_model.dart';

import 'map_harness.dart';

const _lat = 37.33317;
const _lng = 126.80723;

/// 시험 위치에서 북쪽으로 약 [meters] 떨어진 화장실.
ToiletModel _toilet(int seq, String name, double meters, String? open) =>
    ToiletModel(
      seq: seq,
      name: name,
      latitude: _lat + meters / 111320,
      longitude: _lng,
      openTime: open,
      openYn: 'Y',
    );

final _notOpen = _toilet(1, '안산세관', 0, '미개방');
final _unknown = _toilet(2, '시간 모르는 곳', 193, '정시');
final _open = _toilet(3, '열린 곳', 213, '상시');

/// 앱을 처음 켜고 "내 위치로 찾기"를 눌러 위치를 잡은 상태.
Future<MapHarness> _findNearby(
  WidgetTester tester,
  List<ToiletModel> toilets,
) async {
  final harness = MapHarness(tester);
  harness.repository.toilets = toilets;
  await harness.pump();
  await tester.tap(find.text('내 위치로 찾기'));
  await harness.settle();
  harness.geolocator.locate(_lat, _lng);
  await harness.settle();
  expect(harness.repository.requests.last.lat, _lat);
  return harness;
}

void main() {
  testWidgets('미개방이 더 가까워도 운영중인 곳을 추천한다', (tester) async {
    await _findNearby(tester, [_notOpen, _unknown, _open]);
    expect(find.text('열린 곳'), findsOneWidget);
    expect(find.text('지금 운영중인 가장 가까운 화장실 · 직선거리 약 213 m'), findsOneWidget);
    expect(find.text('안산세관'), findsNothing);
  });

  testWidgets('운영중인 곳이 없으면 미확인인 곳을 미확인이라고 알리며 추천한다', (tester) async {
    await _findNearby(tester, [_notOpen, _unknown]);
    expect(find.text('시간 모르는 곳'), findsOneWidget);
    expect(find.text('운영시간 미확인 · 직선거리 약 193 m'), findsOneWidget);
  });

  testWidgets('모두 미개방이면 추천하지 않고 범위를 넓힐 수 있다', (tester) async {
    final harness = await _findNearby(tester, [_notOpen]);
    expect(find.text('지금 이용할 수 있는 화장실이 없어요'), findsOneWidget);
    expect(find.text('길 안내'), findsNothing);

    harness.repository.toilets = [_notOpen, _open];
    await tester.tap(find.text('범위 넓히기'));
    await harness.settle();
    expect(harness.repository.requests.last.distance, 1000);
    expect(find.text('열린 곳'), findsOneWidget);
  });

  testWidgets('0건이면 이 범위에 없다고 안내한다', (tester) async {
    await _findNearby(tester, const []);
    expect(find.text('이 범위에 화장실이 없어요'), findsOneWidget);
    expect(find.text('범위 넓히기'), findsOneWidget);
  });

  testWidgets('묶음 핀을 눌러 지도가 옮겨지면 끝없이 찾는 중으로 남지 않는다', (tester) async {
    final harness = await _findNearby(tester, [_open]);
    harness.controller.camera = const NCameraPosition(
      target: NLatLng(_lat + 0.002, _lng),
      zoom: 17,
    );
    harness.map.onCameraChange!(NCameraUpdateReason.developer, true);
    harness.map.onCameraIdle!();
    await harness.settle();
    expect(find.text('근처 화장실을 찾는 중이에요'), findsNothing);
    expect(find.text('지도에서 화장실 찾기'), findsOneWidget);
  });
}
