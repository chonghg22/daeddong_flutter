import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'package:daeddong/data/models/toilet_model.dart';
import 'package:daeddong/features/favorites/presentation/favorites_screen.dart';
import 'package:daeddong/features/favorites/providers/favorites_provider.dart';

const _key = 'favorites_json';

/// v12 가 저장한 즐겨찾기 한 줄.
const _v12Entry =
    '{"seq":7,"name":"서울역 공중화장실","latitude":37.55,"longitude":126.97,'
    '"address":"서울 중구 한강대로 405","si":"서울","gungu":"중구",'
    '"openTime":"00:00","closeTime":"24:00","toiletType":"공중화장실",'
    '"countMan":3,"countWomen":4,"babyYn":"Y","unusualYn":"N","cctvYn":null,'
    '"alarmYn":null,"pwdYn":null,"openYn":"Y","etc":null}';

class _FailingStore extends InMemorySharedPreferencesStore {
  _FailingStore(super.data) : super.withData();

  bool fail = true;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      !fail && await super.setValue(valueType, key, value);

  @override
  Future<bool> remove(String key) async => !fail && await super.remove(key);
}

Future<List<String>?> _saved() async =>
    (await SharedPreferences.getInstance()).getStringList(_key);

Future<void> _pumpScreen(WidgetTester tester) async {
  await tester.pumpWidget(
    const ProviderScope(child: MaterialApp(home: FavoritesScreen())),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('v12 에서 저장한 즐겨찾기를 그대로 읽고 다시 저장한다', () async {
    SharedPreferences.setMockInitialValues({
      _key: [_v12Entry],
    });
    final notifier = FavoritesNotifier();
    await notifier.loadFavorites();
    final toilet = notifier.debugState.single;
    expect((toilet.seq, toilet.name), (7, '서울역 공중화장실'));

    await notifier.addFavorite(const ToiletModel(seq: 8));
    final saved = (await _saved())!;
    expect(saved, hasLength(2));
    expect(jsonDecode(saved.first), jsonDecode(_v12Entry));
  });

  test('편의 시설 값이 null·빈 문자열이어도 저장하고 그대로 되살린다', () async {
    SharedPreferences.setMockInitialValues({});
    const values = <String?>['Y', 'N', null, ''];
    final notifier = FavoritesNotifier();
    for (final (i, value) in values.indexed) {
      await notifier.addFavorite(
        ToiletModel(
          seq: i,
          babyYn: value,
          unusualYn: value,
          cctvYn: value,
          alarmYn: value,
        ),
      );
    }

    final restored = FavoritesNotifier();
    await restored.loadFavorites();
    for (final (i, toilet) in restored.debugState.indexed) {
      expect([
        toilet.babyYn,
        toilet.unusualYn,
        toilet.cctvYn,
        toilet.alarmYn,
      ], List.filled(4, values[i]));
    }
    expect(restored.debugState, hasLength(values.length));
  });

  test('깨진 항목이 있어도 나머지를 읽고, 저장할 때 원문을 지우지 않는다', () async {
    SharedPreferences.setMockInitialValues({
      _key: ['{broken', _v12Entry],
    });
    final notifier = FavoritesNotifier();
    await notifier.loadFavorites();
    expect(notifier.debugState.map((t) => t.seq), [7]);

    await notifier.addFavorite(const ToiletModel(seq: 8));
    expect(await _saved(), hasLength(3));
    expect(await _saved(), contains('{broken'));
  });

  test('불러오기 전에 추가해도 기존 즐겨찾기를 덮어쓰지 않는다', () async {
    SharedPreferences.setMockInitialValues({
      _key: [_v12Entry],
    });
    final notifier = FavoritesNotifier();
    await notifier.addFavorite(const ToiletModel(seq: 8));
    expect(notifier.debugState.map((t) => t.seq), [7, 8]);
  });

  test('겹친 추가는 모두 남고 같은 화장실은 한 번만 들어간다', () async {
    SharedPreferences.setMockInitialValues({});
    final notifier = FavoritesNotifier();
    await Future.wait([
      notifier.addFavorite(const ToiletModel(seq: 1)),
      notifier.addFavorite(const ToiletModel(seq: 2)),
      notifier.addFavorite(const ToiletModel(seq: 1)),
    ]);
    expect(notifier.debugState.map((t) => t.seq), [1, 2]);
    expect(await _saved(), hasLength(2));
  });

  testWidgets('삭제를 저장하지 못하면 목록을 유지하고 알린다', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = _FailingStore({
      'flutter.$_key': [_v12Entry],
    });
    SharedPreferencesStorePlatform.instance = store;
    await _pumpScreen(tester);

    Future<void> clearAll() async {
      await tester.tap(find.byTooltip('전체 삭제'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('삭제'));
      await tester.pumpAndSettle();
    }

    await clearAll();
    expect(find.text('삭제하지 못했어요. 다시 시도해 주세요.'), findsOneWidget);
    expect(find.text('서울역 공중화장실'), findsOneWidget);

    store.fail = false;
    await clearAll();
    expect(find.text('저장한 화장실이 없어요'), findsOneWidget);
  });

  testWidgets('가로 화면과 큰 글꼴에서 빈 화면이 넘치지 않는다', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(640, 360);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await _pumpScreen(tester);
    expect(find.text('저장한 화장실이 없어요'), findsOneWidget);
  });
}
