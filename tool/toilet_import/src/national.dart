import 'address.dart';
import 'geo.dart';
import 'hours.dart';
import 'ownership.dart';
import 'points.dart';
import 'records.dart';

/// 새 행안부 API(public_restroom_info_v2)의 한 행을 앱 형식으로 바꾼다.
///
/// 전화번호와 관리기관 칸은 받을 때 버린다. 여기서도 읽지 않는다.
/// [noIsUnknown] 이면 원본의 'N' 도 모르는 것으로 보고 시설 칸에 '있음' 만 남긴다.
ImportRow nationalRow(
  Map<String, dynamic> r,
  Located? located, {
  String? managingRegion,
  double? metersFromVillage,
  bool sourcesConflict = false,
  bool noIsUnknown = false,
}) {
  String text(String key) =>
      '${r[key] ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim();

  // 'N' 인데 설치 장소가 적혀 있으면 어느 쪽이 맞는지 모른다.
  bool? facility(String key, [String? place]) {
    final answer = yesNo(text(key));
    return answer == false && place != null && text(place).isNotEmpty
        ? null
        : answer;
  }

  bool? stated(bool? answer) => noIsUnknown && answer == false ? null : answer;

  final road = text('LCTN_ROAD_NM_ADDR'), lot = text('LCTN_LOTNO_ADDR');
  final name = text('RSTRM_NM');
  final region = regionOf(road) ?? regionOf(lot) ?? managingRegion;
  final isPrivate = text('RSTRM_PSN_SE_NM') == '민간' || looksPrivate(name);
  final type = text('SE_NM');
  final hours = nationalHours(text('OPN_HR'), text('OPN_HR_DTL'));
  return ImportRow(
    source: sourceFor(nationalSource, isPrivate),
    id: text('MNG_NO'),
    name: name,
    lat: located?.lat,
    lng: located?.lng,
    road: road,
    lot: lot,
    si: sidoNameOf(regionOf(road) != null ? road : lot, region),
    gungu: region?.split(' ').last ?? '',
    managingGu: managingRegion?.split(' ').last,
    toiletType: type.isEmpty ? '공중화장실' : type,
    isPrivate: isPrivate,
    facility: type,
    hours: isPrivate && hours == allDayHours
        // 민간 건물의 '상시' 는 밤새 연다는 근거로 약하다.
        ? (opensAtNight(name) ? hours : textHours('24시간 (야간 확인 필요)'))
        : withoutGuessing(
            hours,
            name: name,
            // 원본의 '공중화장실' 은 시설 종류가 아니라 법의 구분이라 이름으로 본다.
            facility: _openDaily.hasMatch(name) ? '공원 및 하천변' : '',
            isPrivate: isPrivate,
          ),
    countMan: int.tryParse(text('MALE_TOILT_CNT')),
    countWomen: int.tryParse(text('FEMALE_TOILT_CNT')),
    baby: stated(facility('DIAP_EXCHCON_EN', 'DIAP_EXCHCON_PLC')),
    disabled: stated(
      disabledFromCounts(
        disabledToilets: [
          text('MALE_FRDBL_TOILT_CNT'),
          text('FEMALE_FRDBL_TOILT_CNT'),
        ],
        disabledUrinals: text('MALE_FRDBL_URNL_CNT'),
        others: [
          text('MALE_TOILT_CNT'),
          text('MALE_URNL_CNT'),
          text('FEMALE_TOILT_CNT'),
        ],
      ),
    ),
    cctv: stated(facility('RSTRM_ENTRAN_CCTV_INSTL_EN')),
    alarm: stated(facility('EMRGNCBLL_INSTL_YN', 'EMRGNCBLL_INSTL_PLC')),
    coordinateDoubt: switch (located?.precision) {
      Precision.neighbor => '좌표가 같은 길의 이웃 건물',
      Precision.lot => '지번으로만 찾은 좌표',
      _ when sourcesConflict => '두 좌표 자료가 200m 넘게 다름',
      _ when (metersFromVillage ?? 0) > villageToleranceMeters =>
        '좌표가 주소의 동·리에서 1km 넘게 떨어짐',
      _ => null,
    },
  );
}

