import 'address.dart';
import 'geo.dart';
import 'held.dart';
import 'records.dart';

enum Verdict { add, drop, review }

class Decision {
  final ImportRow row;
  final Verdict verdict;

  /// 거르거나 미룬 이유. 넣는 행이면 빈 문자열.
  final String reason;

  /// 겹친 상대와 거리 등 사람이 확인할 때 볼 내용.
  final String detail;

  const Decision(this.row, this.verdict, [this.reason = '', this.detail = '']);
}

/// 이 거리 안의 구 경계 밖은 경계 자료의 오차로 본다.
const boundaryToleranceMeters = 100.0;
const _samePlaceMeters = 200.0;
const _sameSpotMeters = 30.0;
const _nearbyNameMeters = 1000.0;

/// 공개 파일의 행을 넣을 것, 뺄 것, 사람이 볼 것으로 나눈다.
///
/// 확실할 때만 넣거나 뺀다. 나머지는 이유를 붙여 [Verdict.review] 로 둔다.
List<Decision> decide(
  List<ImportRow> rows,
  List<ExistingRow> existing,
  Map<String, Boundary> boundaries,
) {
  final visible = [
    for (final e in existing)
      if (e.visible) _Place(e.name, e.address, e.lat!, e.lng!, '기존 ${e.seq}'),
  ];
  final byCell = <(int, int), List<_Place>>{};
  final byAddress = <String, List<_Place>>{};
  void index(_Place p) {
    byCell.putIfAbsent(_cell(p.lat, p.lng), () => []).add(p);
    for (final key in p.addressKeys) {
      byAddress.putIfAbsent(key, () => []).add(p);
    }
  }

  visible.forEach(index);

  final suspectSpots = {
    for (final row in rows)
      if (suspectCoordinates.containsKey(row.id)) (row.lat, row.lng),
  };

  final decisions = <Decision>[];
  for (final row in rows) {
    final invalid = _checkPlace(row, boundaries, suspectSpots);
    if (invalid != null) {
      decisions.add(invalid);
      continue;
    }
    final place = _Place(
      row.name,
      row.address,
      row.lat!,
      row.lng!,
      '파일 ${row.id}',
      extraAddress: row.lot,
      fromFile: true,
    );
    final (y, x) = _cell(place.lat, place.lng);
    final candidates = <_Place>{
      for (var i = -1; i <= 1; i++)
        for (var j = -1; j <= 1; j++) ...?byCell[(y + i, x + j)],
      for (final key in place.addressKeys) ...?byAddress[key],
    };

    Decision? drop, review;
    var dropAt = double.infinity, reviewAt = double.infinity;
    for (final other in candidates) {
      final (verdict, reason) = _compare(place, other);
      if (verdict == Verdict.add) continue;
      final meters = distanceMeters(place.lat, place.lng, other.lat, other.lng);
      final decision = Decision(
        row,
        verdict,
        '${other.fromFile ? '파일 안' : '기존 앱 행'}: $reason',
        '${other.label} "${other.name}" ${meters.round()}m',
      );
      if (verdict == Verdict.drop && meters < dropAt) {
        (drop, dropAt) = (decision, meters);
      } else if (verdict == Verdict.review && meters < reviewAt) {
        (review, reviewAt) = (decision, meters);
      }
    }
    final result = drop ?? review ?? _checkType(row);
    decisions.add(result);
    // 빠진 행과도 비교하면 이유가 연쇄되므로 넣기로 한 행만 색인한다.
    if (result.verdict == Verdict.add) index(place);
  }
  return decisions;
}

Decision? _checkPlace(
  ImportRow row,
  Map<String, Boundary> boundaries,
  Set<(double?, double?)> suspectSpots,
) {
  final lat = row.lat, lng = row.lng;
  if (lat == null || lng == null) {
    return Decision(row, Verdict.drop, '좌표 없음');
  }
  if (lat < 33 || lat > 39.5 || lng < 124 || lng > 132) {
    return Decision(row, Verdict.drop, '국내 범위 밖 좌표', '$lat, $lng');
  }
  if (row.name.isEmpty || row.address.isEmpty) {
    return Decision(row, Verdict.review, '이름이나 주소 없음');
  }
  final suspect = suspectCoordinates[row.id];
  if (suspect != null) {
    return Decision(row, Verdict.review, '좌표 대조에서 어긋남', suspect);
  }
  if (suspectSpots.contains((lat, lng))) {
    return Decision(row, Verdict.review, '의심 좌표와 같은 좌표');
  }
  final duplicate = suspectDuplicates[row.id];
  if (duplicate != null) {
    return Decision(row, Verdict.review, '사람이 찾은 겹침 의심', duplicate);
  }
  if (namesPerson.contains(row.id)) {
    return Decision(row, Verdict.review, '이름에 개인 이름이 들어 있음');
  }
  if (row.managingGu != null && row.managingGu != row.gungu) {
    return Decision(
      row,
      Verdict.review,
      '관리 구와 주소의 구가 다름',
      '관리 ${row.managingGu}, 주소 ${row.gungu}',
    );
  }
  final boundary = boundaries['${row.si} ${row.gungu}'];
  if (boundary == null) {
    return Decision(row, Verdict.review, '주소의 시군구를 알 수 없음', row.gungu);
  }
  final outside = boundary.metersOutside(lat, lng);
  if (outside > boundaryToleranceMeters) {
    // 부두나 작은 섬은 경계 자료에 없을 수 있어 1km 까지는 사람이 본다.
    final near = outside <= 1000;
    return Decision(
      row,
      near ? Verdict.review : Verdict.drop,
      near ? '주소의 시군구 경계 바로 밖 좌표' : '주소의 시군구 밖 좌표',
      '${row.gungu} 경계에서 ${outside.round()}m',
    );
  }
  return null;
}

