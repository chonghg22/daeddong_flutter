// 위젯 테스트 바인딩은 HTTP 를 막으므로 로컬 서버를 쓰는 테스트는 따로 둔다.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:daeddong/data/datasources/toilet_remote_datasource.dart';
import 'package:daeddong/data/models/toilet_model.dart';

const _saved = ToiletModel(seq: 7, name: '없어진 화장실');

void main() {
  group('서버 응답 구분', () {
    /// [body] 가 문자열이면 그대로, 아니면 JSON 으로 보낸다.
    Future<Object?> fetch(int status, Object body) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) {
        request.response
          ..statusCode = status
          ..headers.contentType = ContentType.json
          ..write(body is String ? body : jsonEncode(body))
          ..close();
      });
      final client = SupabaseClient('http://127.0.0.1:${server.port}', 'key');
      try {
        return await ToiletRemoteDataSource(client).getToiletDetail(seq: 7);
      } catch (e) {
        return e;
      } finally {
        await client.dispose();
        await server.close(force: true);
      }
    }

    test('행이 없으면 없어진 화장실', () async {
      expect(await fetch(200, []), isA<ToiletNotFoundException>());
    });

    test('행이 있으면 화장실', () async {
      final result = await fetch(200, [_saved.toJson()]);
      expect((result as ToiletModel).name, '없어진 화장실');
    });

    for (final (name, status, body) in const [
      ('HTML', 200, '<html><body>login</body></html>'),
      ('잘린 JSON', 200, '[{"seq": 7, "na'),
      ('빈 본문', 200, ''),
      ('null', 200, 'null'),
      ('목록이 아닌 JSON', 200, '{}'),
      ('본문 없는 204', 204, ''),
    ]) {
      test('성공 응답이어도 내용이 깨졌으면 없어진 화장실이 아니다: $name', () async {
        final result = await fetch(status, body);
        expect(result, isNot(isA<ToiletNotFoundException>()));
        expect(result, isNot(isA<ToiletModel>()));
      });
    }

    test('서버 오류는 없어진 화장실이 아니다', () async {
      expect(await fetch(500, {'message': 'boom'}), isA<PostgrestException>());
    });
  });
}
