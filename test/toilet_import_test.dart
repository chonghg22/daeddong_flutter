import 'package:daeddong/core/utils/opening_hours.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/toilet_import/src/csv.dart';
import '../tool/toilet_import/src/filter.dart';
import '../tool/toilet_import/src/geo.dart';
import '../tool/toilet_import/src/hours.dart';
import '../tool/toilet_import/src/records.dart';
import '../tool/toilet_import/src/sql.dart';

/// 위도 37.50~37.52, 경도 126.94~126.96 의 네모.
final _boundaries = {
  '서울특별시 동작구': Boundary([
    [
      [126.94, 37.50],
      [126.96, 37.50],
      [126.96, 37.52],
      [126.94, 37.52],
      [126.94, 37.50],
    ],
  ]),
};

ImportRow _row(
  String name, {
  String id = '1',
  double? lat = 37.51,
  double? lng = 126.95,
  String road = '서울특별시 동작구 상도로 10',
  String lot = '',
  String gungu = '동작구',
  bool? isPrivate = false,
  Hours hours = unknownHours,
}) => ImportRow(
  source: seoulSource,
  id: id,
  name: name,
  lat: lat,
  lng: lng,
  road: road,
  lot: lot,
  si: '서울특별시',
  gungu: gungu,
  toiletType: '개방화장실',
  isPrivate: isPrivate,
  hours: hours,
);

ExistingRow _existing(
  String name, {
  String address = '서울특별시 동작구 상도로 10',
  double? lat = 37.51,
  double? lng = 126.95,
  String? openYn = 'Y',
}) => ExistingRow.fromJson({
  'seq': 7,
  'name': name,
  'address': address,
  'latitude': lat?.toString(),
  'longitude': lng?.toString(),
  'open_yn': openYn,
});

Decision _one(ImportRow row, [List<ExistingRow> existing = const []]) =>
    decide([row], existing, _boundaries).single;

Map<String, String> _seoulCsv([Map<String, String> override = const {}]) => {
  '연번': '290041',
  '도로명주소': '서울특별시 동작구  상도로 10',
  '지번주소': '서울특별시 동작구 상도동 1-2',
  'x 좌표': '126.95',
  'y 좌표': '37.51',
  '건물명': '상도빌딩',
  '구 명칭': '관악구',
  '전화번호': '010-1234-5678',
  '유형': '민간개방|',
  '개방시간': '정시(09:00~18:00)|',
  '소재지 용도': '',
  '화장실 현황': '남자|여자|',
  '장애인화장실 현황': '공용|',
  '편의시설 (기타설비)': '기저귀교환대(여)|',
  '안내표지': '비상벨(여)|출입구CCTV|',
  '소재지': '업무시설|',
  '비고': '홍길동 010-1234-5678',
  ...override,
};

