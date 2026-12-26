import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daeddong/data/models/toilet_model.dart';
import 'package:daeddong/features/map/presentation/nearby_return_card.dart';
import 'package:daeddong/features/map/providers/map_provider.dart';

const _origin = (latitude: 37.5, longitude: 127.0);

ToiletModel _toilet(int seq, double lat, String? open, [String? close]) =>
    ToiletModel(
      seq: seq,
      name: '화장실$seq',
      latitude: lat,
      longitude: 127,
      openTime: open,
      closeTime: close,
    );

final _night = DateTime(2026, 12, 26, 23);
final _closedNear = _toilet(1, 37.5005, '정시', '09:00~18:00');
final _openFar = _toilet(2, 37.502, '상시');
final _unknownMid = _toilet(3, 37.501, '정시');

void main() {
  int? pick(List<ToiletModel> list) => pickNearby(
    list,
    latitude: _origin.latitude,
    longitude: _origin.longitude,
    now: _night,
  )?.toilet.seq;

  test('운영종료인 곳보다 조금 멀어도 닫히지 않은 곳을 고른다', () {
    expect(pick([_closedNear, _openFar]), 2);
    expect(pick([_closedNear, _openFar, _unknownMid]), 3);
    expect(pick([_closedNear]), 1);
    expect(pick([]), isNull);
    expect(pick([_toilet(4, 0, '상시'), const ToiletModel(seq: 5)]), 4);
  });

  test('거리 표시', () {
    expect(distanceLabel(499.6), '500 m');
    expect(distanceLabel(999.7), '1.0 km');
  });

  Future<List<String>> show(
    WidgetTester tester,
    MapState state, {
    bool canWiden = true,
    double textScale = 1,
  }) async {
    final calls = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: Scaffold(
            body: NearbyReturnCard(
              origin: _origin,
              state: state,
              radius: 500,
              now: () => _night,
              onDirections: (t) => calls.add('directions${t.seq}'),
              onInfo: (t) => calls.add('info${t.seq}'),
              onRetry: () => calls.add('retry'),
              onClearFilter: () => calls.add('clear'),
              onClose: () => calls.add('close'),
              onWiden: canWiden ? () => calls.add('widen') : null,
            ),
          ),
        ),
      ),
    );
    return calls;
  }

  testWidgets('가까운 곳의 상태와 거리를 보여 주고 버튼을 잇는다', (tester) async {
    final calls = await show(
      tester,
      MapState(filteredToiletList: [_openFar], loadedCenter: _origin),
      textScale: 2,
    );
    expect(find.textContaining('지금 운영중 · 직선거리 약 22'), findsOneWidget);
    await tester.tap(find.text('길 안내'));
    await tester.tap(find.text('화장실 정보'));
    expect(calls, ['directions2', 'info2']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('0건이면 범위를 넓히게 하고, 끝까지 넓혔으면 버튼이 없다', (tester) async {
    const empty = MapState(loadedCenter: _origin);
    final calls = await show(tester, empty);
    expect(find.text('500 m 안에 등록된 화장실이 없어요'), findsOneWidget);
    await tester.tap(find.text('범위 넓히기'));
    expect(calls, ['widen']);
    await show(tester, empty, canWiden: false);
    expect(find.text('범위 넓히기'), findsNothing);
  });

  testWidgets('다른 위치의 목록으로는 0건이라고 말하지 않는다', (tester) async {
    await show(
      tester,
      const MapState(loadedCenter: (latitude: 37.6, longitude: 127.0)),
    );
    expect(find.text('근처 화장실을 찾는 중이에요'), findsOneWidget);
  });
}
