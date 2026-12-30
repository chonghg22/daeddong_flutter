/// 머리글이 있는 CSV를 행마다 {열 이름: 값} 으로 읽는다. 값의 앞뒤 공백은 뗀다.
List<Map<String, String>> parseCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;

  void endCell() {
    row.add(cell.toString().trim());
    cell.clear();
  }

  void endRow() {
    endCell();
    if (row.length > 1 || row.first.isNotEmpty) rows.add(row);
    row = [];
  }

  final source = text.startsWith('\uFEFF') ? text.substring(1) : text;
  for (var i = 0; i < source.length; i++) {
    final c = source[i];
    if (quoted) {
      if (c != '"') {
        cell.write(c);
      } else if (i + 1 < source.length && source[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = false;
      }
    } else if (c == '"') {
      quoted = true;
    } else if (c == ',') {
      endCell();
    } else if (c == '\n') {
      endRow();
    } else if (c != '\r') {
      cell.write(c);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) endRow();
  if (rows.isEmpty) return [];

  final header = rows.first;
  return [
    for (final (index, r) in rows.skip(1).indexed)
      if (r.length == header.length)
        Map.fromIterables(header, r)
      else
        throw FormatException(
          'CSV ${index + 2}번째 행의 칸 수가 ${r.length}개입니다(머리글 ${header.length}개).',
        ),
  ];
}

String toCsv(List<List<Object?>> rows) => rows
    .map(
      (row) => row
          .map((v) => '"${(v ?? '').toString().replaceAll('"', '""')}"')
          .join(','),
    )
    .join('\n');
