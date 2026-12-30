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

  group('쉬는 날이나 밤에 닫을 법한 곳은 단정하지 않는다', () {
    final sunday = DateTime(2026, 12, 27, 14);
    final night = DateTime(2026, 12, 27, 3);
    String shown(
      Hours h,
      String name, {
      String facility = '공공시설',
      bool isPrivate = false,
      DateTime? at,
    }) {
      final r = withoutGuessing(
        h,
        name: name,
        facility: facility,
        isPrivate: isPrivate,
      );
      return OpeningHours.parse(r.open, r.close).summaryAt(at ?? sunday);
    }

    const office = (open: '09:00', close: '18:00');

    test('업무기관은 일요일에 운영중으로 나오지 않는다', () {
      for (final name in [
        '상도1동 주민센터',
        '구로구청',
        '제주보건소',
        '평창파출소 1층',
        '신길종합사회복지관',
        '가산도서관',
      ]) {
        expect(
          shown(office, name),
          '시간 미확인 · 09:00~18:00 (요일 확인 필요)',
          reason: name,
        );
      }
      expect(
        shown((open: '09:00', close: '21:00'), '가산도서관'),
        startsWith('시간 미확인'),
      );
    });

    test('이름이 기관이 아니어도 낮 시간만 적힌 건물은 미확인', () {
      expect(shown(office, '청강빌딩', facility: '업무시설'), startsWith('시간 미확인'));
      expect(
        shown(office, '목동주유소', facility: '주유소 및 충전소'),
        startsWith('시간 미확인'),
      );
    });

    test('공원과 역, 이름만 비슷한 곳은 그대로 둔다', () {
      expect(shown(office, '도화공원', facility: '공원 및 하천변'), startsWith('운영중'));
      const long = (open: '05:00', close: '24:00');
      expect(shown(long, '강동구청역', facility: '지하철'), startsWith('운영중'));
      expect(shown(long, '은행나무 상가', facility: '근생시설'), startsWith('운영중'));
    });

    test('24시간은 민간 업무시설과 주민센터 등만 미확인', () {
      const unsure = '시간 미확인 · 24시간 (야간 확인 필요)';
      expect(
        shown(allDayHours, '노래방', facility: '업무시설', isPrivate: true, at: night),
        unsure,
      );
      expect(shown(allDayHours, '서교동 주민센터', at: night), unsure);
      expect(shown(allDayHours, '마포경찰서', at: night), '운영중 · 24시간');
      expect(
        shown(allDayHours, 'SK주유소', facility: '주유소 및 충전소', isPrivate: true),
        '운영중 · 24시간',
      );
      expect(
        shown(allDayHours, '숲속도서관 앞 화장실', facility: '공원 및 하천변'),
        '운영중 · 24시간',
      );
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

    test('서울 원본에 적히지 않은 시설은 없음이 아니라 모름이다', () {
      (bool?, bool?, bool?, bool?) facilities(Map<String, String> cells) {
        final row = seoulRow(_seoulCsv(cells));
        return (row.disabled, row.baby, row.cctv, row.alarm);
      }

      const blank = {'장애인화장실 현황': '', '편의시설 (기타설비)': '', '안내표지': ''};
      expect(facilities(blank), (null, null, null, null));
      expect(facilities({...blank, '안내표지': '비상벨(남)|비상벨(여)|'}), (
        null,
        null,
        null,
        true,
      ));
      expect(facilities({...blank, '안내표지': '출입구CCTV|'}), (
        null,
        null,
        true,
        null,
      ));
      expect(
        facilities({'장애인화장실 현황': '여자|', '편의시설 (기타설비)': '기타|', '안내표지': '기타|'}),
        (true, null, null, null),
      );
      expect(facilities({...blank, '편의시설 (기타설비)': '기저귀 교환대(장애인_남)|'}), (
        null,
        true,
        null,
        null,
      ));
    });

    test('SQL 은 모르는 시설을 기본값 N 에 맡기지 않고 null 로 적는다', () {
      String sql(Map<String, String> cells) =>
          buildLoadSql([seoulRow(_seoulCsv(cells))]);
      expect(
        sql({'장애인화장실 현황': '', '편의시설 (기타설비)': '', '안내표지': '비상벨(여)|'}),
        contains("null, null, null, 'Y', 'Y', now(), true)"),
      );
      expect(sql({}), contains("'Y', 'Y', 'Y', 'Y', 'Y', now(), true)"));
      expect(sql({}), contains('baby_yn, unusual_yn, cctv_yn, alarm_yn'));
    });

    test('Y 와 N 만 답으로 본다', () {
      expect(['Y', 'N', 'n', ' y '].map(yesNo), [true, false, false, true]);
      expect(['', '-', '미상', null].map(yesNo), everyElement(isNull));
    });

    test('장애인 화장실은 변기 수를 제대로 적은 행만 없다고 한다', () {
      bool? of(List<String?> toilets, String? urinals, List<String?> others) =>
          disabledFromCounts(
            disabledToilets: toilets,
            disabledUrinals: urinals,
            others: others,
          );
      expect(of(['0', '1'], '0', ['0', '0']), isTrue);
      expect(of([null, '1'], null, []), isTrue);
      expect(of(['0', '0'], '0', ['1', '0']), isFalse);
      expect(of(['0', '0'], '1', ['1', '1']), isNull);
      expect(of(['0', '0'], '0', ['0', '0']), isNull);
      expect(of(['0', ''], '0', ['1', '1']), isNull);
    });

    test('공원·지하철은 공중화장실, 유형이 비면 구분 없음', () {
      final park = seoulRow(_seoulCsv({'유형': '공공개방|', '소재지': '공원 및 하천변|'}));
      expect((park.toiletType, park.isPrivate), ('공중화장실', false));
      expect(seoulRow(_seoulCsv({'유형': ''})).isPrivate, isNull);
    });

    test('민간 개방은 external_source 가 다르다', () {
      expect(seoulRow(_seoulCsv()).source, '${seoulSource}_private');
      expect(seoulRow(_seoulCsv({'유형': '공공개방|'})).source, seoulSource);
    });

    test('제주에서 매일이라고 적은 시간만 확정한다', () {
      ImportRow row(String hours) => jejuRow({
        '데이터 코드': 'PT9999',
        '구분 명': '개방화장실',
        '화장실 명': '연동주민센터',
        '도로명 주소': '제주특별자치도 제주시 신대로 1',
        '지번 주소': '',
        '위도 좌표': '33.48',
        '경도 좌표': '126.49',
        '개방 시간 정보': hours,
        '화장실 소유 구분 명': '민간',
        '비상 벨 설치 여부': 'N',
        '화장실 입구 CCTV 설치 여부': 'N',
        '기저귀 교환대 설치 여부': 'N',
        '남성 대변기 수': '1',
        '여성 대변기 수': '1',
        '남성 장애인 대변기 수': '0',
        '여성 장애인 대변기 수': '0',
      });
      final facilities = row('상시');
      expect(
        (facilities.disabled, facilities.baby, facilities.cctv),
        (false, false, false),
      );
      expect(facilities.alarm, isFalse);
      expect(row('09:00~18:00').hours, (
        open: null,
        close: '09:00~18:00 (요일 확인 필요)',
      ));
      expect(row('(평일/주말)09:00~18:00').hours, (open: '09:00', close: '18:00'));
      expect(row('상시').source, '${jejuSource}_private');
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

    test('건물 표시가 아닌 글자를 다른 화장실로 읽지 않는다', () {
      expect(spotsOf('독산도서관'), isEmpty);
      expect(spotsOf('숭인1동주민센터'), isEmpty);
      expect(spotsOf('JEI PLATZ'), isEmpty);
      expect(spotsOf('서관 지하1층'), {
        '동': {'서관'},
        '층': {'-1'},
      });
      expect(spotsOf('창신주민센터(2.3층)')['층'], {'2', '3'});
      expect(spotsOf('마로니에공원(1층,B1층)')['층'], {'1', '-1'});
      expect(spotsOf('CGV 대학로점 2F')['층'], {'2'});
    });

    test('층이 한쪽에만 있거나 일부 겹치면 넣지 않는다', () {
      final pairs = {
        '독산도서관': '독산도서관(1층)',
        '숭인1동주민센터(1층)': '숭인1동 주민센터',
        '창신3동주민센터(2.3층)': '창신3동 주민센터',
        'CGV 대학로점': 'CGV 대학로점 2F',
        '마로니에공원(1층,B1층)': '마로니에공원(지하1층)',
        '강북경찰서 화장실(본관 1층)': '서울강북경찰서 본관 화장실',
      };
      pairs.forEach((added, existing) {
        expect(
          _one(_row(added), [_existing(existing)]).verdict,
          isNot(Verdict.add),
          reason: added,
        );
      });
      expect(
        _one(_row('상도빌딩 별관'), [_existing('상도빌딩 본관')]).verdict,
        Verdict.add,
      );
    });

    test('제N동과 N동, 근린공원과 공원은 같은 이름으로 본다', () {
      expect(normalizeName('왕십리제2동주민센터'), normalizeName('왕십리2동 주민센터'));
      expect(normalizeName('무학봉근린공원'), normalizeName('무학봉공원'));
    });

    test('지하가 붙은 주소와 조금 떨어진 같은 역은 확인으로 둔다', () {
      const far = 37.5125; // 약 280m
      expect(
        _one(_row('대림역 화장실'), [
          _existing('대림역 화장실(1)', address: '서울특별시 동작구 상도로 지하10', lat: far),
        ]).reason,
        contains('주소가 같고'),
      );
      expect(
        _one(_row('역촌역'), [
          _existing('6호선 역촌역', address: '서울특별시 동작구 다른로 3', lat: far),
        ]).reason,
        contains('같은 역'),
      );
      expect(
        _one(_row('이수역(4호선)'), [
          _existing('7호선 이수역', address: '서울특별시 동작구 다른로 3', lat: far),
        ]).verdict,
        Verdict.add,
      );
    });

    test('의심 좌표와 같은 자리의 행도 미룬다', () {
      final result = decide(
        [_row('월드컵경기장역(1)', id: '293367'), _row('월드컵경기장역', id: '293368')],
        [],
        _boundaries,
      );
      expect(result.map((d) => d.verdict), everyElement(Verdict.review));
    });

    test('기존 앱 행과 같은 곳으로 보이는 번호는 확인으로 둔다', () {
      for (final id in [
        '290059', '290012', '290073', '290136', '290771', '290869', //
      ]) {
        expect(_one(_row('이름 $id', id: id)).verdict, Verdict.review);
      }
    });

    test('공공·민간 구분이 없으면 확인으로 둔다', () {
      expect(_one(_row('상도빌딩', isPrivate: null)).verdict, Verdict.review);
    });
  });

  test('주소 비교 키', () {
    expect(addressKeysOf('서울특별시 중구 을지로 지하 42'), {'중구|을지로 42-0'});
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

    test('공공 되돌리기가 민간 행을 건드리지 않는다', () {
      final private = seoulRow(_seoulCsv());
      expect(buildRollbackSql(rows), isNot(contains('_private')));
      expect(
        buildRollbackSql([private]),
        contains("where external_source in ('${seoulSource}_private');"),
      );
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
