// 서울시·제주시 공개 파일을 앱의 toilet 형식으로 바꿔 미리 본다.
// DB 에 접속하지 않는다. 사용법은 같은 폴더의 README.md.
import 'dart:convert';
import 'dart:io';

import 'src/csv.dart';
import 'src/filter.dart';
import 'src/geo.dart';
import 'src/records.dart';
import 'src/sql.dart';

const _usage = '''
dart run tool/toilet_import/preview.dart \\
  --seoul <서울 CSV> --jeju <제주 CSV> --existing <toilet.jsonl> \\
  --boundaries <시군구 GeoJSON> --out <결과 폴더> [--write-sql]
''';

const _checkPoints = {
  '상도동': (37.5030, 126.9479),
  '노량진': (37.5142, 126.9423),
  '사당': (37.4766, 126.9816),
  '제주시청': (33.4996, 126.5312),
};

void main(List<String> args) {
  const paths = ['--seoul', '--jeju', '--existing', '--boundaries', '--out'];
  final options = <String, String>{};
  final flags = <String>{};
  for (var i = 0; i < args.length; i++) {
    if (paths.contains(args[i]) && i + 1 < args.length) {
      options[args[i]] = args[++i];
    } else if (args[i] == '--write-sql') {
      flags.add(args[i]);
    } else {
      _fail('알 수 없는 인자: ${args[i]}');
    }
  }
  final missing = paths.where((p) => !options.containsKey(p));
  if (missing.isNotEmpty) _fail('필요한 인자: ${missing.join(' ')}');

  final rows = [
    ...parseCsv(_readKorean(options['--seoul']!)).map(seoulRow),
    ...parseCsv(_readKorean(options['--jeju']!)).map(jejuRow),
  ];
  final existing = [
    for (final line in File(options['--existing']!).readAsLinesSync())
      if (line.isNotEmpty)
        ExistingRow.fromJson(jsonDecode(line) as Map<String, dynamic>),
  ];
  final decisions = decide(
    rows,
    existing,
    _readBoundaries(options['--boundaries']!),
  );
  final added = [
    for (final d in decisions)
      if (d.verdict == Verdict.add) d.row,
  ];

  final out = Directory(options['--out']!)..createSync(recursive: true);
  _writeList(out, 'add.csv', decisions, Verdict.add);
  _writeList(out, 'dropped.csv', decisions, Verdict.drop);
  _writeList(out, 'review.csv', decisions, Verdict.review);
  final summary = _summary(decisions, added, existing);
  File('${out.path}/summary.md').writeAsStringSync(summary);
  stdout.write(summary);

  if (flags.contains('--write-sql')) {
    for (final (name, isPrivate) in [('public', false), ('private', true)]) {
      final load = added.where((r) => r.isPrivate == isPrivate).toList();
      File('${out.path}/load_$name.sql').writeAsStringSync(buildLoadSql(load));
      File(
        '${out.path}/rollback_$name.sql',
      ).writeAsStringSync(buildRollbackSql(load));
      stdout.writeln('\n$name SQL ${load.length}행을 파일로 썼습니다. 실행하지는 않았습니다.');
    }
  }
}

Never _fail(String message) {
  stderr.writeln('$message\n\n$_usage');
  exit(64);
}

/// 두 원본은 CP949 다. UTF-8 로 바꿔 둔 파일도 받는다.
String _readKorean(String path) {
  final bytes = File(path).readAsBytesSync();
  try {
    return utf8.decode(bytes);
  } on FormatException {
    final result = Process.runSync('iconv', [
      '-f',
      'CP949',
      '-t',
      'UTF-8',
      path,
    ], stdoutEncoding: utf8);
    if (result.exitCode != 0) _fail('$path 를 읽지 못했습니다: ${result.stderr}');
    return result.stdout as String;
  }
}