/// 쉬는 날 없이 여는 것이 보통인 곳.
final _openDaily = RegExp(r'공원|해수욕장|해변|휴게소|터미널|주차장|역(?![가-힣])');

/// 이보다 멀면 도로명으로 찾은 좌표라도 믿지 않는다.
const villageToleranceMeters = 1000.0;

/// 일반에 열지 않는 곳인지. 넣지 않는다.
bool isNotOpen(Map<String, dynamic> r) =>
    [
      r['OPN_HR'],
      r['OPN_HR_DTL'],
    ].any((v) => RegExp('미개방|폐쇄').hasMatch('${v ?? ''}')) ||
    RegExp(r'직원\s*(용|전용)|\S\s직원\)').hasMatch('${r['RSTRM_NM'] ?? ''}');

/// 관리번호. 지역이 합쳐지면 가운데 지자체 코드만 바뀌므로 따로 비교한다.
final _maNum = RegExp(r'^(\d{4})(\d{7})(\d{7})$');

/// 새 API 행 가운데 앱의 기존 행과 같은 행의 관리번호.
Set<String> linkedNumbers(
  List<Map<String, dynamic>> rows,
  List<ExistingRow> existing,
) {
  final known = {for (final e in existing) ?e.maNum: e};
  final numbers = {for (final r in rows) '${r['MNG_NO']}'};
  final linked = numbers.where(known.containsKey).toSet();

  String? moved(String number, String name) {
    final m = _maNum.firstMatch(number);
    return m == null ? null : '${m[1]}|${m[3]}|${normalizeForLink(name)}';
  }

  final waiting = {
    for (final e in known.values)
      if (!numbers.contains(e.maNum)) ?moved(e.maNum!, e.name),
  };
  final candidates = <String, List<String>>{};
  for (final r in rows) {
    final number = '${r['MNG_NO']}';
    if (linked.contains(number)) continue;
    final key = moved(number, '${r['RSTRM_NM']}');
    if (key != null) (candidates[key] ??= []).add(number);
  }
  for (final key in waiting) {
    final found = candidates[key];
    if (found?.length == 1) linked.add(found!.single);
  }
  return linked;
}

String normalizeForLink(String name) =>
    name.replaceAll(RegExp(r'[^0-9A-Za-z가-힣]'), '');

/// '정시', '상시' 같은 구분과 상세 시간을 앱의 두 칸으로 바꾼다.
Hours nationalHours(String category, String detail) {
  var text = detail
      .replaceAll(RegExp('[∼～〜–—]'), '~')
      .replaceAll(':.', ':')
      .replaceAll(RegExp(r'(?<=\d)[;"](?=\d)'), ':')
      .replaceAll('-~', '~')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceFirst(RegExp("^'"), '')
      .trim();
  // 여는 괄호 없이 끝에만 남은 괄호.
  if (text.endsWith(')') &&
      ')'.allMatches(text).length == '('.allMatches(text).length + 1 &&
      !RegExp(
        r'[가-힣]\)',
      ).hasMatch(text.replaceAll(RegExp(r'\([^()]*\)'), ''))) {
    text = text.substring(0, text.length - 1);
  }
  final wrapped = RegExp(r'^(?:정시|상시) ?\(([^()]*)\)$').firstMatch(text);
  if (wrapped != null) text = wrapped[1]!.trim();
  final compact = RegExp(
    r'^(\d{2})(\d{2}) ?[~-] ?(\d{2})(\d{2})$',
  ).firstMatch(text);
  if (compact != null) {
    text = '${compact[1]}:${compact[2]}~${compact[3]}:${compact[4]}';
  }
  const allDay = {'상시', '24시간', '24시', '24', '상시개방', '24시간개방', '24시간 개방'};
  final meansAllDay = allDay.contains(text);

  if (category == '상시') {
    if (text.isEmpty || text == '-' || meansAllDay || text == '연중무휴') {
      return allDayHours;
    }
    final hours = definiteHours(text);
    if (hours == allDayHours || hours == (open: '00:00', close: '00:00')) {
      return allDayHours;
    }
    if (_meaningless(text)) return unknownHours;
    // '상시' 인데 시간이 따로 적혀 있으면 어느 쪽이 맞는지 모른다.
    return textHours('상시 / $text');
  }
  if (category == '불규칙') return (open: '불규칙', close: null);
  if (meansAllDay) return allDayHours;
  final hours = definiteHours(text);
  if (hours == (open: '00:00', close: '00:00')) return allDayHours;
  if (hours != null) return hours;
  return _meaningless(text) ? unknownHours : textHours(text);
}

