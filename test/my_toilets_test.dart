import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daeddong/core/analytics/analytics.dart';
import 'package:daeddong/core/analytics/umami_client.dart';
import 'package:daeddong/features/my_toilets/my_toilet.dart';
import 'package:daeddong/features/my_toilets/my_toilets_list.dart';
import 'package:daeddong/features/my_toilets/my_toilets_store.dart';

class _TestStorage extends MyToiletsStorage {
  List<MyToilet> saved = [];
  bool fail = false;
  int writes = 0;

  @override
  Future<List<MyToilet>> read() async => saved;

  @override
  Future<void> write(List<MyToilet> places) async {
    if (fail) throw PlatformException(code: 'write_failed');
    writes++;
    saved = List.of(places);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'serializes writes, persists edits, and queues events only after add and remove',
    () async {
      final storage = _TestStorage();
      final bodies = <Map<String, dynamic>>[];
      final client = UmamiClient(
        config: const UmamiConfig(host: 'http://localhost', websiteId: 'site'),
        sessionId: 'existing-session',
        userAgent: 'test',
        sender: (_, body, _) async {
          bodies.add(jsonDecode(body)['payload'] as Map<String, dynamic>);
          return true;
        },
      );
      ProviderContainer open() => ProviderContainer(
        overrides: [
          myToiletsStorageProvider.overrideWithValue(storage),
          myToiletsAnalyticsProvider.overrideWithValue(
            Analytics(client: client),
          ),
        ],
      );
      final first = open();
      addTearDown(first.dispose);
      final store = first.read(myToiletsProvider.notifier);
      final originalName = String.fromCharCodes([65, 66, 67]);
      final originalMemo = String.fromCharCodes([49, 10, 49, 35]);
      Future<({MyToilet place, bool created})> add() => store.add(
        latitude: 1,
        longitude: 2,
        name: '  $originalName  ',
        memo: originalMemo,
      );

      storage.fail = true;
      await expectLater(add(), throwsA(isA<PlatformException>()));
      expect(await first.read(myToiletsProvider.future), isEmpty);
      expect(bodies, isEmpty);

      storage.fail = false;
      final results = await Future.wait([add(), add()]);
      expect(results.map((result) => result.created), [true, false]);
      expect(results.map((result) => result.place.id).toSet(), hasLength(1));
      expect(storage.writes, 1);
      final saved = results.first.place;
      final renamed = originalName.toLowerCase();
      await store.edit(
        MyToilet(
          id: saved.id,
          latitude: 3,
          longitude: 4,
          name: renamed,
          memo: originalMemo,
        ),
      );

      final restarted = open();
      addTearDown(restarted.dispose);
      final persisted = (await restarted.read(myToiletsProvider.future)).single;
      expect(
        persisted.id == saved.id &&
            persisted.name == renamed &&
            persisted.memo == originalMemo,
        isTrue,
      );
      expect((persisted.latitude, persisted.longitude), (3.0, 4.0));
      final afterRestart = restarted.read(myToiletsProvider.notifier);
      storage.fail = true;
      await expectLater(
        afterRestart.remove(saved.id),
        throwsA(isA<PlatformException>()),
      );
      expect(await restarted.read(myToiletsProvider.future), hasLength(1));
      storage.fail = false;
      expect(
        await Future.wait([
          afterRestart.remove(saved.id),
          afterRestart.remove(saved.id),
        ]),
        [true, false],
      );
      expect(storage.saved, isEmpty);

      await client.flush();
      expect(bodies.map((entry) => entry['name']), [
        'my_toilet_add',
        'my_toilet_delete',
      ]);
      for (final body in bodies) {
        expect(body.keys.toSet(), {'website', 'hostname', 'url', 'name'});
      }
    },
  );

  test(
    'private events omit the session and make only one HTTP attempt',
    () async {
      final payloads = <Map<String, dynamic>>[];
      final client = UmamiClient(
        config: const UmamiConfig(host: 'http://localhost', websiteId: 'site'),
        sessionId: 'existing-session',
        userAgent: 'test',
        sender: (_, body, _) async {
          payloads.add(jsonDecode(body)['payload'] as Map<String, dynamic>);
          return payloads.length > 1;
        },
      );
      final analytics = Analytics(client: client);
      analytics.myToiletAdd();
      await client.flush();
      analytics.markerTap();
      await client.flush();
      expect(payloads.map((entry) => entry['name']), [
        'my_toilet_add',
        'marker_tap',
      ]);
      expect(payloads.first.containsKey('id'), isFalse);
      expect(payloads.first.containsKey('data'), isFalse);
      expect(payloads.last['id'], 'existing-session');
    },
  );

  test(
    'Android channel format is versioned and corrupt reads fail without revealing content',
    () async {
      const channel = MethodChannel('daeddong/my_toilets');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      String? disk;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'read':
            return disk;
          case 'write':
            disk = call.arguments as String;
            return null;
          default:
            throw MissingPluginException();
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      const storage = MyToiletsStorage();
      expect(await storage.read(), isEmpty);
      await storage.write(const []);
      expect(jsonDecode(disk!)['version'], 1);
      disk = String.fromCharCodes([65]);
      await expectLater(
        storage.read(),
        throwsA(
          isA<FormatException>().having(
            (error) => error.source,
            'source',
            isNull,
          ),
        ),
      );
    },
  );

  testWidgets(
    'private list searches names and only indicates the presence of a memo',
    (tester) async {
      final name = String.fromCharCodes([65, 66, 67]);
      final other = String.fromCharCodes([68, 69, 70]);
      final memo = String.fromCharCodes([71, 72, 73]);
      final storage = _TestStorage()
        ..saved = [
          MyToilet(id: '1', latitude: 1, longitude: 1, name: name, memo: memo),
          MyToilet(id: '2', latitude: 1, longitude: 1, name: other, memo: ''),
        ];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [myToiletsStorageProvider.overrideWithValue(storage)],
          child: const MaterialApp(home: Scaffold(body: MyToiletsList())),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(name), findsOneWidget);
      expect(find.text(other), findsOneWidget);
      expect(find.text(memo), findsNothing);
      expect(find.text('메모 있음'), findsOneWidget);
      await tester.enterText(
        find.byType(TextField),
        name.substring(1).toLowerCase(),
      );
      await tester.pumpAndSettle();
      expect(find.text(name), findsOneWidget);
      expect(find.text(other), findsNothing);
      await tester.enterText(find.byType(TextField), memo);
      await tester.pumpAndSettle();
      expect(find.text('검색 결과가 없어요'), findsOneWidget);
      await tester.tap(find.byTooltip('검색어 지우기'));
      await tester.pumpAndSettle();
      expect(find.text(other), findsOneWidget);
      expect(find.text(memo), findsNothing);
    },
  );
}
