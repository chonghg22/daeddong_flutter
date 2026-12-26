import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daeddong/data/models/toilet_model.dart';
import 'package:daeddong/data/repositories/toilet_repository.dart';
import 'package:daeddong/features/detail/presentation/detail_screen.dart';
import 'package:daeddong/features/favorites/providers/favorites_provider.dart';
import 'package:daeddong/features/map/providers/map_provider.dart';

const _saved = ToiletModel(seq: 7, name: '없어진 화장실', address: '서울 중구 세종대로 110');

class _Repository extends ToiletRepository {
  Object error = const ToiletNotFoundException(7);

  @override
  Future<ToiletModel> getToiletDetail({required int seq}) async => throw error;
}

/// 저장이 [saved] 까지 끝나지 않는 즐겨찾기.
class _SlowFavorites extends FavoritesNotifier {
  final saved = Completer<void>();

  @override
  Future<void> removeFavorite(int seq) async {
    await saved.future;
    await super.removeFavorite(seq);
  }
}

void main() {
  group('상세 화면', () {
    late _Repository repository;

    setUp(() {
      repository = _Repository();
      SharedPreferences.setMockInitialValues({
        'favorites_json': [jsonEncode(_saved.toJson())],
      });
    });

    Future<List<String>> stored() async =>
        (await SharedPreferences.getInstance()).getStringList(
          'favorites_json',
        ) ??
        [];

    Future<void> open(WidgetTester tester, {double textScale = 1}) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [toiletRepositoryProvider.overrideWithValue(repository)],
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const DetailScreen(seq: 7),
                    ),
                  ),
                  child: const Text('열기'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
    }

    testWidgets('알려 주기만 하고, 누르기 전에는 지우지 않는다', (tester) async {
      await open(tester);

      expect(find.text('더 이상 찾을 수 없는 화장실이에요'), findsOneWidget);
      expect(find.text('없어진 화장실'), findsOneWidget);
      expect(find.text('재시도'), findsNothing);
      expect(await stored(), hasLength(1));

      await tester.tap(find.text('그대로 두기'));
      await tester.pumpAndSettle();
      expect(await stored(), hasLength(1));
    });

    testWidgets('지우기를 누르면 지우고 돌아간다', (tester) async {
      await open(tester);

      await tester.tap(find.text('즐겨찾기에서 지우기'));
      await tester.pumpAndSettle();

      expect(await stored(), isEmpty);
      expect(find.text('열기'), findsOneWidget);
      expect(find.text('즐겨찾기에서 지웠어요.'), findsOneWidget);
    });

    testWidgets('지우는 중에 뒤로 가면 돌아간 화면에 그대로 있다', (tester) async {
      final favorites = _SlowFavorites();
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('지도')),
          ),
          GoRoute(
            path: '/favorites',
            builder: (_, _) => const Scaffold(body: Text('즐겨찾기 탭')),
          ),
          GoRoute(
            path: '/detail',
            builder: (_, _) => const DetailScreen(seq: 7),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            toiletRepositoryProvider.overrideWithValue(repository),
            favoritesProvider.overrideWith((_) => favorites),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      unawaited(router.push('/detail'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('즐겨찾기에서 지우기'));
      router.pop();
      // 닫히는 애니메이션이 끝나기 전에 저장이 끝난다.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      favorites.saved.complete();
      await tester.pumpAndSettle();

      expect(await stored(), isEmpty);
      expect(find.text('지도'), findsOneWidget);
      expect(find.text('즐겨찾기 탭'), findsNothing);
      expect(find.text('즐겨찾기에서 지웠어요.'), findsOneWidget);
    });

    testWidgets('즐겨찾기가 아니면 지우기 버튼이 없다', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await open(tester);

      expect(find.text('즐겨찾기에서 지우기'), findsNothing);
      expect(find.text('돌아가기'), findsOneWidget);
    });

    testWidgets('통신 실패는 재시도만 보여 주고 지우기를 권하지 않는다', (tester) async {
      repository.error = const SocketException('offline');
      await open(tester);

      expect(find.text('재시도'), findsOneWidget);
      expect(find.text('즐겨찾기에서 지우기'), findsNothing);
      expect(await stored(), hasLength(1));
    });

    testWidgets('큰 글꼴에서도 넘치지 않는다', (tester) async {
      await open(tester, textScale: 2);

      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('즐겨찾기에서 지우기'));
    });
  });
}
