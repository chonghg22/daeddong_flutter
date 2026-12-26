import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_naver_map/flutter_naver_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:daeddong/core/analytics/analytics.dart';
import 'package:daeddong/core/analytics/umami_client.dart';
import 'package:daeddong/data/models/toilet_model.dart';
import 'package:daeddong/features/map/presentation/first_run_card.dart';

import 'map_harness.dart';

const _lat = 37.33317;
const _lng = 126.80723;

ToiletModel _toilet(
  int seq,
  String name,
  double meters,
  String? open, [
  String? close,
]) => ToiletModel(
  seq: seq,
  name: name,
  latitude: _lat + meters / 111320,
  longitude: _lng,
  openTime: open,
  closeTime: close,
);

final _notOpen = _toilet(1, '미개방인 곳', 0, '미개방');
final _unknown = _toilet(2, '시간 모르는 곳', 193, '정시');
final _open = _toilet(3, '열린 곳', 213, '상시');
final _closed = _toilet(4, '닫힌 곳', 50, '정시', '18:00~20:00');

final _card = find.byType(FirstRunCard);

/// 위치를 허용한 사용자가 앱을 다시 연 상태. 위치는 아직 못 찾았다.
Future<MapHarness> _reopen(
  WidgetTester tester,
  List<ToiletModel> toilets, {
  Widget Function(MapHarness)? app,
}) async {
  final harness = MapHarness(tester, firstLaunch: false)
    ..permission = PermissionStatus.granted;
  harness.repository.toilets = toilets;
  await harness.pump(app: app?.call(harness));
  return harness;
}

Future<void> _locate(MapHarness harness) async {
  harness.geolocator.locate(_lat, _lng);
  await harness.settle();
}

Future<void> _pressMyLocation(MapHarness harness) async {
  await harness.tester.tap(find.byTooltip('내 위치'));
  await harness.settle();
  await _locate(harness);
}

List<Map<String, dynamic>> _record() {
  final sent = <Map<String, dynamic>>[];
  final previous = Analytics.instance;
  addTearDown(() => Analytics.instance = previous);
  Analytics.instance = Analytics(
    client: UmamiClient(
      config: const UmamiConfig(host: 'http://localhost', websiteId: 'w'),
      sessionId: 's',
      userAgent: 'ua',
      sender: (_, body, _) async {
        sent.add(
          (jsonDecode(body) as Map<String, dynamic>)['payload']
              as Map<String, dynamic>,
        );
        return true;
      },
    ),
  );
  return sent;
}

List<Object?> _events(List<Map<String, dynamic>> sent) => [
  for (final event in sent)
    if ('${event['name']}'.startsWith(RegExp('nearby|first_run')))
      '${event['name']} ${jsonEncode(event['data'])}',
];

