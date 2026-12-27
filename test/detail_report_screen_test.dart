import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daeddong/data/models/toilet_model.dart';
import 'package:daeddong/data/repositories/toilet_repository.dart';
import 'package:daeddong/features/detail/presentation/detail_screen.dart';
import 'package:daeddong/features/favorites/providers/favorites_provider.dart';
import 'package:daeddong/features/map/providers/map_provider.dart';
import 'package:daeddong/features/report/presentation/report_screen.dart';
import 'package:daeddong/features/report/providers/report_provider.dart';

const _toilet = ToiletModel(
  seq: 1,
  name: '서울역 공중화장실',
  address: '서울 중구 한강대로 405',
  toiletType: '개방화장실',
  babyYn: 'Y',
  cctvYn: 'N',
);

class _Repository extends ToiletRepository {
  final details = <Completer<ToiletModel>>[];
  final reports = <Completer<void>>[];

  @override
  Future<ToiletModel> getToiletDetail({required int seq}) {
    details.add(Completer());
    return details.last.future;
  }

  @override
  Future<void> submitReport({
    required int toiletSeq,
    required String toiletName,
    required String reportType,
    String? content,
  }) {
    reports.add(Completer());
    return reports.last.future;
  }
}

class _FailingFavorites extends FavoritesNotifier {
  @override
  Future<void> addFavorite(ToiletModel toilet) async =>
      throw StateError('disk full');
}

