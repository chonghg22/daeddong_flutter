// 서울시·제주시 공개 파일을 앱의 toilet 형식으로 바꿔 미리 본다.
// DB 에 접속하지 않는다. 사용법은 같은 폴더의 README.md.
import 'dart:convert';
import 'dart:io';

import 'src/csv.dart';
import 'src/filter.dart';
import 'src/geo.dart';
import 'src/records.dart';
import 'src/report.dart';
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
  writeList(out, 'add.csv', decisions, Verdict.add);
  writeList(out, 'dropped.csv', decisions, Verdict.drop);
  writeList(out, 'review.csv', decisions, Verdict.review);
  final summary = buildSummary(decisions, added, existing, _checkPoints);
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
