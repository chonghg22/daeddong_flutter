import 'address.dart';
import 'geo.dart';
import 'hours.dart';
import 'points.dart';
import 'records.dart';

/// 새 행안부 API(public_restroom_info_v2)의 한 행을 앱 형식으로 바꾼다.
///
/// 전화번호와 관리기관 칸은 받을 때 버린다. 여기서도 읽지 않는다.
ImportRow nationalRow(
  Map<String, dynamic> r,
  Located? located, {
  String? managingRegion,
}) {
  String text(String key) =>
      '${r[key] ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim();
  int count(String key) => int.tryParse(text(key)) ?? 0;
  final road = text('LCTN_ROAD_NM_ADDR'), lot = text('LCTN_LOTNO_ADDR');
  final name = text('RSTRM_NM');
  final region = regionOf(road) ?? regionOf(lot) ?? managingRegion;
  final isPrivate = text('RSTRM_PSN_SE_NM') == '민간';
  final type = text('SE_NM');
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
    hours: withoutGuessing(
      nationalHours(text('OPN_HR'), text('OPN_HR_DTL')),
      name: name,
      // 원본의 '공중화장실' 은 시설 종류가 아니라 법의 구분이라 이름으로 본다.
      facility: _openDaily.hasMatch(name) ? '공원 및 하천변' : '',
      isPrivate: isPrivate,
    ),
    countMan: int.tryParse(text('MALE_TOILT_CNT')),
    countWomen: int.tryParse(text('FEMALE_TOILT_CNT')),
    baby: text('DIAP_EXCHCON_EN') == 'Y',
    disabled:
        count('MALE_FRDBL_TOILT_CNT') + count('FEMALE_FRDBL_TOILT_CNT') > 0,
    cctv: text('RSTRM_ENTRAN_CCTV_INSTL_EN') == 'Y',
    alarm: text('EMRGNCBLL_INSTL_YN') == 'Y',
    approximate: located?.precision == Precision.neighbor,
  );
}

/// 쉬는 날 없이 여는 것이 보통인 곳.
final _openDaily = RegExp(r'공원|해수욕장|해변|휴게소|터미널|주차장|역(?![가-힣])');

/// 일반에 열지 않는 곳인지. 넣지 않는다.
bool isNotOpen(Map<String, dynamic> r) => [
  r['OPN_HR'],
  r['OPN_HR_DTL'],
].any((v) => RegExp('미개방|폐쇄').hasMatch('${v ?? ''}'));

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
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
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
    // '상시' 인데 시간이 따로 적혀 있으면 어느 쪽이 맞는지 모른다.
    return textHours('상시 / $text');
  }
  if (category == '불규칙') return (open: '불규칙', close: null);
  if (meansAllDay) return allDayHours;
  final hours = definiteHours(text);
  if (hours == (open: '00:00', close: '00:00')) return allDayHours;
  if (hours != null) return hours;
  // '-', '정시' 는 뜻이 없다.
  return RegExp(r'[가-힣]|\d\D+\d').hasMatch(text) && text != '정시'
      ? textHours(text)
      : unknownHours;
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