void main() {
  late _Repository repository;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    repository = _Repository();
  });

  Future<void> pumpScreen(
    WidgetTester tester,
    Widget screen, {
    List<Override> overrides = const [],
    Size size = const Size(400, 1200),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          toiletRepositoryProvider.overrideWithValue(repository),
          ...overrides,
        ],
        child: MaterialApp(home: screen),
      ),
    );
    await tester.pump();
  }

  const detail = DetailScreen(seq: 1);
  const report = ReportScreen(seq: 1, toiletName: '서울역 공중화장실');

  testWidgets('상세 응답이 없으면 시간 초과 뒤 재시도할 수 있다', (tester) async {
    await pumpScreen(tester, detail);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pump(kToiletRequestTimeout);
    await tester.pump();
    expect(find.text('데이터를 불러오지 못했어요.'), findsOneWidget);

    await tester.tap(find.text('재시도'));
    await tester.pump();
    repository.details.last.complete(_toilet);
    await tester.pump();
    await tester.pump();
    expect(find.text('길 안내'), findsOneWidget);
  });

  testWidgets('상세 응답 전에 나가도 오류가 나지 않는다', (tester) async {
    for (final fail in [false, true]) {
      await pumpScreen(tester, detail);
      await tester.pumpWidget(const SizedBox());
      if (fail) {
        repository.details.last.completeError(Exception('offline'));
      } else {
        repository.details.last.complete(_toilet);
      }
      await tester.pump();
    }
    expect(repository.details, hasLength(2));
  });

  testWidgets('즐겨찾기를 저장하지 못하면 알리고, 버튼과 시설에 읽을 이름이 있다', (tester) async {
    await pumpScreen(
      tester,
      detail,
      overrides: [favoritesProvider.overrideWith((ref) => _FailingFavorites())],
    );
    repository.details.last.complete(_toilet);
    await tester.pump();
    await tester.pump();
    expect(find.bySemanticsLabel(RegExp('기저귀 교환대\n있음')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('CCTV\n없음')), findsOneWidget);

    await tester.tap(find.byTooltip('즐겨찾기 추가'));
    await tester.pump();
    expect(find.text('즐겨찾기를 저장하지 못했어요. 다시 시도해 주세요.'), findsOneWidget);
    expect(find.byTooltip('즐겨찾기 추가'), findsOneWidget);
  });

  testWidgets('편의 시설은 Y만 있음, N만 없음이고 나머지는 정보 없음으로 보이고 읽힌다', (tester) async {
    Future<void> show(String? value) async {
      await tester.pumpWidget(const SizedBox());
      await pumpScreen(tester, detail);
      repository.details.last.complete(
        ToiletModel(
          seq: 1,
          babyYn: value,
          unusualYn: value,
          cctvYn: value,
          alarmYn: value,
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    const labels = ['기저귀 교환대', '장애인 화장실', 'CCTV', '비상벨'];
    final cases = <String?, String>{
      'Y': '있음',
      'N': '없음',
      null: '정보 없음',
      '': '정보 없음',
      'y': '정보 없음',
      'U': '정보 없음',
    };
    for (final MapEntry(key: value, value: status) in cases.entries) {
      await show(value);
      for (final label in labels) {
        expect(
          find.bySemanticsLabel(RegExp('^$label\n$status\$')),
          findsOneWidget,
          reason: '$label: $value',
        );
      }
      expect(
        find.byIcon(Icons.check_circle),
        findsNWidgets(status == '있음' ? 4 : 0),
      );
      expect(
        find.byIcon(Icons.cancel_outlined),
        findsNWidgets(status == '없음' ? 4 : 0),
      );
      expect(find.text('정보 없음'), findsNWidgets(status == '정보 없음' ? 4 : 0));
    }
  });

  testWidgets('작은 화면에서 글꼴 200%여도 상세와 제보가 넘치지 않는다', (tester) async {
    const size = Size(320, 568);
    await pumpScreen(tester, detail, size: size, textScale: 2);
    repository.details.last.complete(_toilet);
    await tester.pump();
    await tester.pump();
    expect(find.text('개방화장실'), findsOneWidget);
    // _toilet 은 장애인·비상벨 값이 없어 가장 긴 상태 글자가 함께 놓인다.
    expect(find.text('정보 없음'), findsNWidgets(2));

    await tester.pumpWidget(const SizedBox());
    await pumpScreen(tester, report, size: size, textScale: 2);
    expect(find.text('새로운 화장실이에요'), findsOneWidget);
  });

  testWidgets('제보 유형은 선택 상태를 읽어 주고 터치 높이가 48 이상이다', (tester) async {
    await pumpScreen(tester, report);
    final option = find.ancestor(
      of: find.text('기타'),
      matching: find.byType(InkWell),
    );
    expect(tester.getSize(option).height, greaterThanOrEqualTo(48));

    SemanticsNode node() => tester.getSemantics(find.text('기타'));
    expect(
      node(),
      isSemantics(
        label: '기타',
        hasCheckedState: true,
        isChecked: false,
        isInMutuallyExclusiveGroup: true,
        hasTapAction: true,
      ),
    );
    await tester.tap(find.text('기타'));
    await tester.pump();
    expect(node(), isSemantics(label: '기타', isChecked: true));
  });

  testWidgets('제보 응답이 없으면 알리고 다시 제출할 수 있다', (tester) async {
    await pumpScreen(tester, report);
    await tester.tap(find.text('기타'));
    await tester.pump();
    await tester.tap(find.text('제출'));
    await tester.pump();
    expect(find.text('제출'), findsNothing);

    await tester.pump(kToiletRequestTimeout);
    await tester.pump();
    expect(find.text('잠시 후 다시 시도해주세요'), findsOneWidget);
    expect(find.text('제출'), findsOneWidget);
  });

  group('제보 성공 뒤 화면 닫기', () {
    // 첫 화면 → 상세 자리 → 제보 순서로 쌓고 제출한다.
    Future<void> submitOnStack(WidgetTester tester) async {
      await pumpScreen(tester, const Text('첫 화면'));
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      for (final screen in [const Scaffold(body: Text('상세 자리')), report]) {
        unawaited(
          navigator.push(MaterialPageRoute<void>(builder: (_) => screen)),
        );
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('기타'));
      await tester.pump();
      await tester.tap(find.text('제출'));
      await tester.pump();
    }

    testWidgets('제보 화면만 닫는다', (tester) async {
      await submitOnStack(tester);
      repository.reports.single.complete();
      await tester.pumpAndSettle();
      expect(find.byType(ReportScreen), findsNothing);
      expect(find.text('상세 자리'), findsOneWidget);
    });

    testWidgets('뒤로 나가는 중에 성공해도 상세는 남는다', (tester) async {
      await submitOnStack(tester);
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(ReportScreen), findsOneWidget);
      repository.reports.single.complete();
      await tester.pumpAndSettle();
      expect(find.byType(ReportScreen), findsNothing);
      expect(find.text('상세 자리'), findsOneWidget);
      expect(find.text('제보가 접수됐어요. 감사합니다!'), findsOneWidget);
    });
  });

  test('제출 중에 다시 제출해도 요청은 한 번이고, 나간 뒤 응답도 안전하다', () async {
    final notifier = ReportNotifier(repository);
    Future<void> submit() => notifier.submitReport(
      toiletSeq: 1,
      toiletName: 'A',
      reportType: '기타',
    );
    final first = submit();
    await submit();
    expect(repository.reports, hasLength(1));

    notifier.dispose();
    repository.reports.single.complete();
    await first;
  });
}