void main() {
  group('CSV', () {
    test('따옴표 안의 쉼표, 줄바꿈, 따옴표를 읽는다', () {
      final rows = parseCsv('\uFEFFa,b\r\n"1,2","x\n""y"""\r\n3, 4 \r\n');
      expect(rows, [
        {'a': '1,2', 'b': 'x\n"y"'},
        {'a': '3', 'b': '4'},
      ]);
    });

    test('칸 수가 다르면 멈춘다', () {
      expect(() => parseCsv('a,b\n1\n2,3'), throwsFormatException);
    });
  });

  group('운영시간', () {
    final noon = DateTime(2026, 12, 26, 12);
    String shown(Hours h) =>
        OpeningHours.parse(h.open, h.close).summaryAt(noon);

    test('서울시 표기', () {
      final cases = {
        ('상시(24시간)|', ''): '운영중 · 24시간',
        ('정시(09:00~18:00)|', ''): '운영중 · 09:00 ~ 18:00',
        ('정시(8:00~20:00)|', ''): '운영중 · 08:00 ~ 20:00',
        ('기타|06:00~24:00|', ''): '운영중 · 06:00 ~ 24:00',
        ('기타|정시 |05:00~익일01:00|', ''): '운영중 · 05:00 ~ 다음 날 01:00',
        ('기타|05::00~23:00|', ''): '운영중 · 05:00 ~ 23:00',
        ('정시(영업시작~종료)|', ''): '시간 미확인 · 영업시간 내',
        ('기타|', ''): '시간 미확인',
        ('', ''): '시간 미확인',
      };
      cases.forEach((input, expected) {
        expect(
          shown(seoulHours(input.$1, input.$2)),
          expected,
          reason: '$input',
        );
      });
    });

    test('쉬는 요일이 있으면 열렸다고 단정하지 않는다', () {
      expect(
        shown(seoulHours('정시(09:00~18:00,평일)|', '토요일|일요일|')),
        '시간 미확인 · 09:00~18:00 (평일)',
      );
      expect(
        shown(seoulHours('정시(09:00~18:00)|', '월요일|')),
        '시간 미확인 · 09:00~18:00 (월 휴무)',
      );
      expect(
        shown(seoulHours('상시(24시간)|', '월요일|화요일|수요일|목요일|금요일|토요일|일요일|')),
        '시간 미확인 · 24시간 (요일 확인 필요)',
      );
    });

    test('너무 긴 문구와 전화번호가 든 문구는 비운다', () {
      expect(seoulHours('기타|${'평일 09:00~18:00 ' * 5}|', ''), unknownHours);
      expect(seoulHours('기타|문의 02-123-4567|', ''), unknownHours);
    });

    test('제주시 표기', () {
      final cases = {
        '상시': '운영중 · 24시간',
        '09:00 - 18:00': '운영중 · 09:00 ~ 18:00',
        '(평일/주말)09:00~21:00': '운영중 · 09:00 ~ 21:00',
        '09:00 ~ 18:00(월-금)': '시간 미확인 · 09:00 ~ 18:00(월-금)',
        '(평일/주말)10:00~20:00/화요일휴무': '시간 미확인 · (평일/주말)10:00~20:00/화요일휴무',
        '연중무휴': '시간 미확인 · 연중무휴 (시간 정보 없음)',
        '불규칙': '시간 미확인 · 불규칙',
      };
      cases.forEach((input, expected) {
        expect(shown(jejuHours(input)), expected, reason: input);
      });
    });
  });

  group('행 변환', () {
    test('주소의 구를 쓰고 전화번호와 담당자는 담지 않는다', () {
      final row = seoulRow(_seoulCsv());
      expect(row.gungu, '동작구');
      expect(row.address, '서울특별시 동작구 상도로 10');
      expect(row.isPrivate, isTrue);
      expect(
        (row.disabled, row.baby, row.cctv, row.alarm),
        (true, true, true, true),
      );
      final sql = buildLoadSql([row]);
      expect(sql, isNot(contains('010-1234')));
      expect(sql, isNot(contains('홍길동')));
    });

    test('공원·지하철은 공중화장실, 유형이 비면 구분 없음', () {
      final park = seoulRow(_seoulCsv({'유형': '공공개방|', '소재지': '공원 및 하천변|'}));
      expect((park.toiletType, park.isPrivate), ('공중화장실', false));
      expect(seoulRow(_seoulCsv({'유형': ''})).isPrivate, isNull);
    });
  });

  group('거르기', () {
    test('겹치지 않으면 넣는다', () {
      expect(_one(_row('상도빌딩')).verdict, Verdict.add);
    });

    test('좌표가 없거나 틀리면 뺀다', () {
      expect(_one(_row('가', lat: null)).reason, '좌표 없음');
      expect(_one(_row('가', lat: 66.5)).reason, '국내 범위 밖 좌표');
      expect(_one(_row('가', lat: 37.60)).reason, '주소의 시군구 밖 좌표');
    });

    test('경계에서 100m 까지는 넣고 1km 까지는 확인으로 둔다', () {
      expect(_one(_row('가', lat: 37.5205)).verdict, Verdict.add);
      expect(_one(_row('가', lat: 37.5250)).verdict, Verdict.review);
    });

    test('관리 구와 주소의 구가 다르면 확인으로 둔다', () {
      expect(_one(seoulRow(_seoulCsv())).reason, '관리 구와 주소의 구가 다름');
      expect(_one(seoulRow(_seoulCsv({'구 명칭': '동작구'}))).verdict, Verdict.add);
    });

    test('구를 알 수 없으면 확인으로 둔다', () {
      expect(_one(_row('가', gungu: '없는구')).verdict, Verdict.review);
    });

    test('기존 행과 이름이 같고 가까우면 뺀다', () {
      final d = _one(_row('상도 빌딩 개방화장실'), [_existing('상도빌딩')]);
      expect(d.verdict, Verdict.drop);
      expect(d.detail, contains('기존 7'));
    });

    test('이름과 주소가 같아도 멀면 확인으로 둔다', () {
      final d = _one(_row('상도빌딩'), [_existing('상도빌딩', lat: 37.515)]);
      expect(d.verdict, Verdict.review);
    });

    test('주소만 같거나 자리만 같으면 확인으로 둔다', () {
      expect(_one(_row('상도빌딩'), [_existing('동작약국')]).verdict, Verdict.review);
      expect(
        _one(_row('상도빌딩'), [
          _existing('동작약국', address: '서울특별시 동작구 다른로 3'),
        ]).verdict,
        Verdict.review,
      );
    });

    test('도로명과 지번 중 하나만 같아도 같은 주소로 본다', () {
      final d = _one(_row('상도빌딩', lot: '서울특별시 동작구 상도동 1-2'), [
        _existing('동작약국', address: '서울특별시 동작구 상도동 1-2', lat: 37.513),
      ]);
      expect(d.reason, contains('주소가 같고 이름이 다름'));
    });

    test('지도에 안 나오는 기존 행 때문에 빼지 않는다', () {
      for (final hidden in [
        _existing('상도빌딩', openYn: null),
        _existing('상도빌딩', lat: null),
      ]) {
        expect(_one(_row('상도빌딩'), [hidden]).verdict, Verdict.add);
      }
    });

    test('파일 안의 중복은 하나만 넣는다', () {
      final result = decide(
        [_row('상도빌딩'), _row('상도빌딩', id: '2')],
        [],
        _boundaries,
      );
      expect(result.map((d) => d.verdict), [Verdict.add, Verdict.drop]);
    });

    test('서로 다른 층은 둘 다 넣고, 한쪽만 층이 있으면 확인으로 둔다', () {
      final floors = decide(
        [_row('상도빌딩 1층'), _row('상도빌딩 2층', id: '2')],
        [],
        _boundaries,
      );
      expect(floors.map((d) => d.verdict), [Verdict.add, Verdict.add]);
      expect(
        _one(_row('상도빌딩 1층'), [_existing('상도빌딩')]).verdict,
        Verdict.review,
      );
    });

    test('공공·민간 구분이 없으면 확인으로 둔다', () {
      expect(_one(_row('상도빌딩', isPrivate: null)).verdict, Verdict.review);
    });
  });

  test('주소 비교 키', () {
    expect(addressKeysOf('서울특별시 중구 을지로 지하 42'), {'중구|을지로지하 42-0'});
    expect(addressKeysOf('제주특별자치도 제주시 구좌읍 송당리 산 12-3'), {'제주시|송당리산 12-3'});
    expect(addressKeysOf('서울특별시 동작구 상도로34길 5 2층'), {'동작구|상도로34길 5-0'});
    expect(addressKeysOf('주소 없음'), isEmpty);
  });

  test('경계의 구멍 안은 밖으로 본다', () {
    final ring = Boundary.fromGeometry({
      'type': 'Polygon',
      'coordinates': [
        [
          [0, 0],
          [4, 0],
          [4, 4],
          [0, 4],
          [0, 0],
        ],
        [
          [1, 1],
          [3, 1],
          [3, 3],
          [1, 3],
          [1, 1],
        ],
      ],
    });
    expect(ring.contains(0.5, 0.5), isTrue);
    expect(ring.contains(2, 2), isFalse);
    expect(ring.metersOutside(2, 2), greaterThan(100000));
  });

  group('SQL', () {
    final rows = [
      _row("O'Brien 빌딩", hours: allDayHours),
      _row('빈 시간', id: '2'),
    ];

    test('따옴표를 막고, 모르는 시간은 null, open_yn 은 Y', () {
      final sql = buildLoadSql(rows);
      expect(sql, contains("'O''Brien 빌딩'"));
      expect(sql, contains("'00:00', '24:00'"));
      expect(sql, contains("'동작구', null, null, '개방화장실'"));
      expect("'Y', now(), true)".allMatches(sql).length, 2);
    });

    test('그대로 돌리면 저장되지 않고 기존 행을 고치지 않는다', () {
      for (final sql in [buildLoadSql(rows), buildRollbackSql(rows)]) {
        final code = sql
            .split('\n')
            .where((l) => !l.startsWith('--'))
            .join('\n')
            .trim();
        expect(code, startsWith('begin;'));
        expect(code, endsWith('rollback;'));
        expect(code, isNot(contains('commit')));
        expect(code, isNot(contains(RegExp(r'\bupdate\b|on conflict'))));
      }
      expect(
        buildRollbackSql(rows),
        contains("where external_source in ('$seoulSource');"),
      );
    });
  });
}