void main() {
  group('추천', () {
    testWidgets('위치를 찾으면 운영중인 가장 가까운 곳을 첫 실행과 같은 문구로 보여 준다', (tester) async {
      final sent = _record();
      final harness = await _reopen(tester, [
        _notOpen,
        _closed,
        _unknown,
        _open,
      ]);
      expect(_card, findsNothing);
      await _locate(harness);
      expect(find.text('열린 곳'), findsOneWidget);
      expect(find.text('지금 운영중인 가장 가까운 화장실 · 직선거리 약 213 m'), findsOneWidget);
      await tester.tap(find.text('길 안내'));
      await tester.pumpAndSettle();
      expect(find.text('네이버맵'), findsOneWidget);
      expect(find.text('카카오맵'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('안내 닫기'));
      await tester.pump();
      expect(_card, findsNothing);
      expect(_events(sent), [
        'nearby_card {"result":"found"}',
        'nearby_action {"action":"directions"}',
        'nearby_action {"action":"close"}',
      ]);
    });

    testWidgets('운영중인 곳이 없으면 시간 미확인인 곳을 알리며 보여 준다', (tester) async {
      final harness = await _reopen(tester, [_closed, _unknown]);
      await _locate(harness);
      expect(find.text('운영시간 미확인 · 직선거리 약 193 m'), findsOneWidget);
    });

    testWidgets('닫힌 곳뿐이면 추천하지 않고, 넓히면 찾은 곳을 보여 준다', (tester) async {
      final sent = _record();
      final harness = await _reopen(tester, [_notOpen, _closed]);
      await _locate(harness);
      expect(find.text('지금 이용할 수 있는 화장실이 없어요'), findsOneWidget);
      expect(find.text('길 안내'), findsNothing);
      harness.repository.toilets = [_notOpen, _open];
      await tester.tap(find.text('범위 넓히기'));
      await harness.settle();
      expect(harness.repository.requests.last.distance, 1000);
      expect(find.text('열린 곳'), findsOneWidget);
      expect(_events(sent), [
        'nearby_card {"result":"empty"}',
        'nearby_action {"action":"widen"}',
        'nearby_card {"result":"found"}',
      ]);
    });

    testWidgets('떠 있는 동안 닫힌 곳은 앱에 돌아오면 바꾼다', (tester) async {
      final harness = await _reopen(tester, [_closed, _open]);
      harness.now = DateTime(2026, 12, 23, 19);
      await _locate(harness);
      expect(find.text('닫힌 곳'), findsOneWidget);
      harness.now = DateTime(2026, 12, 23, 21);
      await harness.leaveAndReturn();
      expect(find.text('열린 곳'), findsOneWidget);
    });
  });

  group('실행마다 한 번', () {
    testWidgets('닫으면 내 위치를 다시 눌러도 뜨지 않는다', (tester) async {
      final harness = await _reopen(tester, [_open]);
      await _locate(harness);
      await tester.tap(find.byTooltip('안내 닫기'));
      await _pressMyLocation(harness);
      expect(harness.controller.camera.target.latitude, _lat);
      expect(_card, findsNothing);
    });

    testWidgets('손으로 지도를 움직이면 사라지고 다시 뜨지 않는다', (tester) async {
      final harness = await _reopen(tester, [_open]);
      await _locate(harness);
      expect(_card, findsOneWidget);
      await harness.drag(35.1, 129);
      await harness.settle();
      expect(_card, findsNothing);
      await _pressMyLocation(harness);
      expect(_card, findsNothing);
    });

    testWidgets('묶음 핀을 눌러 지도가 옮겨져도 사라진다', (tester) async {
      final harness = await _reopen(tester, [_open]);
      await _locate(harness);
      harness.controller.camera = NCameraPosition(
        target: NLatLng(_lat + 0.002, _lng),
        zoom: 17,
      );
      harness.map.onCameraChange!(NCameraUpdateReason.developer, true);
      harness.map.onCameraIdle!();
      await harness.settle();
      expect(_card, findsNothing);
    });

    for (final close in [true, false]) {
      testWidgets('탭을 오가면 되살아나지 않는다(닫음 $close)', (tester) async {
        late GoRouter router;
        final harness = await _reopen(
          tester,
          [_open],
          app: (harness) {
            router = GoRouter(
              routes: [
                GoRoute(path: '/', builder: (_, _) => harness.screen),
                GoRoute(path: '/other', builder: (_, _) => const SizedBox()),
              ],
            );
            addTearDown(router.dispose);
            return MaterialApp.router(routerConfig: router);
          },
        );
        await _locate(harness);
        expect(_card, findsOneWidget);
        if (close) await tester.tap(find.byTooltip('안내 닫기'));
        router.go('/other');
        await tester.pumpAndSettle();
        router.go('/');
        await harness.settle();
        harness.map.onMapReady!(harness.controller);
        await harness.settle();
        await _locate(harness);
        expect(_card, findsNothing);
      });
    }

    testWidgets('첫 실행에서는 첫 실행 안내를 닫은 뒤에도 뜨지 않는다', (tester) async {
      final sent = _record();
      final harness = MapHarness(tester);
      harness.repository.toilets = [_open];
      await harness.pump();
      await tester.tap(find.text('내 위치로 찾기'));
      await harness.settle();
      await _locate(harness);
      await tester.tap(find.byTooltip('안내 닫기'));
      await _pressMyLocation(harness);
      expect(_card, findsNothing);
      expect(_events(sent).where((e) => '$e'.startsWith('nearby')), isEmpty);
    });
  });

  group('위치', () {
    testWidgets('대략적인 위치만 허용했으면 뜨지 않는다', (tester) async {
      final harness = MapHarness(tester, firstLaunch: false)
        ..geolocator.permission = LocationPermission.whileInUse;
      harness.repository.toilets = [_open];
      await harness.pump();
      await _locate(harness);
      expect(harness.controller.camera.target.latitude, _lat);
      expect(_card, findsNothing);
    });

    testWidgets('위치가 꺼져 있으면 뜨지 않고, 직접 눌러 찾으면 뜬다', (tester) async {
      final harness = MapHarness(tester, firstLaunch: false)
        ..permission = PermissionStatus.granted
        ..geolocator.serviceEnabled = false;
      harness.repository.toilets = [_open];
      await harness.pump();
      expect(_card, findsNothing);
      await _pressMyLocation(harness);
      expect(find.text('열린 곳'), findsOneWidget);
    });

    testWidgets('떠 있을 때 다시 찾다 실패하면 카드를 그대로 둔다', (tester) async {
      final harness = await _reopen(tester, [_open]);
      await _locate(harness);
      await tester.tap(find.byTooltip('내 위치'));
      await tester.pump(const Duration(seconds: 11));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('현재 위치를 확인하지 못했어요.'), findsOneWidget);
      expect(find.text('열린 곳'), findsOneWidget);
    });

    testWidgets('떠 있을 때 멀리 옮겨 가 다시 찾으면 새 위치로 고른다', (tester) async {
      final harness = await _reopen(tester, [_open]);
      await _locate(harness);
      await tester.tap(find.byTooltip('내 위치'));
      await harness.settle();
      harness.repository.toilets = [
        const ToiletModel(
          seq: 9,
          name: '부산',
          latitude: 35.1796,
          longitude: 129.0756,
          openTime: '상시',
        ),
      ];
      harness.geolocator.locate(35.1796, 129.0756);
      await harness.settle();
      expect(find.text('부산'), findsOneWidget);
    });

    testWidgets('내 화장실에 다녀오는 동안 위치를 찾았으면 돌아와 보여 준다', (tester) async {
      final harness = await _reopen(tester, [_open]);
      await harness.visitMyToilet(
        during: () => harness.geolocator.locate(_lat, _lng),
      );
      expect(harness.controller.camera.target.latitude, _lat);
      expect(find.text('열린 곳'), findsOneWidget);
      await harness.visitMyToilet();
      expect(find.text('열린 곳'), findsOneWidget);
    });
  });

  group('다른 안내와 겹치지 않는다', () {
    testWidgets('불러오지 못하면 오류 카드 하나만 뜨고, 다시 시도하면 추천한다', (tester) async {
      final sent = _record();
      final harness = await _reopen(tester, [_open]);
      harness.repository.error = Exception('Failed host lookup');
      await _locate(harness);
      expect(find.text('화장실 정보를 불러오지 못했어요'), findsOneWidget);
      expect(find.text('데이터를 불러오지 못했어요.'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      harness.repository.error = null;
      await tester.tap(find.text('다시 시도'));
      await harness.settle();
      expect(find.text('열린 곳'), findsOneWidget);
      expect(_events(sent), [
        'nearby_card {"result":"error"}',
        'nearby_action {"action":"retry"}',
        'nearby_card {"result":"found"}',
      ]);
    });

    testWidgets('늦게 온 이전 지역의 목록으로는 결과를 말하지 않는다', (tester) async {
      final sent = _record();
      final harness = MapHarness(tester, firstLaunch: false)
        ..permission = PermissionStatus.granted;
      final first = Completer<List<ToiletModel>>();
      final second = Completer<List<ToiletModel>>();
      harness.repository.pending.addAll([first, second]);
      await harness.pump();
      await _locate(harness);
      first.complete(const []);
      await harness.settle();
      expect(find.text('근처 화장실을 찾는 중이에요'), findsOneWidget);
      expect(_events(sent), isEmpty);
      second.complete([_open]);
      await harness.settle();
      expect(find.text('열린 곳'), findsOneWidget);
    });

    testWidgets('필터를 켜면 그 안에서 고르고, 없으면 카드 하나로 안내한다', (tester) async {
      final sent = _record();
      final harness = await _reopen(tester, [_closed, _unknown]);
      await _locate(harness);
      await tester.tap(find.text('운영중'));
      await harness.settle();
      expect(_card, findsOneWidget);
      expect(find.text('운영중으로 확인된 화장실이 없어요'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      await tester.tap(find.text('필터 해제'));
      await harness.settle();
      expect(find.text('시간 모르는 곳'), findsOneWidget);

      await tester.tap(find.text('운영중'));
      await harness.settle();
      await tester.tap(find.text('시간 미확인 1곳도 보기'));
      await harness.settle();
      expect(_card, findsNothing);
      expect(find.text('시간 미확인 1곳을 보고 있어요'), findsOneWidget);
      expect(_events(sent), [
        'nearby_card {"result":"found"}',
        'nearby_card {"result":"empty"}',
        'nearby_action {"action":"clear_filter"}',
        'nearby_action {"action":"show_unknown"}',
      ]);
    });
  });

  for (final (size, scale) in const [
    (Size(640, 360), 1.0),
    (Size(640, 360), 2.0),
    (Size(320, 568), 2.0),
  ]) {
    testWidgets('${size.width.toInt()}x${size.height.toInt()} 글꼴 $scale배에서 '
        '버튼을 바로 누를 수 있다', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final harness = await _reopen(tester, [_open], app: (h) => h.shell);
      await _locate(harness);
      expect(find.text('길 안내').hitTestable(), findsOneWidget);
      expect(find.text('화장실 정보').hitTestable(), findsOneWidget);
      expect(find.byTooltip('내 위치').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
