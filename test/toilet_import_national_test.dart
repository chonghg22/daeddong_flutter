import 'package:daeddong/core/utils/opening_hours.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/toilet_import/src/address.dart';
import '../tool/toilet_import/src/csv.dart';
import '../tool/toilet_import/src/filter.dart';
import '../tool/toilet_import/src/hours.dart';
import '../tool/toilet_import/src/national.dart';
import '../tool/toilet_import/src/ownership.dart';
import '../tool/toilet_import/src/points.dart';
import '../tool/toilet_import/src/records.dart';
import '../tool/toilet_import/src/sql.dart';

Map<String, dynamic> _api([Map<String, dynamic> override = const {}]) => {
  'MNG_NO': '202437400000100001',
  'OPN_ATMY_GRP_CD': '3740000',
  'RSTRM_NM': '화서시장',
  'LCTN_ROAD_NM_ADDR': '경기도 수원시 팔달구 일월로22번길 23 (화서동)',
  'LCTN_LOTNO_ADDR': '경기도 수원시 팔달구 화서동 717',
  'SE_NM': '개방화장실',
  'RSTRM_PSN_SE_NM': '민간',
  'OPN_HR': '정시',
  'OPN_HR_DTL': '06:00~22:00',
  'MALE_TOILT_CNT': '2',
  'FEMALE_TOILT_CNT': '3',
  'FEMALE_FRDBL_TOILT_CNT': '1',
  'DIAP_EXCHCON_EN': 'N',
  'TELNO': '010-1234-5678',
  'MNG_INST_NM': '홍길동',
  ...override,
};

ExistingRow _existing(String maNum, String name) => ExistingRow.fromJson({
  'seq': 1,
  'name': name,
  'address': null,
  'latitude': '35.1',
  'longitude': '126.9',
  'open_yn': 'Y',
  'ma_num': maNum,
});

AddressPoints _points() => AddressPoints()
  ..addRoad(roadKeyOf('경기도 수원시 팔달구 일월로22번길 23', '경기 수원시')!, 37.28, 126.99)
  ..addRoad(roadKeyOf('경기도 수원시 장안로 172', '경기 수원시')!, 37.30, 127.00)
  ..addRoad(roadKeyOf('경기도 수원시 장안로 175', '경기 수원시')!, 37.31, 127.01)
  ..addLot(lotKeyOf('경기도 수원시 팔달구 매산로1가 18', '경기 수원시')!, 37.26, 127.0);

