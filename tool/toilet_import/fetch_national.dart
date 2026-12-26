// 행안부 공중화장실 API(v2) 전국 자료를 순서대로 한 번 받는다.
// 인증키는 파일에서 읽고 화면·오류·저장 파일에 남기지 않는다.
// dart run tool/toilet_import/fetch_national.dart <키 파일> <저장할 jsonl>
import 'dart:convert';
import 'dart:io';

const _pageSize = 1000;

/// 담당자 연락처나 개인 이름이 섞일 수 있어 저장하지 않는다.
const _dropped = {'TELNO', 'MNG_INST_NM'};

Future<void> main(List<String> args) async {
  if (args.length != 2) _stop('인자: <키 파일> <저장할 jsonl>', code: 64);
  final key = Uri.decodeComponent(File(args[0]).readAsStringSync().trim());
  final client = HttpClient();
  final lines = <String>[];
  for (var page = 1; ; page++) {
    final Map<String, dynamic> body;
    try {
      final request = await client.getUrl(
        Uri.https(
          'apis.data.go.kr',
          '/1741000/public_restroom_info_v2/info_v2',
          {
            'serviceKey': key,
            'pageNo': '$page',
            'numOfRows': '$_pageSize',
            'returnType': 'JSON',
          },
        ),
      );
      final response = await request.close().timeout(
        const Duration(seconds: 40),
      );
      final text = await response.transform(utf8.decoder).join();
      // 한도를 넘으면 200 이 아니거나 본문 모양이 다르다. 다시 부르지 않는다.
      if (response.statusCode != 200) {
        _stop('$page쪽 HTTP ${response.statusCode}');
      }
      body = (jsonDecode(text) as Map)['response']['body'];
    } catch (e) {
      // 예외 문구에는 키가 든 주소가 있을 수 있어 종류만 적는다.
      _stop('$page쪽을 받지 못했습니다: ${e.runtimeType}');
    }
    final items = body['items'];
    final rows = (items is Map ? items['item'] : items) as List? ?? const [];
    for (final row in rows) {
      (row as Map).removeWhere((k, _) => _dropped.contains(k));
      lines.add(jsonEncode(row));
    }
    final total = int.parse('${body['totalCount']}');
    stdout.writeln('$page쪽 ${rows.length}행 (${lines.length}/$total)');
    if (rows.isEmpty || lines.length >= total) break;
    await Future<void>.delayed(const Duration(milliseconds: 1500));
  }
  client.close();
  final out = File(args[1])..writeAsStringSync('');
  Process.runSync('chmod', ['600', out.path]);
  out.writeAsStringSync('${lines.join('\n')}\n');
}

Never _stop(String message, {int code = 1}) {
  stderr.writeln(message);
  exit(code);
}
