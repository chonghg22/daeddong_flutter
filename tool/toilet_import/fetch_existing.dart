// 앱이 읽는 공개 `toilet` 을 앱과 같은 anon 키로 한 번 받아 둔다(읽기만).
// 한 번에 1,000행씩, 1초 간격으로 약 30회 조회한다. 느려지면 멈춘다.
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stderr.writeln(
      'dart run tool/toilet_import/fetch_existing.dart <.env 경로> <저장할 jsonl>',
    );
    exit(64);
  }
  final env = {
    for (final line in File(args[0]).readAsLinesSync())
      if (!line.startsWith('#') && line.contains('='))
        line.substring(0, line.indexOf('=')).trim(): line
            .substring(line.indexOf('=') + 1)
            .trim(),
  };
  final key = env['SUPABASE_ANON_KEY'] ?? '';
  if (!_isAnon(key)) {
    stderr.writeln('SUPABASE_ANON_KEY 가 anon 키가 아니라 멈춥니다.');
    exit(1);
  }

  final client = HttpClient();
  final lines = <String>[];
  var last = 0;
  while (true) {
    final watch = Stopwatch()..start();
    final request = await client.getUrl(
      Uri.parse(
        '${env['SUPABASE_URL']}/rest/v1/toilet'
        '?select=seq,name,address,latitude,longitude,open_yn,ma_num'
        '&order=seq&limit=1000&seq=gt.$last',
      ),
    );
    request.headers
      ..set('apikey', key)
      ..set('Authorization', 'Bearer $key');
    final response = await request.close().timeout(const Duration(seconds: 15));
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode != 200) {
      stderr.writeln('조회 실패: HTTP ${response.statusCode}');
      exit(1);
    }
    final rows = jsonDecode(body) as List;
    if (rows.isEmpty) break;
    lines.addAll(rows.map(jsonEncode));
    last = int.parse('${(rows.last as Map)['seq']}');
    if (watch.elapsed > const Duration(seconds: 5)) {
      stderr.writeln('응답이 느려 멈춥니다(${watch.elapsedMilliseconds}ms).');
      exit(1);
    }
    await Future<void>.delayed(const Duration(seconds: 1));
  }
  client.close();
  File(args[1]).writeAsStringSync('${lines.join('\n')}\n');
  stdout.writeln('${lines.length}행을 저장했습니다.');
}

bool _isAnon(String key) {
  if (key.startsWith('sb_publishable_')) return true;
  final parts = key.split('.');
  if (parts.length != 3) return false;
  final payload = utf8.decode(base64Url.decode(base64Url.normalize(parts[1])));
  return (jsonDecode(payload) as Map)['role'] == 'anon';
}
