import 'hours.dart';

const seoulSource = 'seoul_oa22586';
const jejuSource = 'jejusi_15110521';
const nationalSource = 'mois_restroom_v2';

/// 민간 개방은 이름을 달리해 공공과 따로 넣고 따로 되돌린다.
String sourceFor(String base, bool? isPrivate) =>
    isPrivate == true ? '${base}_private' : base;

/// 공개 파일의 한 행을 앱의 toilet 형식으로 바꾼 것.
///
/// 전화번호, 관리기관·담당자 칸은 읽지 않는다. 개인 이름과 연락처가 섞여 있다.
class ImportRow {
  final String source;
  final String id;
  final String name;
  final double? lat;
  final double? lng;
  final String road;
  final String lot;
  final String si;
  final String gungu;
  final String toiletType;

  /// 민간 개방이면 true, 공공이면 false, 원본에 구분이 없으면 null.
  final bool? isPrivate;

  /// 좌표 대조 표본을 고르게 뽑기 위한 시설 종류.
  final String facility;
  final Hours hours;

  /// 원본의 관리 구. 주소의 구와 다르면 주소와 좌표가 함께 틀린 행일 수 있다.
  final String? managingGu;
  final int? countMan;
  final int? countWomen;
  final bool baby;
  final bool disabled;
  final bool cctv;
  final bool alarm;

  /// 좌표를 믿고 넣기 어려운 이유. 없으면 null.
  final String? coordinateDoubt;

  const ImportRow({
    required this.source,
    required this.id,
    required this.name,
    required this.lat,
    required this.lng,
    required this.road,
    required this.lot,
    required this.si,
    required this.gungu,
    required this.toiletType,
    required this.isPrivate,
    this.facility = '',
    this.hours = unknownHours,
    this.managingGu,
    this.countMan,
    this.countWomen,
    this.baby = false,
    this.disabled = false,
    this.cctv = false,
    this.alarm = false,
    this.coordinateDoubt,
  });

  String get address => road.isNotEmpty ? road : lot;
}

final _gu = RegExp(r'서울특별시\s+(\S+구)(?=\s|$)');

ImportRow seoulRow(Map<String, String> r) {
  final road = _squash(r['도로명주소']!);
  final lot = _squash(r['지번주소']!);
  final gu = _gu.firstMatch(road)?[1] ?? _gu.firstMatch(lot)?[1];
  final facility = r['소재지']!.replaceAll('|', ' ').trim();
  final type = r['유형']!.replaceAll('|', '').trim();
  final signs = r['안내표지']!;
  final isPrivate = switch (type) {
    '민간개방' => true,
    '공공개방' => false,
    _ => null,
  };
  final name = _squash(r['건물명']!);
  return ImportRow(
    source: sourceFor(seoulSource, isPrivate),
    id: r['연번']!,
    name: name,
    lat: double.tryParse(r['y 좌표']!),
    lng: double.tryParse(r['x 좌표']!),
    road: road,
    lot: lot,
    si: '서울특별시',
    gungu: gu ?? r['구 명칭']!,
    toiletType:
        type != '민간개방' && const {'공원 및 하천변', '공중화장실', '지하철'}.contains(facility)
        ? '공중화장실'
        : '개방화장실',
    isPrivate: isPrivate,
    facility: facility,
    hours: withoutGuessing(
      seoulHours(r['개방시간']!, r['소재지 용도']!),
      name: name,
      facility: facility,
      isPrivate: isPrivate ?? false,
    ),
    managingGu: r['구 명칭']!.isEmpty ? null : r['구 명칭'],
    baby: r['편의시설 (기타설비)']!.contains('기저귀'),
    disabled: r['장애인화장실 현황']!.isNotEmpty,
    cctv: signs.contains('CCTV'),
    alarm: signs.contains('비상벨'),
  );
}

ImportRow jejuRow(Map<String, String> r) {
  int count(String key) => int.tryParse(r[key]!) ?? 0;
  final isPrivate = r['화장실 소유 구분 명'] == '민간';
  final name = _squash(r['화장실 명']!);
  final facility = r['구분 명']!;
  final rawHours = r['개방 시간 정보']!;
  final hours = jejuHours(rawHours);
  return ImportRow(
    source: sourceFor(jejuSource, isPrivate),
    id: r['데이터 코드']!,
    name: name,
    lat: double.tryParse(r['위도 좌표']!),
    lng: double.tryParse(r['경도 좌표']!),
    road: _squash(r['도로명 주소']!),
    lot: _squash(r['지번 주소']!),
    si: '제주특별자치도',
    gungu: '제주시',
    toiletType: r['구분 명']!,
    isPrivate: isPrivate,
    facility: facility,
    hours: jejuStatesEveryDay(rawHours)
        ? hours
        : withoutGuessing(
            hours,
            name: name,
            facility: facility,
            isPrivate: isPrivate,
          ),
    countMan: int.tryParse(r['남성 대변기 수']!),
    countWomen: int.tryParse(r['여성 대변기 수']!),
    baby: r['기저귀 교환대 설치 여부'] == 'Y',
    disabled: count('남성 장애인 대변기 수') + count('여성 장애인 대변기 수') > 0,
    cctv: r['화장실 입구 CCTV 설치 여부'] == 'Y',
    alarm: r['비상 벨 설치 여부'] == 'Y',
  );
}

/// 앱에 이미 있는 행. 공개 `toilet` 조회 결과 한 줄.
class ExistingRow {
  final int seq;
  final String name;
  final String address;
  final double? lat;
  final double? lng;

  /// 지도 조회는 open_yn 이 Y 인 행만 돌려준다.
  final bool visible;

  /// 행안부 관리번호. 예전에 적재한 행에만 있다.
  final String? maNum;

  ExistingRow.fromJson(Map<String, dynamic> j)
    : seq = int.parse('${j['seq']}'),
      name = '${j['name'] ?? ''}',
      address = '${j['address'] ?? ''}',
      lat = double.tryParse('${j['latitude']}'),
      lng = double.tryParse('${j['longitude']}'),
      maNum = j['ma_num'] as String?,
      visible =
          j['open_yn'] == 'Y' &&
          double.tryParse('${j['latitude']}') != null &&
          double.tryParse('${j['longitude']}') != null;
}

String _squash(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();
