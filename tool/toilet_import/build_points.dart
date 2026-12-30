// 소상공인시장진흥공단 상가(상권)정보에서 주소별 건물 좌표를 뽑는다.
// dart run tool/toilet_import/build_points.dart <CSV 폴더> <저장할 tsv>
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'src/address.dart';
import 'src/csv.dart';

/// 한 주소의 점들이 이보다 흩어져 있으면 믿지 않는다(약 300m).
const _maxSpreadDegrees = 0.003;

Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stderr.writeln(
      'dart run tool/toilet_import/build_points.dart <CSV 폴더> <저장할 tsv>',
    );
    exit(64);
  }
  final files = [
    for (final f in Directory(args[0]).listSync())
      if (f is File && f.path.endsWith('.csv')) f.path,
  ]..sort();
  final out = File(args[1]).openWrite();
  // 한꺼번에 다 돌리면 메모리를 많이 쓰므로 네 개씩 나눈다.
  for (var i = 0; i < files.length; i += 4) {
    final parts = await Future.wait([
      for (final path in files.skip(i).take(4))
        Isolate.run(() => _extract(path)),
    ]);
    parts.forEach(out.write);
  }
  await out.close();
}

Future<String> _extract(String path) async {
  final points = <(String, AddressKey), List<(double, double)>>{};
  List<String>? header;
  late int lat, lng, road, lot;
  final lines = File(
    path,
  ).openRead().transform(utf8.decoder).transform(const LineSplitter());
  await for (final line in lines) {
    if (line.isEmpty) continue;
    final cells = parseCsvLine(line);
    if (header == null) {
      header = cells;
      lat = cells.indexOf('위도');
      lng = cells.indexOf('경도');
      road = cells.indexOf('도로명주소');
      lot = cells.indexOf('지번주소');
      if ([lat, lng, road, lot].contains(-1)) {
        throw FormatException('위도·경도·도로명주소·지번주소 칸이 없습니다: $path');
      }
      continue;
    }
    if (cells.length != header.length) continue;
    final y = double.tryParse(cells[lat]), x = double.tryParse(cells[lng]);
    if (y == null || x == null) continue;
    final region = regionOf(cells[road]) ?? regionOf(cells[lot]);
    final roadKey = roadKeyOf(cells[road], region);
    final lotKey = lotKeyOf(cells[lot], region);
    if (roadKey != null) (points[('R', roadKey)] ??= []).add((y, x));
    if (lotKey != null) (points[('L', lotKey)] ??= []).add((y, x));
  }

  final out = StringBuffer();
  points.forEach((id, list) {
    final ys = [for (final p in list) p.$1]..sort();
    final xs = [for (final p in list) p.$2]..sort();
    if (ys.last - ys.first > _maxSpreadDegrees) return;
    if (xs.last - xs.first > _maxSpreadDegrees) return;
    final (kind, key) = id;
    out.writeln(
      [
        kind, key.region, key.name, key.main, key.sub, //
        ys[ys.length ~/ 2], xs[xs.length ~/ 2],
      ].join('\t'),
    );
  });
  return out.toString();
}
