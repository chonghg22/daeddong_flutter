import 'package:flutter/material.dart';
import 'package:flutter_naver_map/flutter_naver_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:daeddong/core/constants/app_constants.dart';
import 'package:daeddong/data/models/toilet_model.dart';
import 'package:daeddong/features/map/presentation/first_run_card.dart';

import 'map_harness.dart';

const _here = NLatLng(37.33317, 126.80723);
const _jeju = NCameraPosition(
  target: NLatLng(33.4996, 126.5312),
  zoom: 12.5,
  bearing: 30,
);

const _open = ToiletModel(
  seq: 1,
  name: '열린 곳',
  latitude: 37.3335,
  longitude: 126.80723,
  openTime: '상시',
);

final _card = find.byType(FirstRunCard);

/// 앱처럼 지도와 즐겨찾기 탭을 오간다. 지도 화면은 돌아올 때마다 새로 만들어진다.
class _Tabs {
  _Tabs(this.tester, {bool firstLaunch = false})
    : harness = MapHarness(tester, firstLaunch: firstLaunch) {
    harness.repository.toilets = const [_open];
  }

  final WidgetTester tester;
  final MapHarness harness;
  late final GoRouter _router;

  NCameraPosition get camera => harness.controller.camera;
  int get searches => harness.geolocator.positionRequests;

  Future<void> start() async {
    _router = GoRouter(
      routes: [
        ShellRoute(
          builder: (_, _, child) => Scaffold(body: child),
          routes: [
            GoRoute(path: '/', builder: (_, _) => harness.screen),
            GoRoute(path: '/favorites', builder: (_, _) => const SizedBox()),
          ],
        ),
      ],
    );
    addTearDown(_router.dispose);
    await harness.pump(app: MaterialApp.router(routerConfig: _router));
  }

  Future<void> leave() async {
    _router.go('/favorites');
    await tester.pumpAndSettle();
  }

  Future<void> back() async {
    _router.go('/');
    await harness.settle();
    await harness.mapReady();
  }

  Future<void> locate([NLatLng at = _here]) async {
    harness.geolocator.locate(at.latitude, at.longitude);
    await harness.settle();
  }

  /// 손으로 제주까지 옮기고 축소한다.
  Future<void> browseJeju() async {
    harness.controller.camera = _jeju;
    harness.map.onCameraChange!(NCameraUpdateReason.gesture, false);
    harness.map.onCameraIdle!();
    await harness.settle();
  }
}