/// 보여 줘도 언제 여는지 알 수 없는 문구.
///
/// '8시간', '26시간' 은 길이만 적은 것이고, '09:00' 은 한쪽만 적은 것이다.
/// '~18:' 이나 '2100' 처럼 숫자가 깨진 시간은 고쳐 읽지 않는다.
bool _meaningless(String text) =>
    !RegExp(r'[가-힣]|\d\D+\d').hasMatch(text) ||
    const {'정시', '기타', '시간', '-시간', '평일정시'}.contains(text) ||
    RegExp(r'^\d+ ?시간( ?\d+분)?$').hasMatch(text) ||
    RegExp(r'^\d{1,2}(:\d{2}){1,2}$').hasMatch(text) ||
    RegExp(r':(?!\d\d(?!\d))|(?<!\d):|(?<![\d:])\d{4}(?!\d)').hasMatch(text) ||
    _endsBeforeStart(text);

/// '9:00-5:00' 처럼 오전·오후가 빠져 거꾸로 읽히는 시간.
bool _endsBeforeStart(String text) {
  final m = RegExp(
    r'^(\d{1,2}):\d{2} ?[~-] ?(\d{1,2}):\d{2}$',
  ).firstMatch(text);
  return m != null && int.parse(m[2]!) < int.parse(m[1]!);
}

/// 2018년 경계 자료를 지금의 시군구 이름으로 찾는다.
class NationalBoundaries {
  final Map<String, Boundary> _byRegion;
  final Map<String, Boundary> _bySido;

  NationalBoundaries._(this._byRegion, this._bySido);

  static const _codes = {
    '11': '서울', '21': '부산', '22': '대구', '23': '인천', '24': '전남광주', //
    '25': '대전', '26': '울산', '29': '세종', '31': '경기', '32': '강원',
    '33': '충북', '34': '충남', '35': '전북', '36': '전남광주', '37': '경북',
    '38': '경남', '39': '제주',
  };

  factory NationalBoundaries.fromGeoJson(Map<String, dynamic> json) {
    final regions = <String, List<List<List<double>>>>{};
    final sidos = <String, List<List<List<double>>>>{};
    for (final feature in json['features'] as List) {
      final properties = feature['properties'] as Map;
      final name = '${properties['name']}';
      final sido = name == '군위군'
          ? '대구'
          : _codes['${properties['code']}'.substring(0, 2)];
      if (sido == null) continue;
      final rings = Boundary.fromGeometry(
        feature['geometry'] as Map<String, dynamic>,
      ).rings;
      // '수원시장안구' 는 '수원시' 로 묶는다.
      final city = RegExp(r'^(\S+?시)\S+구$').firstMatch(name)?[1] ?? name;
      (regions['$sido $city'] ??= []).addAll(rings);
      (sidos[sido] ??= []).addAll(rings);
    }
    Map<String, Boundary> wrap(Map<String, List<List<List<double>>>> m) =>
        m.map((k, v) => MapEntry(k, Boundary(v)));
    return NationalBoundaries._(wrap(regions), wrap(sidos));
  }

  /// 새로 생긴 구는 경계가 없어 시도 경계로 대신한다.
  Map<String, Boundary> forRows(Iterable<ImportRow> rows) => {
    for (final r in rows)
      if (regionOf('${r.si} ${r.gungu}') case final region?)
        '${r.si} ${r.gungu}':
            ?(_byRegion[region] ?? _bySido[region.split(' ').first]),
  };
}
