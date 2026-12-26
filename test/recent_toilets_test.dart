import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daeddong/data/models/toilet_model.dart';
import 'package:daeddong/features/favorites/providers/favorites_provider.dart';
import 'package:daeddong/features/recent/recent_toilets.dart';

ToiletModel _toilet(int seq) =>
    ToiletModel(seq: seq, name: '화장실$seq', openTime: '상시');

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('최근 순으로 중복 없이 10곳만 남기고 다시 읽는다', () async {
    final notifier = RecentToiletsNotifier();
    for (var i = 1; i <= 12; i++) {
      await notifier.add(_toilet(i));
    }
    await notifier.add(_toilet(5));
    await notifier.add(const ToiletModel(name: '번호 없음'));
    const expected = [5, 12, 11, 10, 9, 8, 7, 6, 4, 3];
    expect(notifier.state.map((t) => t.seq), expected);

    final reopened = RecentToiletsNotifier();
    await reopened.add(_toilet(5)); // 저장된 목록을 읽은 뒤에 더한다
    expect(reopened.state.map((t) => t.seq), expected);
    await reopened.clear();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('recent_toilets_json'), isEmpty);
  });

  testWidgets('하트를 누르면 즐겨찾기로 옮겨 가고 목록에서 빠진다', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(recentToiletsProvider.notifier).add(_toilet(1));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: RecentToiletsSection()),
          ),
        ),
      ),
    );
    expect(find.text('화장실1'), findsOneWidget);
    await tester.tap(find.byTooltip('즐겨찾기에 저장'));
    await tester.pumpAndSettle();
    expect(container.read(favoritesProvider).single.seq, 1);
    expect(find.text('최근 본 화장실'), findsNothing);
  });
}