void main() {
  testWidgets('위치를 허용하지 않아도 보던 곳, 확대 정도, 필터가 그대로다', (tester) async {
    final tabs = _Tabs(tester);
    await tabs.start();
    await tabs.browseJeju();
    await tester.tap(find.text('24시간'));
    await tester.pump();
    await tabs.leave();
    await tabs.back();

    expect(tabs.camera, _jeju);
    final request = tabs.harness.repository.requests.last;
    expect((request.lat, request.lng), (33.4996, 126.5312));
    expect(request.distance, 2000);
    expect(tabs.harness.controller.markers, {'toilet_1'});
    expect(
      tester.getSemantics(find.text('24시간')),
      isSemantics(isSelected: true),
    );

    // 한 번 더 다녀와도 같다.
    await tabs.leave();
    await tabs.back();
    expect(tabs.camera, _jeju);
  });

  testWidgets('지도가 멈추기 전이나 준비되기 전에 떠나도 보던 곳으로 돌아온다', (tester) async {
    final tabs = _Tabs(tester);
    await tabs.start();
    tabs.harness.controller.camera = _jeju;
    tabs.harness.map.onCameraChange!(NCameraUpdateReason.gesture, false);
    await tabs.leave();
    tabs._router.go('/');
    await tester.pump();
    await tabs.leave();
    await tabs.back();
    expect(tabs.camera, _jeju);
  });

  for (final approximate in [false, true]) {
    testWidgets('위치를 허용했어도 탭만 오가면 옮기지 않는다(대략 $approximate)', (tester) async {
      final tabs = _Tabs(tester);
      if (approximate) {
        tabs.harness.geolocator.permission = LocationPermission.whileInUse;
      } else {
        tabs.harness.permission = PermissionStatus.granted;
      }
      await tabs.start();
      await tabs.locate();
      expect(tabs.camera.target, _here);
      await tabs.browseJeju();
      final searches = tabs.searches;
      await tabs.leave();
      await tabs.back();
      await tabs.locate();
      expect(tabs.searches, searches);
      expect(tabs.camera, _jeju);
      expect(_card, findsNothing);

      // 직접 누르면 지금처럼 찾는다.
      await tester.tap(find.byTooltip('내 위치'));
      await tabs.harness.settle();
      await tabs.locate();
      expect(tabs.camera.target, _here);
    });
  }

  testWidgets('위치를 찾기 전에 다녀오면 돌아와 이어서 찾는다', (tester) async {
    final tabs = _Tabs(tester)..harness.permission = PermissionStatus.granted;
    await tabs.start();
    await tabs.leave();
    await tabs.back();
    await tabs.locate();
    expect(tabs.camera.target, _here);
    expect(find.text('열린 곳'), findsOneWidget);
  });

  testWidgets('찾는 동안 지도를 움직이고 다녀오면 옮기지 않는다', (tester) async {
    final tabs = _Tabs(tester)..harness.permission = PermissionStatus.granted;
    await tabs.start();
    await tabs.browseJeju();
    await tabs.leave();
    await tabs.back();
    await tabs.locate();
    expect(tabs.camera, _jeju);
    expect(_card, findsNothing);
  });

  group('즐겨찾기에서 앱을 떠났다가 지도로 오면', () {
    for (final (minutes, moves) in [(4, false), (6, false), (31, true)]) {
      testWidgets('$minutes분: ${moves ? '새로 연 것처럼 찾는다' : '보던 곳 그대로다'}', (
        tester,
      ) async {
        final tabs = _Tabs(tester)
          ..harness.permission = PermissionStatus.granted;
        await tabs.start();
        await tabs.locate();
        await tabs.browseJeju();
        await tabs.leave();
        await tabs.harness.goAway(Duration(minutes: minutes));
        await tabs.back();
        await tabs.locate();
        expect(tabs.camera.target, moves ? _here : _jeju.target);
        expect(_card, moves ? findsOneWidget : findsNothing);
      });
    }
  });

  testWidgets('돌아와 다시 찾는 중에 탭을 다녀와도 새 위치로 옮긴다', (tester) async {
    final tabs = _Tabs(tester)..harness.permission = PermissionStatus.granted;
    await tabs.start();
    await tabs.locate();
    await tabs.harness.goAway(const Duration(minutes: 6));
    await tabs.leave();
    await tabs.back();
    const busan = NLatLng(35.1796, 129.0756);
    await tabs.locate(busan);
    expect(tabs.camera.target, busan);
    expect(_card, findsNothing);
  });

  testWidgets('다시 찾는 카드를 닫고 다녀오면 옮기지 않는다', (tester) async {
    final tabs = _Tabs(tester)..harness.permission = PermissionStatus.granted;
    await tabs.start();
    await tabs.locate();
    await tabs.harness.goAway(const Duration(minutes: 31));
    await tester.tap(find.byTooltip('안내 닫기'));
    await tabs.leave();
    await tabs.back();
    await tabs.locate(const NLatLng(35.1796, 129.0756));
    expect(tabs.camera.target, _here);
    expect(_card, findsNothing);
  });

  testWidgets('새로 켜면 예전처럼 서울시청에서 시작한다', (tester) async {
    final tabs = _Tabs(tester);
    await tabs.start();
    expect(
      tabs.harness.map.options.initialCameraPosition,
      const NCameraPosition(
        target: NLatLng(AppConstants.defaultLat, AppConstants.defaultLng),
        zoom: 15,
      ),
    );
  });
}
