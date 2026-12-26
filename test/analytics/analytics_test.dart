import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart' show appBuildName, appBuildNumber;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daeddong/core/analytics/analytics.dart';
import 'package:daeddong/core/analytics/umami_client.dart';

void main() {
  late List<Map<String, dynamic>> sent;
  late DateTime now;

  Future<Analytics> make() async {
    final prefs = await SharedPreferences.getInstance();
    final client = UmamiClient(
      config: const UmamiConfig(host: 'https://a.test', websiteId: 'w'),
      sessionId: 'sid',
      userAgent: 'ua',
      sender: (_, body, _) async {
        sent.add(
          (jsonDecode(body) as Map<String, dynamic>)['payload']
              as Map<String, dynamic>,
        );
        return true;
      },
    );
    return Analytics(client: client, preferences: prefs, now: () => now);
  }

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  Future<void> launch() async {
    final a = await make();
    await a.recordLaunch();
    await settle();
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    sent = [];
    now = DateTime(2026, 12, 1, 10);
  });

  test('first launch sends app_first_open then app_open d0', () async {
    await launch();
    expect(sent.map((e) => e['name']), ['app_first_open', 'app_open']);
    expect(sent[1]['data'], {
      'start': 'cold',
      'day': 'd0',
      'first_of_day': true,
    });
  });

  test('D1 and D7 returns are flagged once per day', () async {
    await launch();
    sent.clear();
    now = DateTime(2026, 12, 2, 9);
    await launch();
    await launch();
    expect(sent[0]['data']['return_d1'], true);
    expect((sent[1]['data'] as Map).containsKey('return_d1'), isFalse);
    expect(sent[1]['data']['first_of_day'], false);

    sent.clear();
    now = DateTime(2026, 12, 8, 23);
    await launch();
    expect(sent.single['data'], {
      'start': 'cold',
      'day': 'd7',
      'first_of_day': true,
      'return_d7': true,
    });
  });

  test(
    'existing (pre-analytics) users are not counted as first open',
    () async {
      SharedPreferences.setMockInitialValues({
        Analytics.legacyInstallDateKey: DateTime(
          2026,
          11,
          30,
          8,
        ).millisecondsSinceEpoch,
      });
      await launch();
      expect(sent.map((e) => e['name']), ['app_open']);
      expect(sent.single['data']['day'], 'd1');
    },
  );

  test('resume after long background sends app_open, short does not', () async {
    final a = await make();
    await a.recordLaunch();
    await settle();
    sent.clear();
    a.onPaused();
    now = now.add(const Duration(minutes: 5));
    await a.onResumed();
    a.onPaused();
    now = now.add(const Duration(minutes: 31));
    await a.onResumed();
    await settle();
    expect(sent.single['name'], 'app_open');
    expect(sent.single['data']['start'], 'resume');
  });

  test('map_first_load is reported once with buckets only', () async {
    final a = await make();
    a.mapFirstLoad(success: true, toiletCount: 73);
    a.mapFirstLoad(success: false);
    await settle();
    expect(sent, hasLength(1));
    expect(sent.single['name'], 'map_first_load');
    expect(sent.single['data'], {
      'result': 'success',
      'time': '<1s',
      'count': '50-99',
    });
  });

  test('map_first_load failure reports error kind', () async {
    final a = await make();
    a.mapFirstLoad(success: false, networkError: true);
    await settle();
    expect(sent.single['data']['result'], 'fail');
    expect(sent.single['data']['error'], 'network');
  });

  test('first run sends one choice and the first result per source', () async {
    final analytics = await make();
    analytics.firstRunChoice(FirstRunChoice.useLocation);
    analytics.firstRunChoice(FirstRunChoice.browseMap);
    analytics.firstRunResult(
      FirstRunSource.gps,
      FirstRunOutcome.locationUnavailable,
    );
    analytics.firstRunResult(FirstRunSource.gps, FirstRunOutcome.found);
    analytics.firstRunResult(FirstRunSource.map, FirstRunOutcome.empty);
    analytics.firstRunResult(FirstRunSource.map, FirstRunOutcome.found);
    await settle();

    expect(sent.map((event) => event['name']), [
      'first_run_choice',
      'first_run_result',
      'first_run_result',
    ]);
    expect(sent[0]['data'], {'choice': 'use_location'});
    expect(sent[1]['data'], {
      'source': 'gps',
      'result': 'location_unavailable',
      'elapsed': '<1s',
    });
    expect(sent[2]['data'], {
      'source': 'map',
      'result': 'empty',
      'elapsed': '<1s',
    });
  });

  test('browse choice and query failure send only fixed properties', () async {
    final analytics = await make();
    analytics.firstRunChoice(FirstRunChoice.browseMap);
    analytics.firstRunResult(FirstRunSource.map, FirstRunOutcome.error);
    await settle();

    expect(sent.map((event) => event['data']), [
      {'choice': 'browse_map'},
      {'source': 'map', 'result': 'error', 'elapsed': '<1s'},
    ]);
  });

  test('event payloads never contain coordinates or extra fields', () async {
    final a = await make();
    await a.recordLaunch();
    a.locationPermission('granted', step: 'already');
    a.markerTap();
    a.detailView();
    a.directions('kakao');
    a.favoriteAdd();
    a.favoriteRemove();
    await settle();
    expect(sent.map((e) => e['name']), [
      'app_first_open',
      'app_open',
      'location_permission',
      'marker_tap',
      'detail_view',
      'directions',
      'favorite_add',
      'favorite_remove',
    ]);
    final text = jsonEncode(sent);
    expect(text, isNot(matches(RegExp(r'\d+\.\d{3,}'))));
    for (final p in sent) {
      expect(
        p.keys.toSet().difference({
          'website',
          'hostname',
          'url',
          'name',
          'id',
          'data',
        }),
        isEmpty,
      );
    }
  });

  test('unknown version parts are left out', () {
    expect(Analytics.versionData('1.0.0', '13'), {
      'app_version': '1.0.0',
      'app_build': '13',
    });
    expect(Analytics.versionData(null, '13'), {'app_build': '13'});
    expect(Analytics.versionData('', null), isEmpty);
  });

  test('init sends the build version with every event', () async {
    // dart:io 요청을 로컬 서버로 받아 실제 전송 본문을 확인한다.
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final bodies = <Map<String, dynamic>>[];
    server.listen((request) async {
      final body = await utf8.decodeStream(request);
      bodies.add(
        (jsonDecode(body) as Map<String, dynamic>)['payload']
            as Map<String, dynamic>,
      );
      await request.response.close();
    });
    final previous = Analytics.instance;
    dotenv.testLoad(
      fileInput:
          'UMAMI_HOST=http://127.0.0.1:${server.port}\nUMAMI_WEBSITE_ID=w',
    );
    addTearDown(() async {
      Analytics.instance = previous;
      dotenv.clean();
      await server.close(force: true);
    });

    await Analytics.init();
    for (var i = 0; i < 100 && bodies.length < 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    expect(bodies.map((e) => e['name']), ['app_first_open', 'app_open']);
    final version = Analytics.versionData(appBuildName, appBuildNumber);
    expect(version.keys, ['app_version', 'app_build']);
    for (final body in bodies) {
      for (final entry in version.entries) {
        expect(body['data'], containsPair(entry.key, entry.value));
      }
    }
  });

  test('disabled analytics is a no-op', () {
    final a = Analytics();
    expect(a.isEnabled, isFalse);
    a.markerTap();
    a.mapFirstLoad(success: true);
  });

  test('helpers', () {
    expect(
      Analytics.daysBetween(DateTime(2026, 1, 1, 23), DateTime(2026, 1, 2, 0)),
      1,
    );
    expect(Analytics.dayBucket(3), 'd2_6');
    expect(Analytics.dayBucket(40), 'd30+');
    expect(
      Analytics.durationBucket(const Duration(milliseconds: 4200)),
      '3-5s',
    );
    expect(Analytics.countBucket(0), '0');
    expect(Analytics.countBucket(150), '100+');
    expect(
      Analytics.randomId(Random(1)),
      matches(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      ),
    );
    expect(Analytics.randomId(), isNot(Analytics.randomId()));
  });
}
