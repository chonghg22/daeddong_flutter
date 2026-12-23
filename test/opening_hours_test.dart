import 'package:flutter_test/flutter_test.dart';

import 'package:daeddong/core/utils/opening_hours.dart';
import 'package:daeddong/data/models/toilet_model.dart';

const _open = OperatingStatus.open;
const _closed = OperatingStatus.closed;
const _unknown = OperatingStatus.unknown;

DateTime _at(int hour, [int minute = 0]) =>
    DateTime(2026, 12, 23, hour, minute);

void main() {
  // 값은 모두 운영 데이터에 실제로 있는 형태다.
  // (open_time, close_time, 문구, 03:00, 11:55, 23:00)
  void check(
    String? open,
    String? close,
    String label,
    List<OperatingStatus> statuses,
  ) {
    test('$open / $close → $label', () {
      final hours = OpeningHours.parse(open, close);
      expect(hours.label, label);
      expect([
        hours.statusAt(_at(3)),
        hours.statusAt(_at(11, 55)),
        hours.statusAt(_at(23)),
      ], statuses);
    });
  }

  group('24시간', () {
    for (final (open, close) in [
      ('상시', ''),
      ('상시', null),
      ('상시', '상시'),
      ('상시', '24시간'),
      ('상시', ':~:'),
      ('상시', '00:00-24:00'),
      ('00:00', '23:59'),
      ('00:00', '24:00'),
      ('00', '24'),
      ('', '24시간'),
      ('정시', '24시간'),
      ('정시', '상시'),
      ('정시', '상시개방(24시)'),
      ('정시', '00:00~00:00'),
      ('정시', '00:00 ~ 24:00'),
    ]) {
      check(open, close, '24시간', [_open, _open, _open]);
      test('$open / $close 는 24시간 필터에 든다', () {
        expect(OpeningHours.parse(open, close).isAllDay, isTrue);
      });
    }
  });

  group('시간 범위', () {
    const day = [_closed, _open, _closed];
    const late = [_closed, _open, _open];
    check('09:00', '18:00', '09:00 ~ 18:00', day);
    check('9:00', '18:00', '09:00 ~ 18:00', day);
    check('05:00', '24:00', '05:00 ~ 24:00', late);
    check('05:00', '00:00', '05:00 ~ 24:00', late);
    check('05', '24', '05:00 ~ 24:00', late);
    check('9시', '18시', '09:00 ~ 18:00', day);
    check('정시(09:00', '18:00)', '09:00 ~ 18:00', day);
    check('정시', '09:00~18:00', '09:00 ~ 18:00', day);
    check('정시', '09:00 ~ 18:00', '09:00 ~ 18:00', day);
    check('정시', '09:00-18:00', '09:00 ~ 18:00', day);
    check('정시', '09:00∼18:00', '09:00 ~ 18:00', day);
    check('정시', '0900-1800', '09:00 ~ 18:00', day);
    check('정시', '10~22시', '10:00 ~ 22:00', day);
    check('정시', '6시30분~23시', '06:30 ~ 23:00', day);
    check('정시', '정시(09:00∼18:00)', '09:00 ~ 18:00', day);
    check('정시', '(09:00∼20:00)', '09:00 ~ 20:00', day);
    check('정시', '9시간(09:00~18:00)', '09:00 ~ 18:00', day);
    check('', '05~24', '05:00 ~ 24:00', late);
  });

  group('자정을 넘기는 시간', () {
    for (final (close, label) in [
      ('05:00~01:00', '05:00 ~ 다음 날 01:00'),
      ('05:00~25:00', '05:00 ~ 다음 날 01:00'),
      ('04:25~24:50', '04:25 ~ 다음 날 00:50'),
    ]) {
      check('정시', close, label, [_closed, _open, _open]);
      test('$close 는 00:30 에 운영중', () {
        expect(OpeningHours.parse('정시', close).statusAt(_at(0, 30)), _open);
      });
    }
  });

  group('시간 미확인', () {
    for (final (open, close, label) in [
      ('정시', null, '시간 정보 없음'),
      (null, null, '시간 정보 없음'),
      (null, '-', '시간 정보 없음'),
      ('', '24', '시간 정보 없음'),
      ('정시', '정시', '시간 정보 없음'),
      ('정시', '연중무휴', '연중무휴 (시간 정보 없음)'),
      ('정시', '운영시간 내', '운영시간 내'),
      ('정시', '9시간', '9시간'),
      ('정시', '(평일)09:00~18:00', '(평일)09:00~18:00'),
      ('정시', '월~금 09시~18시', '월~금 09시~18시'),
      ('정시', '정시(09:00~18:00), 휴일 미개방', '정시(09:00~18:00), 휴일 미개방'),
      ('정시', '24시간 개방(동절기 제외)', '24시간 개방(동절기 제외)'),
      ('평일9시간(09:00', '18:00)', '평일9시간(09:00~18:00)'),
      ('05:00', '대관마감시간까지', '05:00~대관마감시간까지'),
      ('상시', '10:30~21:00', '상시 / 10:30~21:00'),
      ('불규칙', null, '불규칙'),
      ('불규칙', '공연시', '불규칙 / 공연시'),
      // 오기로 보이는 값
      ('정시', '09:00~09:00', '09:00~09:00'),
      ('정시', '10:00-05:00', '10:00-05:00'),
      ('정시', '19:00-18:00', '19:00-18:00'),
      ('정시', '90:00∼21:00', '90:00∼21:00'),
    ]) {
      check(open, close, label, [_unknown, _unknown, _unknown]);
      test('$open / $close 는 24시간이 아니다', () {
        expect(OpeningHours.parse(open, close).isAllDay, isFalse);
      });
    }
  });

  group('미개방은 어느 시각에도 운영중이 아니다', () {
    const never = [_closed, _closed, _closed];
    check('미개방', null, '미개방', never);
    check('미개방', '미개방', '미개방', never);
    check('정시', '미개방', '미개방', never);
    check('정시', '임시폐쇄', '미개방', never);
    check('미개방', '월~금 09시~18시', '미개방 (월~금 09시~18시)', never);
  });

  test('경계: 여는 시각부터 닫는 시각 직전까지 운영중', () {
    final hours = OpeningHours.parse('09:00', '18:00');
    expect(hours.statusAt(_at(8, 59)), _closed);
    expect(hours.statusAt(_at(9)), _open);
    expect(hours.statusAt(_at(17, 59)), _open);
    expect(hours.statusAt(_at(18)), _closed);
  });

  test('open_yn=Y 만으로 운영중이라고 하지 않는다', () {
    const toilet = ToiletModel(openTime: '정시', openYn: 'Y');
    expect(OpeningHours.of(toilet).statusAt(_at(11, 55)), _unknown);
  });

  test('요약 문구', () {
    String summary(String? open, String? close) =>
        OpeningHours.parse(open, close).summaryAt(_at(11, 55));
    expect(summary('05:00', '24:00'), '운영중 · 05:00 ~ 24:00');
    expect(summary('정시', null), '시간 미확인');
    expect(summary('정시', '연중무휴'), '시간 미확인 · 연중무휴 (시간 정보 없음)');
  });
}
