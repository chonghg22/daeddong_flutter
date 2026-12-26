import 'package:flutter_test/flutter_test.dart';

import 'package:daeddong/core/utils/opening_hours.dart';
import 'package:daeddong/data/models/toilet_model.dart';
import 'package:daeddong/features/map/presentation/first_run_pick.dart';

const _lat = 37.33317;
const _lng = 126.80723;

/// 기준 위치에서 북쪽으로 약 [meters] 떨어진 화장실.
ToiletModel _toilet(int seq, double meters, String? open, String? close) =>
    ToiletModel(
      seq: seq,
      latitude: _lat + meters / 111320,
      longitude: _lng,
      openTime: open,
      closeTime: close,
      openYn: 'Y',
    );

FirstRunPick? _pick(List<ToiletModel> toilets, {int hour = 20}) =>
    pickFirstRunToilet(
      toilets,
      latitude: _lat,
      longitude: _lng,
      now: DateTime(2026, 12, 23, hour),
    );

void main() {
  final notOpen = _toilet(1, 0, '미개방', null);
  final office = _toilet(2, 100, '정시', '09:00~18:00');
  final unknown = _toilet(3, 193, '정시', null);
  final allDay = _toilet(4, 213, '상시', null);
  final farAllDay = _toilet(5, 257, '상시', null);

  test('안산세관: 미개방·미확인보다 먼 운영중인 곳을 고른다', () {
    final pick = _pick([notOpen, unknown, farAllDay, allDay]);
    expect(pick?.toilet.seq, 4);
    expect(pick?.status, OperatingStatus.open);
    expect(pick?.meters, closeTo(213, 2));
  });

  test('운영시간 안이면 가까운 곳, 끝났으면 건너뛴다', () {
    expect(_pick([office, allDay], hour: 12)?.toilet.seq, 2);
    expect(_pick([office, allDay], hour: 20)?.toilet.seq, 4);
  });

  test('운영중인 곳이 없으면 가장 가까운 미확인인 곳을 고른다', () {
    final pick = _pick([notOpen, office, _toilet(6, 300, null, null), unknown]);
    expect(pick?.toilet.seq, 3);
    expect(pick?.status, OperatingStatus.unknown);
  });

  test('모두 닫혔거나 0건이면 추천하지 않는다', () {
    expect(_pick([notOpen, office]), isNull);
    expect(_pick([notOpen]), isNull);
    expect(_pick(const []), isNull);
  });

  test('좌표가 없거나 잘못된 곳은 건너뛴다', () {
    expect(
      _pick(const [
        ToiletModel(seq: 7, openTime: '상시'),
        ToiletModel(seq: 8, openTime: '상시', latitude: 0, longitude: 0),
        ToiletModel(seq: 9, openTime: '상시', latitude: 127, longitude: 37),
        ToiletModel(
          seq: 10,
          openTime: '상시',
          latitude: double.nan,
          longitude: 127,
        ),
      ]),
      isNull,
    );
  });
}