Decision _checkType(ImportRow row) {
  if (row.isPrivate == null) {
    return Decision(row, Verdict.review, '공공·민간 구분 없음');
  }
  if (row.coordinateDoubt case final doubt?) {
    return Decision(row, Verdict.review, doubt);
  }
  return Decision(row, Verdict.add);
}

(Verdict, String) _compare(_Place a, _Place b) {
  final meters = distanceMeters(a.lat, a.lng, b.lat, b.lng);
  final sameName = a.nameKey == b.nameKey;
  final sameBase = a.baseKey == b.baseKey;
  final sameAddress = a.addressKeys.any(b.addressKeys.contains);
  final similar = a.isSimilarTo(b);

  // 한 건물의 다른 층·동·승강장은 서로 다른 화장실이다.
  if ((sameBase || similar || sameAddress) && _clearlyApart(a.spots, b.spots)) {
    return (Verdict.add, '');
  }

  if (sameName && b.fromFile && !sameAddress && meters > 50) {
    return (Verdict.review, '이름이 같고 주소가 다름');
  }
  if (sameName && meters <= _samePlaceMeters) {
    return (Verdict.drop, '이름이 같고 200m 안');
  }
  if (sameName && sameAddress) {
    return (Verdict.review, '이름과 주소가 같은데 200m 넘게 떨어짐');
  }
  // 한쪽에만 층이나 출구가 적혀 있으면 같은 곳인지 단정하지 않는다.
  if (similar && !_sameSpots(a.spots, b.spots) && meters <= _samePlaceMeters) {
    return (Verdict.review, '이름이 비슷하지만 층·출구 표시가 다름');
  }
  if (similar && sameAddress && meters <= _samePlaceMeters) {
    return (Verdict.drop, '주소가 같고 이름이 비슷함');
  }
  if (similar && meters <= _sameSpotMeters) {
    return (Verdict.drop, '이름이 비슷하고 30m 안');
  }
  if (sameAddress) return (Verdict.review, '주소가 같고 이름이 다름');
  if (meters <= _sameSpotMeters) return (Verdict.review, '30m 안에 다른 이름');
  if (similar && meters <= _samePlaceMeters) {
    return (Verdict.review, '이름이 비슷하고 200m 안');
  }
  if (a.station != null && a.station == b.station && meters <= 500) {
    return (Verdict.review, '같은 역이고 500m 안');
  }
  if (sameBase && meters <= _nearbyNameMeters && a.baseKey.length >= 3) {
    return (Verdict.review, '이름이 같고 1km 안');
  }
  return (Verdict.add, '');
}

class _Place {
  final String name;
  final double lat;
  final double lng;
  final String label;
  final bool fromFile;
  final String nameKey;
  final String baseKey;
  final Map<String, Set<String>> spots;

  /// 역 이름. '7호선 이수역(1번)' 이면 '이수역'.
  final String? station;
  final Set<String> addressKeys;

  _Place(
    this.name,
    String address,
    this.lat,
    this.lng,
    this.label, {
    String extraAddress = '',
    this.fromFile = false,
  }) : nameKey = normalizeName(name),
       baseKey = normalizeName(_withoutSpots(name)),
       spots = spotsOf(name),
       station = _station.firstMatch(name.replaceAll(_line, ' '))?[1],
       addressKeys = {
         ...addressKeysOf(address),
         ...addressKeysOf(extraAddress),
       };

  bool isSimilarTo(_Place other) {
    final a = nameKey, b = other.nameKey;
    if (a == b) return true;
    final (short, long) = a.length <= b.length ? (a, b) : (b, a);
    return short.length >= 3 && long.contains(short);
  }
}

final _line = RegExp(r'\d+\s*호선');
final _station = RegExp(r'([가-힣0-9]{2,}역)(?![가-힣])');

