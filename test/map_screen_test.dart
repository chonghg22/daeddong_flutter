import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_naver_map/flutter_naver_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:daeddong/core/analytics/analytics.dart';
import 'package:daeddong/core/analytics/umami_client.dart';
import 'package:daeddong/data/models/toilet_model.dart';
import 'package:daeddong/features/favorites/providers/favorites_provider.dart';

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

/// 저장이 실패하거나 늦게 끝나는 즐겨찾기.
class _FlakyFavorites extends FavoritesNotifier {
  bool fail = false;
  Completer<void>? gate;

  Future<void> _wait() async {
    await gate?.future;
    if (fail) throw StateError('저장 실패');
  }

  @override
  Future<void> addFavorite(ToiletModel toilet) async {
    await _wait();
    await super.addFavorite(toilet);
  }

  @override
  Future<void> removeFavorite(int seq) async {
    await _wait();
    await super.removeFavorite(seq);
  }
}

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
      await harness.leaveAndReturn();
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

    testWidgets('대략적인 위치에서 카드의 "위치 설정 열기"는 설정을 연다', (tester) async {
      final harness = MapHarness(tester)
        ..permissionAfterRequest = PermissionStatus.denied
        ..geolocatorAfterRequest = LocationPermission.whileInUse;
      harness.repository.toilets = [_toilet];
      await harness.pump();
      await tester.tap(find.text('내 위치로 찾기'));
      await harness.settle();
      harness.geolocator.locate(35.1796, 129.0756);
      await harness.settle();
      await tester.tap(find.text('위치 설정 열기'));
      await harness.settle();
      expect(harness.settingsOpened, 1);

      // 그대로 돌아오면 다시 찾지 않고, 정확한 위치로 바꾸면 찾는다.
      await harness.leaveAndReturn();
      expect(harness.geolocator.positionRequests, 1);
      await tester.tap(find.text('위치 설정 열기'));
      await harness.settle();
      harness.permission = PermissionStatus.granted;
      await harness.leaveAndReturn();
      harness.geolocator.locate(37.5665, 126.978);
      await harness.settle();
      expect(find.text('열린 곳'), findsOneWidget);
    });

    testWidgets('대략적인 위치로 옮기기 전 지역의 목록을 결과로 기록하지 않는다', (tester) async {
      final sent = <Map<String, dynamic>>[];
      final previous = Analytics.instance;
      addTearDown(() => Analytics.instance = previous);
      Analytics.instance = Analytics(
        client: UmamiClient(
          config: const UmamiConfig(host: 'http://localhost', websiteId: 'w'),
          sessionId: 's',
          userAgent: 'test',
          sender: (_, body, _) async {
            sent.add(jsonDecode(body)['payload'] as Map<String, dynamic>);
            return true;
          },
        ),
      );
      final harness = MapHarness(tester)
        ..permissionAfterRequest = PermissionStatus.denied
        ..geolocatorAfterRequest = LocationPermission.whileInUse;
      harness.repository.toilets = [_toilet];
      await harness.pump();
      await tester.tap(find.text('내 위치로 찾기'));
      await harness.settle();
      harness.repository.toilets = const [];
      harness.geolocator.locate(35.1796, 129.0756);
      await harness.settle();
      await harness.settle();
      final results = sent.where((e) => e['name'] == 'first_run_result');
      expect(results.map((e) => e['data']['result']), ['empty']);
    });

    testWidgets('대략적인 위치에서 묶음 핀으로 옮긴 자리를 못 불러오면 알린다', (tester) async {
      final harness = MapHarness(tester)
        ..permissionAfterRequest = PermissionStatus.denied
        ..geolocatorAfterRequest = LocationPermission.whileInUse;
      harness.repository.toilets = [_toilet];
      await harness.pump();
      await tester.tap(find.text('내 위치로 찾기'));
      await harness.settle();
      harness.geolocator.locate(37.5665, 126.978);
      await harness.settle();
      harness.repository.error = Exception('fail');
      harness.controller.camera = const NCameraPosition(
        target: NLatLng(37.57, 126.978),
        zoom: 17,
      );
      harness.map.onCameraChange!(NCameraUpdateReason.developer, true);
      harness.map.onCameraIdle!();
      await harness.settle();
      expect(find.text('화장실 정보를 불러오지 못했어요'), findsOneWidget);
      expect(find.text('다시 시도'), findsOneWidget);
    });

    testWidgets('직접 누른 뒤에는 관성으로 지도가 움직여도 내 위치로 옮긴다', (tester) async {
      final harness = MapHarness(tester, firstLaunch: false);
      await harness.pump();
      await tester.tap(find.byTooltip('내 위치'));
      await harness.settle();
      await harness.drag(35.1796, 129.0756);
      harness.geolocator.locate(37.33317, 126.80723);
      await harness.settle();
      expect(harness.controller.camera.target.latitude, 37.33317);
    });

    testWidgets('앱을 켤 때 위치를 찾는 동안 지도를 옮기면 되돌리지 않는다', (tester) async {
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

    // iOS 의 permission_handler 는 "정확한 위치"를 꺼도 허용으로 알려 준다.
    testWidgets('iOS 에서 정확한 위치를 끄면 거리는 추천하지 않고 설정을 연다', (tester) async {
      final harness = MapHarness(tester)
        ..geolocatorAfterRequest = LocationPermission.whileInUse
        ..geolocator.accuracy = LocationAccuracyStatus.reduced;
      harness.repository.toilets = [_toilet];
      await harness.pump();
      await tester.tap(find.text('내 위치로 찾기'));
      await harness.settle();
      harness.geolocator.locate(37.5665, 126.978);
      await harness.settle();
      expect(find.text('지도에서 화장실 찾기'), findsOneWidget);
      expect(find.textContaining('직선거리'), findsNothing);

      await tester.tap(find.text('위치 설정 열기'));
      await harness.settle();
      expect(harness.settingsOpened, 1);
      // 그대로 돌아오면 다시 찾지 않고, 정확한 위치를 켜면 찾는다.
      await harness.leaveAndReturn();
      expect(harness.geolocator.positionRequests, 1);
      await tester.tap(find.text('위치 설정 열기'));
      await harness.settle();
      harness.geolocator.accuracy = LocationAccuracyStatus.precise;
      await harness.leaveAndReturn();
      harness.geolocator.locate(37.5665, 126.978);
      await harness.settle();
      expect(find.textContaining('직선거리'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('iOS 에서 기기 제한으로 막혀 있으면 설정을 연다', (tester) async {
      final harness = MapHarness(tester, firstLaunch: false)
        ..permission = PermissionStatus.restricted;
      await harness.pump();
      await tester.tap(find.byTooltip('내 위치'));
      await harness.settle();
      expect(harness.settingsOpened, 1);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('대략적인 위치도 돌아와서 옮긴다', (tester) async {
      final harness = MapHarness(tester)
        ..permissionAfterRequest = PermissionStatus.denied
        ..geolocatorAfterRequest = LocationPermission.whileInUse;
      await harness.pump();
      await tester.tap(find.text('내 위치로 찾기'));
      await harness.settle();
      await harness.visitMyToilet(
        during: () => harness.geolocator.locate(35.1796, 129.0756),
      );
      expect(harness.controller.camera.target.latitude, 35.1796);
      expect(harness.repository.requests.last.lat, 35.1796);
    });
  });

  testWidgets('추천한 곳이 닫힌 뒤 앱에 돌아오면 다시 고른다', (tester) async {
    final harness = MapHarness(tester)..now = DateTime(2026, 12, 23, 17, 50);
    harness.repository.toilets = const [
      ToiletModel(
        seq: 5,
        name: '저녁에 닫는 곳',
        latitude: 37.5665,
        longitude: 126.978,
        openTime: '정시',
        closeTime: '09:00~18:00',
      ),
      _toilet,
    ];
    await harness.pump();
    await tester.tap(find.text('내 위치로 찾기'));
    await harness.settle();
    harness.geolocator.locate(37.5665, 126.978);
    await harness.settle();
    expect(find.text('저녁에 닫는 곳'), findsOneWidget);

    harness.now = DateTime(2026, 12, 23, 20);
    await harness.leaveAndReturn();
    expect(find.text('저녁에 닫는 곳'), findsNothing);
    expect(find.text('열린 곳'), findsOneWidget);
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

  group('요약 시트 즐겨찾기', () {
    const message = '즐겨찾기를 저장하지 못했어요. 다시 시도해 주세요.';

    /// 첫 실행 카드에서 요약 시트를 연 상태.
    Future<_FlakyFavorites> openSheet(WidgetTester tester) async {
      final harness = MapHarness(tester);
      final favorites = _FlakyFavorites();
      harness.repository.toilets = [_toilet];
      await harness.pump(
        overrides: [favoritesProvider.overrideWith((ref) => favorites)],
      );
      await tester.tap(find.text('내 위치로 찾기'));
      await harness.settle();
      harness.geolocator.locate(37.5665, 126.978);
      await harness.settle();
      await tester.tap(find.text('화장실 정보'));
      await tester.pumpAndSettle();
      return favorites;
    }

    testWidgets('저장하지 못하면 시트에서 알리고, 다시 눌러 성공하면 안내를 지운다', (tester) async {
      final favorites = await openSheet(tester);
      favorites.fail = true;
      await tester.tap(find.byTooltip('즐겨찾기 추가'));
      await tester.pumpAndSettle();
      expect(find.text(message).hitTestable(), findsOneWidget);
      expect(find.byTooltip('즐겨찾기 추가'), findsOneWidget);

      favorites.fail = false;
      await tester.tap(find.byTooltip('즐겨찾기 추가'));
      await tester.pumpAndSettle();
      expect(find.text(message), findsNothing);

      favorites.fail = true;
      await tester.tap(find.byTooltip('즐겨찾기 삭제'));
      await tester.pumpAndSettle();
      expect(find.text(message).hitTestable(), findsOneWidget);
      expect(find.byTooltip('즐겨찾기 삭제'), findsOneWidget);
    });

    testWidgets('시트를 닫은 뒤에 실패하면 지도에서 알린다', (tester) async {
      final favorites = await openSheet(tester);
      favorites.gate = Completer<void>();
      await tester.tap(find.byTooltip('즐겨찾기 추가'));
      await tester.tapAt(const Offset(400, 80));
      await tester.pumpAndSettle();
      expect(find.byTooltip('즐겨찾기 추가'), findsNothing);
      favorites.gate!.completeError(StateError('저장 실패'));
      await tester.pumpAndSettle();
      expect(find.text(message).hitTestable(), findsOneWidget);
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

  // 스크롤하지 않고 버튼과 추천 이름이 보여야 한다.
  for (final (size, scale) in const [
    (Size(640, 360), 1.0),
    (Size(640, 360), 2.0),
    (Size(800, 360), 1.0),
    (Size(915, 412), 1.0),
    (Size(320, 568), 2.0),
    (Size(360, 640), 1.0),
  ]) {
    testWidgets('${size.width.toInt()}x${size.height.toInt()} 글꼴 $scale배: '
        '첫 실행 버튼과 추천이 바로 보인다', (tester) async {
      _useScreen(tester, size, scale);
      final harness = MapHarness(tester);
      harness.repository.toilets = [_toilet];
      await harness.pump(app: harness.shell);

      void expectVisible(Finder finder, {bool topOnly = false}) {
        final rect = tester.getRect(finder);
        expect(rect.top, greaterThanOrEqualTo(24 + 52), reason: '$finder');
        for (final y in [rect.top + 1, if (!topOnly) rect.bottom - 1]) {
          final inside = Offset(rect.center.dx, y);
          final hits = tester.hitTestOnBinding(inside).path;
          expect(
            hits.any((entry) => entry.target == tester.renderObject(finder)),
            isTrue,
            reason: '$finder $inside',
          );
        }
      }

      // 큰 글꼴에서는 제목이 두 줄이 될 수 있어 첫 줄만 본다.
      expectVisible(find.text('가까운 화장실을 찾아요'), topOnly: scale > 1);
      expectVisible(find.text('내 위치로 찾기'));
      expectVisible(find.text('지도에서 찾기'));
      await tester.drag(
        find.text('가까운 화장실을 찾아요'),
        const Offset(0, -60),
        warnIfMissed: false,
      );
      await tester.tap(find.text('내 위치로 찾기'));
      await harness.settle();
      harness.geolocator.locate(37.5665, 126.978);
      await harness.settle();
      expectVisible(find.text('열린 곳'));
      expectVisible(find.text('길 안내'));
      expectVisible(find.byTooltip('내 위치'));
      expectVisible(find.byIcon(Icons.add));
      if (scale == 1) {
        expectVisible(find.textContaining('직선거리'));
        await tester.tap(find.text('화장실 정보'));
        await harness.settle();
        expectVisible(find.text('상세보기'));
      }
      expect(tester.takeException(), isNull);
    });
  }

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
        await tester.tap(find.text('내 위치로 찾기'));
        await harness.settle();
        harness.geolocator.locate(37.5665, 126.978);
        await harness.settle();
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
