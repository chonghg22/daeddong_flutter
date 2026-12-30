/// 주소를 좌표 자료와 맞춰 볼 열쇠로 바꾼다.
library;

const _sido = {
  '서울특별시': '서울', '부산광역시': '부산', '대구광역시': '대구', '인천광역시': '인천', //
  '대전광역시': '대전', '울산광역시': '울산', '세종특별자치시': '세종', '경기도': '경기',
  '강원특별자치도': '강원', '강원도': '강원', '충청북도': '충북', '충청남도': '충남',
  '전북특별자치도': '전북', '전라북도': '전북', '경상북도': '경북', '경상남도': '경남',
  '제주특별자치도': '제주',
  // 2026년에 합쳐졌다. 예전 자료와 맞추려고 하나로 본다.
  '광주광역시': '전남광주', '전라남도': '전남광주', '전남광주통합특별시': '전남광주',
};

/// 앱의 `si` 칸에 넣는 시도 이름. [region] 은 [regionOf] 의 결과다.
String sidoNameOf(String address, String? region) {
  final first = address.trim().split(RegExp(r'\s+')).first;
  const renamed = {'강원도': '강원특별자치도', '전라북도': '전북특별자치도'};
  if (_sido.containsKey(first)) return renamed[first] ?? first;
  final short = region?.split(' ').first;
  if (short == '전남광주') return '전남광주통합특별시';
  return _sido.entries
          .where((e) => e.value == short && !renamed.containsKey(e.key))
          .firstOrNull
          ?.key ??
      '';
}

/// '경기 수원시' 꼴. 시 아래의 구는 버린다. 알 수 없으면 null.
String? regionOf(String address) {
  final parts = address.trim().split(RegExp(r'\s+'));
  final sido = _sido[parts.first];
  if (sido == null) return null;
  if (sido == '세종') return '세종 세종시';
  for (final part in parts.skip(1).take(3)) {
    final name = part.replaceFirst('특례시', '시');
    if (!RegExp(r'^[가-힣]+(시|군|구)$').hasMatch(name)) continue;
    final city = _districtCity['$sido $name'];
    return '$sido ${city ?? name}';
  }
  return null;
}

/// '경기도 영통구' 처럼 시를 빠뜨린 주소를 위한 표.
const _districtCity = {
  '경기 장안구': '수원시', '경기 권선구': '수원시', '경기 팔달구': '수원시', //
  '경기 영통구': '수원시', '경기 수정구': '성남시', '경기 중원구': '성남시',
  '경기 분당구': '성남시', '경기 만안구': '안양시', '경기 동안구': '안양시',
  '경기 상록구': '안산시', '경기 단원구': '안산시', '경기 덕양구': '고양시',
  '경기 일산동구': '고양시', '경기 일산서구': '고양시', '경기 처인구': '용인시',
  '경기 기흥구': '용인시', '경기 수지구': '용인시', '충북 상당구': '청주시',
  '충북 서원구': '청주시', '충북 흥덕구': '청주시', '충북 청원구': '청주시',
  '충남 동남구': '천안시', '충남 서북구': '천안시', '전북 완산구': '전주시',
  '전북 덕진구': '전주시', '경남 의창구': '창원시', '경남 성산구': '창원시',
  '경남 마산합포구': '창원시', '경남 마산회원구': '창원시', '경남 진해구': '창원시',
};

/// 도로 이름과 건물 번호, 또는 동·리와 번지.
typedef AddressKey = ({String region, String name, int main, int sub});

final _road = RegExp(
  r'([가-힣0-9.·]+(?:로|길))\s*(?:지하\s*)?(\d+)(?:\s*-\s*(\d+))?(?!\d|번길|길|로)',
);
final _lot = RegExp(
  r'([가-힣]+[0-9]*(?:동|가|리))\s*(산)?\s*(\d+)(?:\s*-\s*(\d+))?(?!\d)(?!\s*[층동호가])',
);

String _clean(String address) =>
    joinBranchRoads(address.replaceAll(RegExp(r'\([^)]*\)'), ' '));

/// '장안로 89번길 47', '사당로 2가길 102' 를 '장안로89번길 47', '사당로2가길 102' 로 붙인다.
///
/// 붙이지 않으면 '사당로 2' 라는 다른 건물로 읽는다.
String joinBranchRoads(String address) => address.replaceAllMapped(
  RegExp(r'로\s+(\d+번?[가나다라마바사아자차카타파하안]?길)'),
  (m) => '로${m[1]}',
);

AddressKey? roadKeyOf(String address, String? region) {
  final m = _road.firstMatch(_clean(address));
  if (m == null || region == null) return null;
  return (
    region: region,
    name: m[1]!,
    main: int.parse(m[2]!),
    sub: int.parse(m[3] ?? '0'),
  );
}

AddressKey? lotKeyOf(String address, String? region) {
  final m = _lot.firstMatch(_clean(address));
  if (m == null || region == null) return null;
  return (
    region: region,
    name: '${m[1]}${m[2] ?? ''}',
    main: int.parse(m[3]!),
    sub: int.parse(m[4] ?? '0'),
  );
}

final _village = RegExp(
  r'(?<=\s)([가-힣]+[0-9]*(?:동|가|리))(?=\s*(?:산\s*)?\d|\s|$)',
);

/// 지번 주소의 동·리 이름. 번지가 없어도 찾는다.
String? villageOf(String lot) =>
    _lot.firstMatch(_clean(lot))?[1] ??
    _village.allMatches(_clean(lot)).lastOrNull?[1];

/// '정자로 12 (정자동, 상가)' 처럼 도로명주소 괄호 안에 적힌 동·리.
String? villageInRoad(String road) =>
    RegExp(r'\(([가-힣]+[0-9]*(?:동|가|리))(?=[,)\s])').firstMatch(road)?[1];
