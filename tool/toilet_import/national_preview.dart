// 새 행안부 API 자료에서 앱에 없는 행을 찾고 좌표를 붙여 미리 본다.
// DB 에 접속하지 않는다. 사용법은 같은 폴더의 README.md.
import 'dart:convert';
import 'dart:io';

import 'src/address.dart';
import 'src/csv.dart';
import 'src/filter.dart';
import 'src/national.dart';
import 'src/points.dart';
import 'src/records.dart';
import 'src/report.dart';
import 'src/sql.dart';

const _checkPoints = {
  '수원역': (37.2659, 127.0001),
  '판교역': (37.3948, 127.1112),
  '부천시청': (37.5035, 126.7660),
  '청주 성안길': (36.6350, 127.4890),
  '천안역': (36.8100, 127.1465),
  '전주 한옥마을': (35.8150, 127.1530),
  '김해시청': (35.2285, 128.8893),
};

Future<void> main(List<String> args) async {
  const required = [
    '--national',
    '--points',
    '--existing',
    '--boundaries',
    '--out',
  ];
  const optional = [
    '--entrances',
    '--planned',
    '--held',
    '--region',
    '--facility-no',
  ];
  final options = <String, String>{};
  var writeSql = false;
  for (var i = 0; i < args.length; i++) {
    if ([...required, ...optional].contains(args[i]) && i + 1 < args.length) {
      options[args[i]] = args[++i];
    } else if (args[i] == '--write-sql') {
      writeSql = true;
    } else {
      _fail('알 수 없는 인자: ${args[i]}');
    }
  }
  final missing = required.where((k) => !options.containsKey(k));
  if (missing.isNotEmpty) _fail('필요한 인자: ${missing.join(' ')}');

  final facilityNo = options['--facility-no'] ?? 'keep';
  if (!const {'keep', 'null'}.contains(facilityNo)) {
    _fail('--facility-no 는 keep 이나 null 입니다.');
  }

  final raw = _readJsonLines(options['--national']!);
  final existing = [
    for (final j in _readJsonLines(options['--existing']!))
      ExistingRow.fromJson(j),
  ];
  // 먼저 넣기로 한 서울·제주 행도 이미 있는 것으로 본다.
  final planned = [
    if (options['--planned'] case final path?)
      for (final (i, r) in parseCsv(File(path).readAsStringSync()).indexed)
        ExistingRow.fromJson({
          'seq': -1 - i,
          'name': r['name'],
          'address': r['address'],
          'latitude': r['lat'],
          'longitude': r['lng'],
          'open_yn': 'Y',
        }),
  ];
  final points = await AddressPoints.read(File(options['--points']!));
  final entrances = switch (options['--entrances']) {
    final path? => await AddressPoints.read(File(path)),
    null => null,
  };

  final linked = linkedNumbers(raw, existing);
  final managing = _managingRegions(raw);
  final hidden = {
    for (final e in existing)
      if (!e.visible) '${regionOf(e.address)}|${normalizeForLink(e.name)}',
  };
  final held = {
    if (options['--held'] case final path?)
      for (final r in parseCsv(File(path).readAsStringSync()))
        '${regionOf(r['address']!)}|${normalizeForLink(r['name']!)}',
  };
  final rows = <ImportRow>[];
  final early = <Decision>[];
  for (final r in raw) {
    if (linked.contains('${r['MNG_NO']}')) continue;
    final road = '${r['LCTN_ROAD_NM_ADDR'] ?? ''}';
    final lot = '${r['LCTN_LOTNO_ADDR'] ?? ''}';
    final managed = managing['${r['OPN_ATMY_GRP_CD']}'];
    final region = regionOf(road) ?? regionOf(lot) ?? managed;
    if (options['--region'] case final only? when only != region) continue;
    final (:located, :conflict) = chooseLocated(
      entrances?.locate(road, lot, fallbackRegion: managed),
      points.locate(road, lot, fallbackRegion: managed),
    );
    final row = nationalRow(
      r,
      located,
      managingRegion: managed,
      sourcesConflict: conflict,
      noIsUnknown: facilityNo == 'null',
      metersFromVillage: located == null
          ? null
          : points.metersFromVillage(
              located.lat,
              located.lng,
              road,
              lot,
              fallbackRegion: managed,
            ),
    );
    if (isNotOpen(r)) {
      early.add(Decision(row, Verdict.drop, '미개방'));
    } else if (isRestricted(row.name)) {
      early.add(Decision(row, Verdict.drop, '일반인이 들어갈 수 없는 곳'));
    } else if (hidden.contains('$region|${normalizeForLink(row.name)}')) {
      early.add(Decision(row, Verdict.review, '지도에 안 나오는 기존 행과 이름이 같음'));
    } else if (held.contains('$region|${normalizeForLink(row.name)}')) {
      early.add(Decision(row, Verdict.review, '서울·제주 자료에서 미룬 행과 이름이 같음'));
    } else if (holdReason(row) case final reason?) {
      early.add(Decision(row, Verdict.review, reason));
    } else {
      rows.add(row);
    }
  }
  final boundaries = NationalBoundaries.fromGeoJson(
    jsonDecode(File(options['--boundaries']!).readAsStringSync())
        as Map<String, dynamic>,
  ).forRows(rows);
  final decisions = [
    ...early,
    ...decide(rows, [...existing, ...planned], boundaries),
  ];
  final added = [
    for (final d in decisions)
      if (d.verdict == Verdict.add) d.row,
  ];

  final out = Directory(options['--out']!)..createSync(recursive: true);
  writeList(out, 'add.csv', decisions, Verdict.add);
  writeList(out, 'dropped.csv', decisions, Verdict.drop);
  writeList(out, 'review.csv', decisions, Verdict.review);
  final summary =
      '전국 ${raw.length}행, 기존 앱 행과 이어짐 ${linked.length}행, '
      '새 행 ${decisions.length}행\n\n'
      '${buildSummary(decisions, added, [...existing, ...planned], _checkPoints)}';
  File('${out.path}/summary.md').writeAsStringSync(summary);
  stdout.write(summary);

  if (writeSql) {
    for (final (name, isPrivate) in [('public', false), ('private', true)]) {
      final load = added.where((r) => r.isPrivate == isPrivate).toList();
      File('${out.path}/load_$name.sql').writeAsStringSync(buildLoadSql(load));
      File(
        '${out.path}/rollback_$name.sql',
      ).writeAsStringSync(buildRollbackSql(load));
    }
    stdout.writeln('\nSQL 을 파일로 썼습니다. 실행하지는 않았습니다.');
  }
}

