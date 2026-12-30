import 'dart:io';

import 'csv.dart';
import 'filter.dart';
import 'geo.dart';
import 'records.dart';

void writeList(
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

String buildSummary(
  List<Decision> decisions,
  List<ImportRow> added,
  List<ExistingRow> existing,
  Map<String, (double, double)> checkPoints,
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
  checkPoints.forEach((name, point) {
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