void main() {
  test('주소에서 시군구를 읽는다', () {
    expect(regionOf('경기도 수원시 팔달구 효원로 1'), '경기 수원시');
    expect(regionOf('경기도 수원특례시 권선구 금곡로73번길 33'), '경기 수원시');
    expect(regionOf('경기도 영통구 센트럴타운로 103'), '경기 수원시');
    expect(regionOf('전남광주통합특별시 서구 상무대로 1'), regionOf('광주광역시 서구 상무대로 1'));
    expect(regionOf('세종특별자치시 한누리대로 1'), '세종 세종시');
    expect(regionOf('함평군 함평읍 중앙길 1'), isNull);
    expect(sidoNameOf('강원도 춘천시', '강원 춘천시'), '강원특별자치도');
    expect(sidoNameOf('함평군 함평읍', '전남광주 함평군'), '전남광주통합특별시');
  });

  test('띄어 쓴 번길도 같은 길로 읽는다', () {
    final a = roadKeyOf('경기도 수원시 장안구 장안로 89번길 47', '경기 수원시');
    final b = roadKeyOf('경기도 수원시 장안구 장안로89번길 47 (정자동)', '경기 수원시');
    expect(a, b);
    expect((a!.name, a.main), ('장안로89번길', 47));
  });

  test('띄어 쓴 가길, 나길도 큰길의 건물로 읽지 않는다', () {
    for (final (spaced, name, main) in [
      ('서울특별시 동작구 사당로 2가길 102 (사당동)', '사당로2가길', 102),
      ('서울특별시 동작구 사당로 23나길 5-1', '사당로23나길', 5),
      ('경기도 수원시 장안로 89번가길 4', '장안로89번가길', 4),
      ('경기도 수원시 장안로 12번안길 4', '장안로12번안길', 4),
    ]) {
      final key = roadKeyOf(spaced, regionOf(spaced))!;
      expect((key.name, key.main), (name, main));
      // 겹침을 볼 때도 붙여 쓴 주소와 같고 큰길의 건물과는 다르다.
      final joined = spaced.replaceFirst('로 ', '로');
      expect(addressKeysOf(spaced), addressKeysOf(joined));
      expect(
        addressKeysOf(spaced).intersection(
          addressKeysOf(spaced.replaceFirst(RegExp(r'[가-힣]+길 .*'), '')),
        ),
        isEmpty,
      );
    }
    expect(roadKeyOf('서울특별시 동작구 사당로 2', '서울 동작구')!.name, '사당로');
  });

  group('좌표 찾기', () {
    test('도로명, 지번 순으로 찾는다', () {
      final points = _points();
      expect(
        points.locate('경기도 수원시 팔달구 일월로22번길23', '')?.precision,
        Precision.road,
      );
      expect(
        points.locate('', '경기도 수원시 팔달구 매산로1가 18')?.precision,
        Precision.lot,
      );
      expect(points.locate('경기도 수원시 없는로 1', ''), isNull);
      expect(points.locate('경기도 성남시 장안로 172', ''), isNull);
    });

    test('이웃 번호는 같은 쪽을 먼저 고르고 따로 표시한다', () {
      final found = _points().locate('경기도 수원시 장안구 장안로 174', '')!;
      expect((found.lat, found.precision), (37.30, Precision.neighbor));
      expect(_points().locate('경기도 수원시 장안로 190', ''), isNull);
    });

    test('시도가 빠진 주소는 관리하는 시군구로 찾는다', () {
      expect(_points().locate('장안로 172', ''), isNull);
      expect(
        _points().locate('장안로 172', '', fallbackRegion: '경기 수원시')?.precision,
        Precision.road,
      );
    });
  });

  test('출입구 좌표를 먼저 쓰고 상가 자료와 200m 넘게 다르면 표시한다', () {
    Located at(double lat, Precision precision) =>
        (lat: lat, lng: 127.0, precision: precision);
    final building = at(37.300, Precision.road);
    final near = at(37.301, Precision.road);
    final far = at(37.303, Precision.road);
    expect(chooseLocated(near, building), (located: near, conflict: false));
    expect(chooseLocated(far, building), (located: far, conflict: true));
    expect(chooseLocated(null, building).located, building);
    expect(chooseLocated(far, null), (located: far, conflict: false));
    expect(
      chooseLocated(at(37.303, Precision.neighbor), building).located,
      building,
    );
    final row = nationalRow(_api(), near, sourcesConflict: true);
    expect(row.coordinateDoubt, '두 좌표 자료가 200m 넘게 다름');
  });

  test('주소의 동·리에서 떨어진 거리를 잰다', () {
    final points = _points();
    double? far(String road, String lot) =>
        points.metersFromVillage(37.27, 127.0, road, lot);
    expect(far('', '경기도 수원시 팔달구 매산로1가 99'), closeTo(1112, 5));
    expect(far('경기도 수원시 팔달구 매산로 1 (매산로1가)', ''), closeTo(1112, 5));
    expect(far('', '경기도 수원시 팔달구 매산로1가'), closeTo(1112, 5));
    expect(far('', '경기도 수원시 팔달구 우만동 1'), isNull);
    expect(far('경기도 수원시 팔달구 매산로 1', ''), isNull);
  });

  test('운영시간을 앱 규칙에 맞게 바꾼다', () {
    final noon = DateTime(2026, 12, 26, 12);
    final cases = {
      ('상시', ''): '운영중 · 24시간',
      ('상시', '00:00-24:00'): '운영중 · 24시간',
      ('정시', '00:00~00:00'): '운영중 · 24시간',
      ('정시', '09:00∼18:00'): '운영중 · 09:00 ~ 18:00',
      ('정시', '09~18시'): '운영중 · 09:00 ~ 18:00',
      ('정시', '0900-1800'): '운영중 · 09:00 ~ 18:00',
      ('정시', '10:00~23:.00'): '운영중 · 10:00 ~ 23:00',
      ('정시', '정시(09:00~18:00)'): '운영중 · 09:00 ~ 18:00',
      ('상시', '07:00~19:00'): '시간 미확인 · 상시 / 07:00~19:00',
      ('정시', '평일 09:00~18:00'): '시간 미확인 · 평일 09:00~18:00',
      ('정시', '18시간'): '시간 미확인',
      ('정시', '26시간'): '시간 미확인',
      ('정시', '11시간30분'): '시간 미확인',
      ('정시', '20:00'): '시간 미확인',
      ('정시', '9:00-5:00'): '시간 미확인',
      ('정시', '09:00~21:00(화~금), 토(09:00~18:)'): '시간 미확인',
      ('정시', "'06:00~23:00)"): '운영중 · 06:00 ~ 23:00',
      ('정시', '09;00~18;00'): '운영중 · 09:00 ~ 18:00',
      ('정시', '평일)09:00~22:00 주말)09:00~18:00'):
          '시간 미확인 · 평일)09:00~22:00 주말)09:00~18:00',
      ('상시', ':~:'): '시간 미확인',
      ('불규칙', '09:00~18:00'): '시간 미확인 · 불규칙',
      ('정시', '-'): '시간 미확인',
      ('', ''): '시간 미확인',
    };
    cases.forEach((input, expected) {
      final h = nationalHours(input.$1, input.$2);
      expect(
        OpeningHours.parse(h.open, h.close).summaryAt(noon),
        expected,
        reason: '$input',
      );
    });
  });

  test('오전에 닫는 오기 의심 시간만 시간 미확인으로 보인다', () {
    OpeningHours shown(String detail) {
      final h = nationalHours('정시', detail);
      return OpeningHours.parse(h.open, h.close);
    }

    for (final detail in ['06:00~10:00', '05:30~10:30', '08:00~12:00']) {
      final hours = shown(detail);
      expect(hours.label, '$detail (시간 확인 필요)');
      expect(hours.isAllDay, isFalse);
      for (var h = 0; h < 24; h++) {
        expect(
          hours.statusAt(DateTime(2026, 12, 30, h)),
          OperatingStatus.unknown,
        );
      }
    }
    for (final detail in [
      '09:00~12:00', '10:00~14:00', '14:00~18:00', '06:00~13:00', //
      '18:00~10:00', '06:00~22:00',
    ]) {
      expect(
        shown(detail).statusAt(DateTime(2026, 12, 30, 12)),
        isNot(OperatingStatus.unknown),
        reason: detail,
      );
    }
  });

  group('행 변환', () {
    final located = (lat: 37.28, lng: 126.99, precision: Precision.road);

    test('민간은 이름을 나누고 연락처와 관리자 이름은 담지 않는다', () {
      final row = nationalRow(_api(), located, managingRegion: '경기 수원시');
      expect(row.source, '${nationalSource}_private');
      expect((row.si, row.gungu, row.disabled), ('경기도', '수원시', true));
      expect(row.hours, (open: '06:00', close: '22:00'));
      final sql = buildLoadSql([row]);
      expect(sql, isNot(contains('010-1234')));
      expect(sql, isNot(contains('홍길동')));
    });

    test('시설은 원본이 N 이라고 한 것만 없음이고 어긋나거나 비면 모름이다', () {
      ImportRow row(Map<String, dynamic> cells) =>
          nationalRow(_api(cells), located, managingRegion: '경기 수원시');
      const none = {
        'MALE_FRDBL_TOILT_CNT': '0',
        'FEMALE_FRDBL_TOILT_CNT': '0',
        'MALE_FRDBL_URNL_CNT': '0',
        'RSTRM_ENTRAN_CCTV_INSTL_EN': 'N',
        'EMRGNCBLL_INSTL_YN': 'N',
      };
      final no = row(none);
      expect(
        (no.disabled, no.baby, no.cctv, no.alarm),
        (false, false, false, false),
      );

      final unclear = row({
        ...none,
        'MALE_FRDBL_URNL_CNT': '1',
        'DIAP_EXCHCON_PLC': '여자화장실',
        'RSTRM_ENTRAN_CCTV_INSTL_EN': '',
        'EMRGNCBLL_INSTL_PLC': '여자화장실',
      });
      expect(
        (unclear.disabled, unclear.baby, unclear.cctv, unclear.alarm),
        (null, null, null, null),
      );
      expect(
        row({...none, 'MALE_TOILT_CNT': '0', 'FEMALE_TOILT_CNT': '0'}).disabled,
        isNull,
      );
      expect(row({'EMRGNCBLL_INSTL_YN': 'Y'}).alarm, isTrue);
      expect(row({}).cctv, isNull);
    });

    test('noIsUnknown 이면 N 만 모름이 되고 나머지는 같다', () {
      ImportRow row(bool noIsUnknown) => nationalRow(
        _api({
          'MALE_FRDBL_TOILT_CNT': '0',
          'FEMALE_FRDBL_TOILT_CNT': '0',
          'RSTRM_ENTRAN_CCTV_INSTL_EN': 'N',
          'EMRGNCBLL_INSTL_YN': 'Y',
        }),
        located,
        managingRegion: '경기 수원시',
        noIsUnknown: noIsUnknown,
      );
      final keep = row(false), unknown = row(true);
      expect(
        (keep.baby, keep.disabled, keep.cctv, keep.alarm),
        (false, false, false, true),
      );
      expect(
        (unknown.baby, unknown.disabled, unknown.cctv, unknown.alarm),
        (null, null, null, true),
      );
      expect(
        (unknown.id, unknown.address, unknown.hours, unknown.countWomen),
        (keep.id, keep.address, keep.hours, keep.countWomen),
      );
    });

    test('쉬는 요일이 없는 낮 시간은 공원 등에서만 확정한다', () {
      Hours hours(String name) => nationalRow(
        _api({'RSTRM_NM': name, 'SE_NM': '공중화장실', 'OPN_HR_DTL': '09:00~18:00'}),
        located,
      ).hours;
      expect(hours('화서공원'), (open: '09:00', close: '18:00'));
      for (final name in ['화생주유소', '고등동행정복지센터']) {
        expect(hours(name).open, isNull, reason: name);
      }
    });

    test('미개방은 넣지 않는다', () {
      expect(isNotOpen(_api({'OPN_HR': '미개방'})), isTrue);
      expect(isNotOpen(_api({'OPN_HR_DTL': '임시폐쇄'})), isTrue);
      expect(isNotOpen(_api()), isFalse);
    });

    test('직원용은 넣지 않는다', () {
      expect(isNotOpen(_api({'RSTRM_NM': '마트(4층 직원용)'})), isTrue);
      expect(isNotOpen(_api({'RSTRM_NM': '마트(지하1층 직원)'})), isTrue);
      expect(isNotOpen(_api({'RSTRM_NM': '한국교직원공제회관'})), isFalse);
    });

    test('일반인이 못 들어가는 곳은 빼고, 주변을 가리키는 이름은 남긴다', () {
      for (final name in [
        '가나고등학교(기숙사 1층)', '다라공항 도착장(보호구역)', '다라공항 면세구역', //
      ]) {
        expect(isRestricted(name), isTrue, reason: name);
      }
      for (final name in ['어린이보호구역 공중화장실', '기숙사 앞 화장실', '여성문화회관']) {
        expect(isRestricted(name), isFalse, reason: name);
      }
    });

    test('돌봄 시설, 학교, 탑승 구역은 확인 전까지 미룬다', () {
      String? reason(String name, [String hours = '09:00~18:00']) => holdReason(
        nationalRow(
          _api({'RSTRM_NM': name, 'OPN_HR_DTL': hours}),
          located,
          managingRegion: '경기 수원시',
        ),
      );
      for (final name in [
        '가나가정폭력상담소', '가나유치원', '가나요양원', '가나초등학교', '가나중고등학교 본관', //
        '가나공항(2층출발1번게이트앞)',
      ]) {
        expect(reason(name), isNotNull, reason: name);
      }
      for (final name in [
        '가나요양병원', '가나대학교', '가나직업전문학교', '가나초등학교 앞 화장실', '가나중학교입구', //
        '가나공항(1층대합실 1번게이트)', '가나시장(5번 게이트쪽)',
      ]) {
        expect(reason(name), isNull, reason: name);
      }
      expect(reason('가나고등학교(체육관)', '06:00~22:00'), isNull);
      expect(reason('가나고등학교(체육관)', ''), isNotNull);
    });

    test('이름 앞의 깨진 글자는 떼고 깨진 주소는 미룬다', () {
      ImportRow row(Map<String, dynamic> cells) =>
          nationalRow(_api(cells), located, managingRegion: '경기 수원시');
      expect(row({'RSTRM_NM': '?가나터미널'}).name, '가나터미널');
      expect(row({'RSTRM_NM': '가나?터미널'}).name, '가나?터미널');
      final broken = row({'LCTN_ROAD_NM_ADDR': '경기도 수원시 ?가나로 1'});
      expect(holdReason(broken), '주소에 깨진 글자가 있음');
    });

    test('사람이 고친 공공·민간 구분을 먼저 따른다', () {
      bool? isPrivate(String id, String owner) => nationalRow(
        _api({'MNG_NO': id, 'RSTRM_PSN_SE_NM': owner, 'RSTRM_NM': '가나'}),
        located,
      ).isPrivate;
      expect(isPrivate('202358100000100194', '공공기관-지방자치단체'), isTrue);
      expect(isPrivate('202555400000100427', '민간'), isFalse);
      expect(isPrivate('1', '민간'), isTrue);
    });

    test('공공으로 적힌 주유소와 상가 건물은 민간으로 옮긴다', () {
      for (final name in [
        '장안공원주유소', '거창에너지 권선제일', '파로스빌딩', '에이스프라자', //
        '군서농협', '이마트 광교점', '한독병원', '에덴메디여성병원', '(주)어울림',
      ]) {
        expect(looksPrivate(name), isTrue, reason: name);
      }
      for (final name in [
        '낙생대공원(가스공사 옆)', '서울에너지공사', '오일시장', '그린예식장 뒤', //
        '대구은행역', '은행2동행정복지센터', '성서홈플러스공원', '국립나주병원',
        '김해종합운동장 주차빌딩', '중앙지하도상가', '옥천스마트복합쉼터', '전일빌딩245 9층',
        '팔마트레이닝센터 화장실', '배약국 앞',
      ]) {
        expect(looksPrivate(name), isFalse, reason: name);
      }
      final row = nationalRow(
        _api({'RSTRM_NM': '파로스빌딩', 'RSTRM_PSN_SE_NM': '공공기관-지방공공기관'}),
        located,
      );
      expect(row.source, '${nationalSource}_private');
    });

    test('민간 24시간은 주유소 등에서만 그대로 둔다', () {
      Hours hours(String name, String owner) => nationalRow(
        _api({
          'RSTRM_NM': name,
          'RSTRM_PSN_SE_NM': owner,
          'OPN_HR': '상시',
          'OPN_HR_DTL': '',
        }),
        located,
      ).hours;
      expect(hours('화생주유소', '민간'), allDayHours);
      expect(hours('죽전휴게소', '민간'), allDayHours);
      expect(hours('파로스빌딩', '민간').close, '24시간 (야간 확인 필요)');
      expect(hours('화서공원', '공공기관-지방자치단체'), allDayHours);
    });

    test('이웃 건물 좌표와 관리 지역이 다른 행은 확인으로 둔다', () {
      final boundaries = NationalBoundaries.fromGeoJson({
        'features': [
          for (final name in ['수원시팔달구', '수원시장안구'])
            {
              'properties': {'name': name, 'code': '31012'},
              'geometry': {
                'type': 'Polygon',
                'coordinates': [
                  [
                    [126.9, 37.2],
                    [127.1, 37.2],
                    [127.1, 37.4],
                    [126.9, 37.4],
                    [126.9, 37.2],
                  ],
                ],
              },
            },
        ].take(1).toList(),
      });
      Decision one(ImportRow row) =>
          decide([row], [], boundaries.forRows([row])).single;
      expect(one(nationalRow(_api(), located)).verdict, Verdict.add);
      expect(
        one(
          nationalRow(_api(), (
            lat: 37.28,
            lng: 126.99,
            precision: Precision.neighbor,
          )),
        ).reason,
        '좌표가 같은 길의 이웃 건물',
      );
      expect(
        one(
          nationalRow(_api(), (
            lat: 37.28,
            lng: 126.99,
            precision: Precision.lot,
          )),
        ).reason,
        '지번으로만 찾은 좌표',
      );
      expect(
        one(nationalRow(_api(), located, metersFromVillage: 1001)).reason,
        '좌표가 주소의 동·리에서 1km 넘게 떨어짐',
      );
      expect(
        one(nationalRow(_api(), located, metersFromVillage: 999)).verdict,
        Verdict.add,
      );
      expect(
        one(nationalRow(_api(), located, managingRegion: '경기 용인시')).reason,
        '관리 구와 주소의 구가 다름',
      );
      expect(one(nationalRow(_api(), null)).reason, '좌표 없음');
    });
  });

  test('지자체 코드가 바뀐 관리번호도 이름이 같으면 이어진다', () {
    final rows = [
      _api({'MNG_NO': '202437400000100001'}),
      _api({'MNG_NO': '202458550000100145', 'RSTRM_NM': '화순 터미널'}),
      _api({'MNG_NO': '202458550000100146', 'RSTRM_NM': '다른 곳'}),
    ];
    expect(
      linkedNumbers(rows, [
        _existing('202437400000100001', '이름이 바뀐 곳'),
        _existing('202449000000100145', '화순터미널'),
        _existing('202449000000100146', '화순군청'),
      ]),
      {'202437400000100001', '202458550000100145'},
    );
  });

  test('CSV 한 줄을 읽는다', () {
    expect(parseCsvLine('\uFEFF"a,1",, "b ""c"""'), ['a,1', '', 'b "c"']);
  });
}