/// 지자체 코드마다 주소에 가장 많이 나온 시군구.
Map<String, String> _managingRegions(List<Map<String, dynamic>> rows) {
  final counts = <String, Map<String, int>>{};
  for (final r in rows) {
    final region =
        regionOf('${r['LCTN_ROAD_NM_ADDR'] ?? ''}') ??
        regionOf('${r['LCTN_LOTNO_ADDR'] ?? ''}');
    if (region == null) continue;
    final c = counts['${r['OPN_ATMY_GRP_CD']}'] ??= {};
    c[region] = (c[region] ?? 0) + 1;
  }
  return counts.map(
    (code, c) => MapEntry(
      code,
      c.entries.reduce((a, b) => a.value >= b.value ? a : b).key,
    ),
  );
}

List<Map<String, dynamic>> _readJsonLines(String path) => [
  for (final line in File(path).readAsLinesSync())
    if (line.isNotEmpty) jsonDecode(line) as Map<String, dynamic>,
];

Never _fail(String message) {
  stderr.writeln('''
$message

dart run tool/toilet_import/national_preview.dart \\
  --national <전국.jsonl> --points <좌표.tsv> --existing <toilet.jsonl> \\
  --boundaries <시군구 GeoJSON> --out <결과 폴더> \\
  [--entrances <출입구 좌표.tsv>] \\
  [--planned <서울·제주 add.csv>] [--held <서울·제주 review.csv>] [--region '경기 수원시'] \\
  [--facility-no keep|null] [--write-sql]
''');
  exit(64);
}
