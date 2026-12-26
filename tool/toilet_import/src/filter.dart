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

  final decisions = <Decision>[];
  for (final row in rows) {
    final invalid = _checkPlace(row, boundaries);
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

Decision? _checkPlace(ImportRow row, Map<String, Boundary> boundaries) {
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
  final held = heldIds['${row.source} ${row.id}'];
  if (held != null) return Decision(row, Verdict.review, '좌표 대조에서 어긋남', held);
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

Decision _checkType(ImportRow row) => row.isPrivate == null
    ? Decision(row, Verdict.review, '공공·민간 구분 없음')
    : Decision(row, Verdict.add);

(Verdict, String) _compare(_Place a, _Place b) {
  final meters = distanceMeters(a.lat, a.lng, b.lat, b.lng);
  final sameName = a.nameKey == b.nameKey;
  final sameAddress = a.addressKeys.any(b.addressKeys.contains);

  // 한 건물의 다른 층·동·승강장은 서로 다른 화장실이다.
  if (!sameName && a.spots.isNotEmpty && b.spots.isNotEmpty) {
    if (a.baseKey == b.baseKey || sameAddress) {
      if (!_setEquals(a.spots, b.spots)) return (Verdict.add, '');
    }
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
  final similar = a.isSimilarTo(b);
  // 한쪽에만 층이나 출구가 적혀 있으면 같은 곳인지 단정하지 않는다.
  if (similar && !_setEquals(a.spots, b.spots) && meters <= _samePlaceMeters) {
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
  if (sameName && meters <= _nearbyNameMeters && a.nameKey.length >= 4) {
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
  final Set<String> spots;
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
       baseKey = normalizeName(name.replaceAll(_spot, '')),
       spots = {for (final m in _spot.allMatches(name)) m[0]!},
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

/// 층, 동, 호선, 승강장, 번호처럼 같은 건물 안의 다른 곳을 가리키는 말.
final _spot = RegExp(
  r'지하\s*\d+층|[Bb]\d+층?|\d+층|\d+동|\d+호|\d+번|\d+호선|\(\d+\)|[A-Z](?=\s|$|\))'
  r'|내선|외선|상선|하선|대합실|승강장|본관|별관|신관|동관|서관|남측|북측|동측|서측|\d+$',
);

String normalizeName(String name) => name
    .toLowerCase()
    .replaceAll(RegExp(r'공중\s*화장실|개방\s*화장실|화장실'), '')
    .replaceAll(RegExp(r'[^0-9a-z가-힣]'), '');

final _road = RegExp(r'([가-힣0-9]+(?:로|길))\s*(지하)?\s*(\d+)(?:-(\d+))?(?!\d)');
final _lot = RegExp(
  r'([가-힣]+[0-9]*(?:동|가|리))\s+(산)?\s*(\d+)(?:-(\d+))?(?!\d)(?!\s*[층동호가])',
);

/// 주소를 '시군구|도로 번호' 와 '시군구|동 번지' 꼴로 바꾼다.
Set<String> addressKeysOf(String address) {
  final text = address.replaceAll(RegExp(r'\s+'), ' ').trim();
  final region = RegExp(r'(\S+?(?:시|구|군))(?=\s)').allMatches(text);
  if (region.isEmpty) return {};
  final area = region.last[1]!;
  final keys = <String>{};
  final road = _road.firstMatch(text);
  if (road != null) {
    keys.add('$area|${road[1]}${road[2] ?? ''} ${road[3]}-${road[4] ?? 0}');
  }
  final lot = _lot.firstMatch(text);
  if (lot != null) {
    keys.add('$area|${lot[1]}${lot[2] ?? ''} ${lot[3]}-${lot[4] ?? 0}');
  }
  return keys;
}

(int, int) _cell(double lat, double lng) =>
    ((lat * 100).floor(), (lng * 80).floor());

bool _setEquals(Set<String> a, Set<String> b) =>
    a.length == b.length && a.containsAll(b);
