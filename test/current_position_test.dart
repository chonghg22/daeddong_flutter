import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

import 'package:daeddong/core/services/current_position.dart';

class _FakeGeolocator extends GeolocatorPlatform {
  final positions = StreamController<Position>.broadcast();
  int requests = 0;

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    requests++;
    return positions.stream;
  }
}

Position _positionAt(DateTime timestamp) => Position(
  longitude: 126.978,
  latitude: 37.5665,
  timestamp: timestamp,
  accuracy: 1,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

final _position = _positionAt(DateTime(2026));

void main() {
  late _FakeGeolocator geolocator;
  Object? result;

  setUp(() => GeolocatorPlatform.instance = geolocator = _FakeGeolocator());

  void start() {
    result = null;
    getCurrentPositionOnce().then<void>(
      (value) => result = value,
      onError: (Object error) => result = error,
    );
  }

  // 정확도 팝업은 다른 앱의 화면이라 떠 있는 동안 앱은 inactive 다.
  void popup(WidgetTester tester, {required bool open}) =>
      tester.binding.handleAppLifecycleStateChanged(
        open ? AppLifecycleState.inactive : AppLifecycleState.resumed,
      );

  void expectStopped() {
    expect(geolocator.requests, 1);
    expect(geolocator.positions.hasListener, isFalse);
  }

  testWidgets('팝업이 없으면 위치를 돌려주고 요청을 멈춘다', (tester) async {
    popup(tester, open: false);
    start();
    await tester.pump(const Duration(seconds: 3));
    geolocator.positions.add(_position);
    await tester.pump();
    expect(result, _position);
    expectStopped();
  });

  testWidgets('위치를 못 잡으면 10초 뒤 실패하고 요청을 멈춘다', (tester) async {
    popup(tester, open: false);
    start();
    await tester.pump(const Duration(milliseconds: 9900));
    expect(result, isNull);
    await tester.pump(const Duration(milliseconds: 200));
    expect(result, isA<TimeoutException>());
    expectStopped();
  });

  testWidgets('팝업이 떠 있던 시간은 제한에 넣지 않는다', (tester) async {
    popup(tester, open: false);
    start();
    await tester.pump(const Duration(seconds: 1));
    popup(tester, open: true);
    await tester.pump(const Duration(seconds: 60));
    expect(result, isNull);
    popup(tester, open: false);
    await tester.pump(const Duration(seconds: 5));
    geolocator.positions.add(_position);
    await tester.pump();
    expect(result, _position);
    expectStopped();
  });

  testWidgets('팝업을 닫은 뒤에도 못 잡으면 10초 뒤 실패한다', (tester) async {
    popup(tester, open: false);
    start();
    popup(tester, open: true);
    await tester.pump(const Duration(seconds: 30));
    popup(tester, open: false);
    await tester.pump(const Duration(milliseconds: 9900));
    expect(result, isNull);
    await tester.pump(const Duration(milliseconds: 200));
    expect(result, isA<TimeoutException>());
    expectStopped();
  });

  testWidgets('팝업을 거절하면 바로 실패한다', (tester) async {
    popup(tester, open: false);
    start();
    popup(tester, open: true);
    await tester.pump(const Duration(seconds: 3));
    geolocator.positions.addError(const LocationServiceDisabledException());
    await tester.pump();
    expect(result, isA<LocationServiceDisabledException>());
    expectStopped();
    popup(tester, open: false);
  });

  testWidgets('앱으로 돌아오지 않아도 2분 뒤에는 끝난다', (tester) async {
    popup(tester, open: false);
    start();
    popup(tester, open: true);
    await tester.pump(const Duration(seconds: 119));
    expect(result, isNull);
    await tester.pump(const Duration(seconds: 2));
    expect(result, isA<TimeoutException>());
    expectStopped();
    popup(tester, open: false);
  });

  testWidgets('iOS 에서 새 위치가 안 오면 5분 안에 구해 둔 위치를 쓴다', (tester) async {
    popup(tester, open: false);
    start();
    final recent = _positionAt(
      DateTime.now().subtract(const Duration(minutes: 2)),
    );
    geolocator.positions.add(recent);
    await tester.pump(const Duration(seconds: 2));
    expect(result, isNull);
    await tester.pump(const Duration(seconds: 2));
    expect(result, recent);
    expectStopped();
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS 는 예전에 구해 둔 위치를 버리고 새 위치를 기다린다', (tester) async {
    popup(tester, open: false);
    start();
    geolocator.positions.add(_position);
    await tester.pump();
    expect(result, isNull);
    final fresh = _positionAt(DateTime.now());
    geolocator.positions.add(fresh);
    await tester.pump();
    expect(result, fresh);
    expectStopped();
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