/// 층, 동, 호선, 승강장, 번호처럼 같은 건물 안의 다른 곳을 가리키는 말.
///
/// 종류를 나눠야 '본관' 과 '1층' 을 서로 다른 곳으로 잘못 읽지 않는다.
/// 앞에 한글이 붙은 '숭인1동', '도서관' 은 건물 이름이 아니다.
final _floor = RegExp(
  r'(지하|지상|[Bb])?\s*(\d+(?:\s*[.,~]\s*(?:지하|[Bb])?\d+)*)\s*(?:층|[Ff](?![A-Za-z]))'
  r'|[Bb](\d+)(?!\d)',
);
final _spotKinds = <String, RegExp>{
  '동': RegExp(
    r'(?<![가-힣0-9])(\d{1,4}|[A-Za-z])동(?![가-힣])|본관|별관|신관|동관|(?<!도)서관',
  ),
  '구역': RegExp(r'(?<![A-Za-z])[A-Z](?![A-Za-z0-9동])'),
  '번호': RegExp(r'\((\d+)\)|(\d+)\s*(?:호선|번|호(?![가-힣]))|(?<=[가-힣\s])\d+$'),
  '방향': RegExp(r'내선|외선|상선|하선|남측|북측|동측|서측'),
  '자리': RegExp(r'대합실|승강장'),
};

Map<String, Set<String>> spotsOf(String name) {
  final result = <String, Set<String>>{};
  for (final m in _floor.allMatches(name)) {
    final floors = result.putIfAbsent('층', () => {});
    if (m[3] != null) {
      floors.add('-${m[3]}');
      continue;
    }
    var below = m[1] != null && m[1] != '지상';
    for (final part in RegExp(r'(지하|[Bb])?(\d+)').allMatches(m[2]!)) {
      below = below || part[1] != null;
      floors.add('${below ? '-' : ''}${part[2]}');
    }
  }
  final rest = name.replaceAll(_floor, ' ').trim();
  _spotKinds.forEach((kind, pattern) {
    for (final m in pattern.allMatches(rest)) {
      final digits = RegExp(r'\d+').firstMatch(m[0]!)?[0];
      result.putIfAbsent(kind, () => {}).add(digits ?? m[0]!.toUpperCase());
    }
  });
  return result;
}

String _withoutSpots(String name) {
  var text = name.replaceAll(_floor, ' ').trim();
  for (final pattern in _spotKinds.values) {
    text = text.replaceAll(pattern, ' ').trim();
  }
  return text;
}

/// 같은 종류의 표시가 양쪽에 있고 하나도 겹치지 않을 때만 다른 곳이다.
bool _clearlyApart(Map<String, Set<String>> a, Map<String, Set<String>> b) =>
    a.entries.any((e) {
      final other = b[e.key];
      return other != null && e.value.intersection(other).isEmpty;
    });

bool _sameSpots(Map<String, Set<String>> a, Map<String, Set<String>> b) =>
    a.length == b.length &&
    a.entries.every((e) {
      final other = b[e.key];
      return other != null &&
          other.length == e.value.length &&
          other.containsAll(e.value);
    });

String normalizeName(String name) => name
    .toLowerCase()
    .replaceAll(RegExp(r'공중\s*화장실|개방\s*화장실|화장실'), '')
    .replaceAll(RegExp(r'[^0-9a-z가-힣]'), '')
    // '왕십리제2동' 과 '왕십리2동', '무학봉근린공원' 과 '무학봉공원' 은 같은 이름이다.
    .replaceAllMapped(RegExp(r'제(\d+동)'), (m) => m[1]!)
    .replaceAll('근린공원', '공원');

final _road = RegExp(r'([가-힣0-9]+(?:로|길))\s*(?:지하)?\s*(\d+)(?:-(\d+))?(?!\d)');
final _lot = RegExp(
  r'([가-힣]+[0-9]*(?:동|가|리))\s+(산)?\s*(\d+)(?:-(\d+))?(?!\d)(?!\s*[층동호가])',
);

/// 주소를 '시군구|도로 번호' 와 '시군구|동 번지' 꼴로 바꾼다.
Set<String> addressKeysOf(String address) {
  final text = joinBranchRoads(address.replaceAll(RegExp(r'\s+'), ' ').trim());
  final region = RegExp(r'(\S+?(?:시|구|군))(?=\s)').allMatches(text);
  if (region.isEmpty) return {};
  final area = region.last[1]!;
  final keys = <String>{};
  final road = _road.firstMatch(text);
  if (road != null) {
    // '지하' 는 자료마다 있기도 없기도 해서 비교하지 않는다.
    keys.add('$area|${road[1]} ${road[2]}-${road[3] ?? 0}');
  }
  final lot = _lot.firstMatch(text);
  if (lot != null) {
    keys.add('$area|${lot[1]}${lot[2] ?? ''} ${lot[3]}-${lot[4] ?? 0}');
  }
  return keys;
}

(int, int) _cell(double lat, double lng) =>
    ((lat * 100).floor(), (lng * 80).floor());
