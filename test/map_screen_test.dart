import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:daeddong/data/models/toilet_model.dart';

import 'map_harness.dart';

const _toilet = ToiletModel(
  seq: 1,
  name: '열린 곳',
  address: '서울특별시 중구 세종대로 110 (태평로1가) 서울광장 지하 1층',
  latitude: 37.5666,
  longitude: 126.978,
  openTime: '상시',
  babyYn: 'Y',
  unusualYn: 'Y',
  cctvYn: 'Y',
  alarmYn: 'Y',
);

/// 작은 화면에 [scale] 배 글꼴.
void _useScreen(WidgetTester tester, Size size, [double scale = 1]) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void main() {
  group('위치', () {
    testWidgets('위치 서비스가 꺼져 있으면 버튼을 눌렀을 때 켜는 팝업까지 간다', (tester) async {
      final harness = MapHarness(tester, firstLaunch: false)
        ..permission = PermissionStatus.granted
        ..geolocator.serviceEnabled = false;
      await harness.pump();
      // 앱을 켤 때는 팝업을 띄우지 않는다.
      expect(harness.geolocator.positionRequests, 0);

      await tester.tap(find.byTooltip('내 위치'));
      await harness.settle();
      expect(harness.geolocator.positionRequests, 1);
      harness.geolocator.locate(35.1796, 129.0756);
      await harness.settle();
      expect(harness.controller.camera.target.latitude, 35.1796);
    });

    testWidgets('첫 실행 카드에서도 위치를 켤 수 있다', (tester) async {
      final harness = MapHarness(tester)..geolocator.serviceEnabled = false;
      await harness.pump();
      await tester.tap(find.text('내 위치로 찾기'));
      await harness.settle();
      expect(harness.geolocator.positionRequests, 1);
      harness.geolocator.locate(35.1796, 129.0756);
      await harness.settle();
      expect(harness.controller.camera.target.latitude, 35.1796);
    });

    testWidgets('영구 거부면 설정을 열고, 허용하고 돌아오면 위치를 찾는다', (tester) async {
      final harness = MapHarness(tester, firstLaunch: false)
        ..permission = PermissionStatus.permanentlyDenied;
      await harness.pump();
      await tester.tap(find.byTooltip('내 위치'));
      await harness.settle();
      expect(harness.settingsOpened, 1);
      expect(harness.geolocator.positionRequests, 0);

      harness.permission = PermissionStatus.granted;
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await harness.settle();
      expect(harness.geolocator.positionRequests, 1);
      harness.geolocator.locate(35.1796, 129.0756);
      await harness.settle();
      expect(harness.controller.camera.target.latitude, 35.1796);
    });

    // permission_handler 는 대략적인 위치만 허용해도 거부로 알려 준다.
    testWidgets('대략적인 위치만 허용하면 근처로 옮기되 거리는 추천하지 않는다', (tester) async {
      final harness = MapHarness(tester)
        ..permissionAfterRequest = PermissionStatus.denied
        ..geolocatorAfterRequest = LocationPermission.whileInUse;
      harness.repository.toilets = [_toilet];
      await harness.pump();
      await tester.tap(find.text('내 위치로 찾기'));
      await harness.settle();
      harness.geolocator.locate(35.1796, 129.0756);
      await harness.settle();
      expect(harness.controller.camera.target.latitude, 35.1796);
      expect(find.text('지도에서 화장실 찾기'), findsOneWidget);
      expect(find.textContaining('직선거리'), findsNothing);
    });

    testWidgets('대략적인 위치에서 더 묻지 못해도 설정을 열지 않고 옮긴다', (tester) async {
      final harness = MapHarness(tester, firstLaunch: false)
        ..permission = PermissionStatus.permanentlyDenied
        ..permissionAfterRequest = PermissionStatus.permanentlyDenied
        ..geolocatorAfterRequest = LocationPermission.whileInUse
        ..geolocator.permission = LocationPermission.whileInUse;
      await harness.pump();
      harness.geolocator.locate(37.5, 127);
      await harness.settle();
      await tester.tap(find.byTooltip('내 위치'));
      await harness.settle();
      harness.geolocator.locate(35.1796, 129.0756);
      await harness.settle();
      expect(harness.settingsOpened, 0);
      expect(harness.controller.camera.target.latitude, 35.1796);
    });

    testWidgets('위치를 찾는 동안 지도를 옮기면 되돌리지 않는다', (tester) async {
      final harness = MapHarness(tester, firstLaunch: false)
        ..permission = PermissionStatus.granted;
      await harness.pump();
      expect(harness.geolocator.positionRequests, 1);

      await harness.drag(35.1796, 129.0756);
      await harness.settle();
      harness.geolocator.locate(37.33317, 126.80723);
      await harness.settle();
      expect(harness.controller.camera.target.latitude, 35.1796);
    });
  });

  group('내 화장실 화면에 다녀오기', () {
    testWidgets('옮긴 직후 다녀와도 옮긴 곳을 불러온다', (tester) async {
      final harness = MapHarness(tester, firstLaunch: false);
      await harness.pump();
      await harness.drag(35.1796, 129.0756);
      await harness.visitMyToilet();
      expect(harness.repository.requests.last.lat, 35.1796);
    });

    testWidgets('옮기지 않았으면 다시 불러오지 않는다', (tester) async {
      final harness = MapHarness(tester, firstLaunch: false);
      await harness.pump();
      final before = harness.repository.requests.length;
      await harness.visitMyToilet();
      expect(harness.repository.requests.length, before);
    });

    testWidgets('첫 실행에서 그동안 위치를 찾았으면 돌아와 추천한다', (tester) async {
      final harness = MapHarness(tester);
      harness.repository.toilets = [_toilet];
      await harness.pump();
      await tester.tap(find.text('내 위치로 찾기'));
      await harness.settle();
      await harness.visitMyToilet(
        during: () => harness.geolocator.locate(37.5665, 127.01),
      );
      expect(harness.repository.requests.last.lng, 127.01);
      expect(find.text('근처 화장실을 찾는 중이에요'), findsNothing);
    });
  });

  group('네트워크', () {
    testWidgets('늦게 온 이전 응답이 새 결과를 덮지 않는다', (tester) async {
      final harness = MapHarness(tester, firstLaunch: false);
      await harness.pump();
      final slow = Completer<List<ToiletModel>>();
      harness.repository.pending.add(slow);
      await harness.drag(35.1796, 129.0756);
      await harness.settle();
      harness.repository.toilets = const [
        ToiletModel(seq: 9, latitude: 33.5, longitude: 126.5),
      ];
      await harness.drag(33.5, 126.5);
      await harness.settle();
      expect(harness.controller.markers, {'toilet_9'});

      slow.complete([_toilet]);
      await harness.settle();
      expect(harness.controller.markers, {'toilet_9'});
    });

    testWidgets('15초 안에 답이 없으면 알리고, 재시도하면 지금 자리를 부른다', (tester) async {
      final harness = MapHarness(tester, firstLaunch: false);
      await harness.pump();
      harness.repository.pending.add(Completer());
      await harness.drag(35.1796, 129.0756);
      await harness.settle();
      await tester.pump(const Duration(seconds: 15));
      await harness.settle();
      expect(find.text('데이터를 불러오지 못했어요.'), findsOneWidget);

      harness.repository.toilets = [_toilet];
      await tester.tap(find.text('재시도'));
      await harness.settle();
      expect(harness.repository.requests.last.lat, 35.1796);
      expect(find.text('데이터를 불러오지 못했어요.'), findsNothing);
      expect(harness.controller.markers, {'toilet_1'});
    });
  });

  testWidgets('요약 시트를 연 채 하단 탭으로 지도를 떠나도 오류가 없다', (tester) async {
    final harness = MapHarness(tester);
    harness.repository.toilets = [_toilet];
    final router = GoRouter(
      routes: [
        ShellRoute(
          builder: (_, _, child) => child,
          routes: [
            GoRoute(path: '/', builder: (_, _) => harness.screen),
            GoRoute(path: '/other', builder: (_, _) => const SizedBox()),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await harness.pump(app: MaterialApp.router(routerConfig: router));
    await tester.tap(find.text('내 위치로 찾기'));
    await harness.settle();
    harness.geolocator.locate(37.5665, 126.978);
    await harness.settle();
    await tester.tap(find.text('화장실 정보'));
    await harness.settle();
    expect(find.text('상세보기'), findsOneWidget);
    router.go('/other');
    await harness.settle();
    await harness.settle();
    expect(find.text('상세보기'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('접근성', () {
    testWidgets('필터 칩은 켜짐 여부를 읽어 주는 버튼이고 충분히 크다', (tester) async {
      final semantics = tester.ensureSemantics();
      final harness = MapHarness(tester, firstLaunch: false);
      await harness.pump();
      await tester.tap(find.text('기저귀'));
      await harness.settle();
      final chip = tester.getSemantics(find.text('기저귀'));
      expect(
        chip,
        isSemantics(isButton: true, isSelected: true, hasTapAction: true),
      );
      expect(chip.rect.height, greaterThanOrEqualTo(48));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });

    for (final (size, scale) in const [
      (Size(320, 568), 2.0),
      (Size(640, 360), 1.0),
      (Size(640, 360), 2.0),
    ]) {
      final name = '${size.width.toInt()}x${size.height.toInt()} 글꼴 $scale배';

      testWidgets('$name: 필터 글자가 잘리지 않고 필터 시트를 끝까지 쓴다', (tester) async {
        _useScreen(tester, size, scale);
        final harness = MapHarness(tester, firstLaunch: false);
        await harness.pump();
        final text = tester.renderObject<RenderBox>(find.text('24시간'));
        expect(
          text.size.height,
          greaterThanOrEqualTo(text.getMaxIntrinsicHeight(text.size.width)),
        );
        await tester.tap(find.text('필터'));
        await harness.settle();
        await tester.ensureVisible(find.text('적용'));
        await harness.settle();
        await tester.tap(find.text('적용'));
        await harness.settle();
        expect(find.text('적용'), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('$name: 첫 실행 카드와 요약 시트를 쓸 수 있다', (tester) async {
        _useScreen(tester, size, scale);
        final semantics = tester.ensureSemantics();
        final harness = MapHarness(tester);
        harness.repository.toilets = [_toilet];
        await harness.pump();
        await tester.ensureVisible(find.text('내 위치로 찾기'));
        await tester.tap(find.text('내 위치로 찾기'));
        await harness.settle();
        harness.geolocator.locate(37.5665, 126.978);
        await harness.settle();
        await tester.ensureVisible(find.text('화장실 정보'));
        await tester.pump();
        expect(find.text('필터').hitTestable(), findsOneWidget);
        await tester.tap(find.text('화장실 정보'));
        await harness.settle();
        await tester.ensureVisible(find.text('상세보기'));
        await harness.settle();
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        expect(tester.takeException(), isNull);
        semantics.dispose();
      });
    }
  });
}
