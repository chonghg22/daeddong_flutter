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
  int settingsOpened = 0;
  late NaverMap map;

  Widget get screen => MapScreen(
    mapBuilder: (map) {
      this.map = map;
      return const SizedBox.expand();
    },
  );

  Future<void> pump({Widget? app}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          toiletRepositoryProvider.overrideWithValue(repository),
          myToiletsStorageProvider.overrideWithValue(const _EmptyStorage()),
        ],
        child: app ?? MaterialApp(home: screen),
      ),
    );
    controller.onIdle = () => map.onCameraIdle?.call();
    map.onMapReady!(controller);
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
}

class _EmptyStorage extends MyToiletsStorage {
  const _EmptyStorage();

  @override
  Future<List<MyToilet>> read() async => const [];
}

class FakeRepository implements ToiletRepository {
  List<ToiletModel> toilets = const [];
  Object? error;
  final requests = <({double lat, double lng, double distance})>[];

  @override
  Future<List<ToiletModel>> getToiletList({
    required double latitude,
    required double longitude,
    required double distance,
  }) async {
    requests.add((lat: latitude, lng: longitude, distance: distance));
    if (error case final e?) throw e;
    return toilets;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeGeolocator extends GeolocatorPlatform {
  bool serviceEnabled = true;
  int positionRequests = 0;
  final positions = StreamController<Position>.broadcast();

  void locate(double lat, double lng) => positions.add(
    Position(
      latitude: lat,
      longitude: lng,
      timestamp: DateTime(2026),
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
