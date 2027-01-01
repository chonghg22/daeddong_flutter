import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_naver_map/flutter_naver_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daeddong/data/models/toilet_model.dart';
import 'package:daeddong/data/repositories/toilet_repository.dart';
import 'package:daeddong/features/map/presentation/map_screen.dart';
import 'package:daeddong/features/map/providers/map_provider.dart';
import 'package:daeddong/features/map/providers/open_session.dart';
import 'package:daeddong/features/my_toilets/my_toilet.dart';
import 'package:daeddong/features/my_toilets/my_toilets_store.dart';

/// 지도 화면을 네이버 지도·위치·권한·서버 없이 돌리는 시험 도구.
class MapHarness {
  MapHarness(this.tester, {bool firstLaunch = true}) {
    SharedPreferences.setMockInitialValues({
      'review_prompt_launch_count': firstLaunch ? 1 : 5,
    });
    GeolocatorPlatform.instance = geolocator;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/permissions/methods'),
      (call) async {
        switch (call.method) {
          case 'checkPermissionStatus':
            return permission.index;
          case 'requestPermissions':
            permission = permissionAfterRequest;
            geolocator.permission = geolocatorAfterRequest;
            return {Permission.location.value: permission.index};
          case 'openAppSettings':
            settingsOpened++;
            return true;
        }
        return null;
      },
    );
  }

  final WidgetTester tester;
  final geolocator = FakeGeolocator();
  final repository = FakeRepository();
  final controller = FakeMapController();
  PermissionStatus permission = PermissionStatus.denied;
  PermissionStatus permissionAfterRequest = PermissionStatus.granted;
  LocationPermission geolocatorAfterRequest = LocationPermission.denied;
  int settingsOpened = 0;
  DateTime now = DateTime(2026, 12, 23, 12);
  late NaverMap map;

  Widget get screen => MapScreen(
    now: () => now,
    mapBuilder: (map) {
      this.map = map;
      return const SizedBox.expand();
    },
  );

  Future<void> pump({Widget? app, List<Override> overrides = const []}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          toiletRepositoryProvider.overrideWithValue(repository),
          myToiletsStorageProvider.overrideWithValue(const _EmptyStorage()),
          openSessionProvider.overrideWith(
            (ref) => OpenSession(now: () => now),
          ),
          ...overrides,
        ],
        child: app ?? MaterialApp(home: screen),
      ),
    );
    controller.onIdle = () => map.onCameraIdle?.call();
    map.onMapReady!(controller);
    await settle();
  }

  /// 앱처럼 상태바와 하단 탭이 있는 화면.
  Widget get shell {
    tester.view.padding = const FakeViewPadding(top: 24);
    return MaterialApp(
      home: Scaffold(
        body: screen,
        bottomNavigationBar: BottomNavigationBar(
          items: const [
            BottomNavigationBarItem(icon: Icon(Icons.map), label: '지도'),
            BottomNavigationBarItem(icon: Icon(Icons.favorite), label: '즐겨찾기'),
          ],
        ),
      ),
    );
  }

  /// 새로 만들어진 지도가 준비된다. 카메라는 화면이 정한 처음 위치에 있다.
  Future<void> mapReady() async {
    controller
      ..camera = map.options.initialCameraPosition
      ..markers.clear();
    map.onMapReady!(controller);
    await settle();
  }

  /// 앱을 잠깐 떠났다가 돌아온다.
  Future<void> leaveAndReturn() async {
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle();
  }

  /// 홈이나 다른 앱에 [away] 동안 갔다가 돌아온다.
  /// [running] 은 그동안 앱의 타이머가 실제로 흐른 시간이다.
  Future<void> goAway(Duration away, {Duration running = Duration.zero}) async {
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
    now = now.add(away);
    await tester.pump(running);
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle();
  }

  /// 카메라가 멈춘 뒤 목록을 부르기까지의 지연(500ms)을 넘긴다.
  /// 로딩 표시가 계속 돌기 때문에 pumpAndSettle 은 쓰지 않는다.
  Future<void> settle() async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// 사용자가 손으로 지도를 옮긴다.
  Future<void> drag(double lat, double lng) async {
    controller.camera = NCameraPosition(target: NLatLng(lat, lng), zoom: 15);
    map.onCameraChange!(NCameraUpdateReason.gesture, false);
    map.onCameraIdle!();
    await tester.pump();
  }

  /// "내 화장실" 위치 고르기 화면을 열었다가 그냥 돌아온다.
  Future<void> visitMyToilet({VoidCallback? during}) async {
    await tester.tap(find.text('내 화장실'));
    await settle();
    // 고르는 화면의 지도는 테스트에서 그려지지 않는다.
    expect(tester.takeException(), isNotNull);
    during?.call();
    await settle();
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await settle();
  }
}

class _EmptyStorage extends MyToiletsStorage {
  const _EmptyStorage();

  @override
  Future<List<MyToilet>> read() async => const [];
}

class FakeRepository implements ToiletRepository {
  List<ToiletModel> toilets = const [];
  Object? error;

  /// 넣어 두면 이 순서대로 응답을 기다린다(느린 네트워크).
  final pending = <Completer<List<ToiletModel>>>[];
  final requests = <({double lat, double lng, double distance})>[];

  @override
  Future<List<ToiletModel>> getToiletList({
    required double latitude,
    required double longitude,
    required double distance,
  }) async {
    requests.add((lat: latitude, lng: longitude, distance: distance));
    if (error case final e?) throw e;
    if (pending.isNotEmpty) return pending.removeAt(0).future;
    return toilets;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeGeolocator extends GeolocatorPlatform {
  bool serviceEnabled = true;
  LocationPermission permission = LocationPermission.denied;
  LocationAccuracyStatus accuracy = LocationAccuracyStatus.precise;
  int positionRequests = 0;
  final positions = StreamController<Position>.broadcast();

  void locate(double lat, double lng) => positions.add(
    Position(
      latitude: lat,
      longitude: lng,
      timestamp: DateTime.now(),
      accuracy: 5,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    ),
  );

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() async => accuracy;

  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;

  @override
  Future<Position?> getLastKnownPosition({
    bool forceLocationManager = false,
  }) async => null;

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    positionRequests++;
    return positions.stream;
  }
}

class FakeMapController implements NaverMapController {
  NCameraPosition camera = const NCameraPosition(
    target: NLatLng(37.5665, 126.9780),
    zoom: 15,
  );
  VoidCallback? onIdle;
  final markers = <String>{};

  @override
  Future<NCameraPosition> getCameraPosition() async => camera;

  @override
  NCameraPosition get nowCameraPosition => camera;

  @override
  Future<bool> updateCamera(NCameraUpdate cameraUpdate) async {
    // ignore: invalid_use_of_internal_member
    final payload = cameraUpdate.payload;
    camera = NCameraPosition(
      // ignore: invalid_use_of_internal_member
      target: NLatLng.fromMessageable(payload['target']),
      zoom: payload['zoom'] as double,
    );
    onIdle?.call();
    return false;
  }

  @override
  Future<void> addOverlay(NAddableOverlay overlay) async =>
      markers.add(overlay.info.id);

  @override
  Future<void> addOverlayAll(Set<NAddableOverlay> overlays) async =>
      markers.addAll(overlays.map((overlay) => overlay.info.id));

  @override
  Future<void> deleteOverlay(NOverlayInfo info) async =>
      markers.remove(info.id);

  @override
  Future<void> clearOverlays({NOverlayType? type}) async => markers.clear();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