Map<String, Boundary> _readBoundaries(String path) {
  final json = jsonDecode(File(path).readAsStringSync()) as Map;
  final result = <String, Boundary>{};
  for (final feature in json['features'] as List) {
    final properties = feature['properties'] as Map;
    final si = switch ('${properties['code']}'.substring(0, 2)) {
      '11' => '서울특별시',
      '39' => '제주특별자치도',
      _ => null,
    };
    if (si == null) continue;
    result['$si ${properties['name']}'] = Boundary.fromGeometry(
      feature['geometry'] as Map<String, dynamic>,
    );
  }
  return result;
}

void _writeList(
  Directory out,
  String file,
  List<Decision> decisions,
  Verdict verdict,
) {
  File('${out.path}/$file').writeAsStringSync(
    toCsv([
      [
        'source', 'id', 'gungu', 'name', 'address', 'lat', 'lng', 'type', //
        'private', 'facility', 'open_time', 'close_time', 'reason', 'detail',
      ],
      for (final d in decisions)
        if (d.verdict == verdict)
          [
            d.row.source, d.row.id, d.row.gungu, d.row.name, d.row.address, //
            d.row.lat, d.row.lng, d.row.toiletType, d.row.isPrivate,
            d.row.facility, d.row.hours.open, d.row.hours.close,
            d.reason, d.detail,
          ],
    ]),
  );
}

String _summary(
  List<Decision> decisions,
  List<ImportRow> added,
  List<ExistingRow> existing,
) {
  final out = StringBuffer('## 구별 행 수\n\n');
  out.writeln('| 시군구 | 파일 | 추가(공공) | 추가(민간) | 추가 합계 | 뺌 | 확인 필요 |');
  out.writeln('|---|---:|---:|---:|---:|---:|---:|');
  final areas = {for (final d in decisions) d.row.gungu}.toList()..sort();
  void line(String label, Iterable<Decision> list) {
    int count(bool Function(Decision) test) => list.where(test).length;
    final public = count(
      (d) => d.verdict == Verdict.add && d.row.isPrivate == false,
    );
    final private = count(
      (d) => d.verdict == Verdict.add && d.row.isPrivate == true,
    );
    out.writeln(
      '| $label | ${list.length} | $public | $private | ${public + private} '
      '| ${count((d) => d.verdict == Verdict.drop)} '
      '| ${count((d) => d.verdict == Verdict.review)} |',
    );
  }

  for (final area in areas) {
    line(area, decisions.where((d) => d.row.gungu == area));
  }
  line('합계', decisions);

  for (final (verdict, title) in [
    (Verdict.drop, '뺀 이유'),
    (Verdict.review, '확인이 필요한 이유'),
  ]) {
    final reasons = <String, int>{};
    for (final d in decisions.where((d) => d.verdict == verdict)) {
      reasons[d.reason] = (reasons[d.reason] ?? 0) + 1;
    }
    out.writeln('\n## $title\n\n| 이유 | 행 |\n|---|---:|');
    for (final e
        in reasons.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value))) {
      out.writeln('| ${e.key} | ${e.value} |');
    }
  }

  out.writeln('\n## 2km 안의 행 수\n');
  out.writeln('| 지점 | 지금 | 공공만 추가 | 민간까지 추가 |\n|---|---:|---:|---:|');
  _checkPoints.forEach((name, point) {
    bool near(double? lat, double? lng) =>
        lat != null &&
        lng != null &&
        distanceMeters(point.$1, point.$2, lat, lng) <= 2000;
    final now = existing.where((e) => e.visible && near(e.lat, e.lng)).length;
    final public = added
        .where((r) => r.isPrivate == false && near(r.lat, r.lng))
        .length;
    final all = added.where((r) => near(r.lat, r.lng)).length;
    out.writeln('| $name | $now | ${now + public} | ${now + all} |');
  });

  final known = added
      .where((r) => r.hours.open != null && r.hours.close != null)
      .length;
  final blank = added
      .where((r) => r.hours.open == null && r.hours.close == null)
      .length;
  out.writeln('\n## 추가할 행의 운영시간\n');
  out.writeln('- 확정 시간: $known행');
  out.writeln('- 문구만 보여 줌(시간 미확인): ${added.length - known - blank}행');
  out.writeln('- 비움(시간 미확인): $blank행');
  return out.toString();
}
