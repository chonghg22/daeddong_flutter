import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daeddong/data/models/toilet_model.dart';
import 'package:daeddong/data/repositories/toilet_repository.dart';
import 'package:daeddong/features/map/presentation/unknown_hours_cards.dart';
import 'package:daeddong/features/map/providers/map_provider.dart';

class _FakeRepository implements ToiletRepository {
  List<ToiletModel> toilets = const [];
  bool fail = false;

  @override
  Future<List<ToiletModel>> getToiletList({
    required double latitude,
    required double longitude,
    required double distance,
  }) async {
    if (fail) throw Exception('fail');
    return toilets;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ToiletModel _toilet(int seq, String? open, String? close, {String? baby}) =>
    ToiletModel(
      seq: seq,
      openTime: open,
      closeTime: close,
      babyYn: baby,
      openYn: 'Y',
    );

final _open = _toilet(1, '상시', '');
final _closed = _toilet(2, '정시', '09:00~18:00');
final _notOpen = _toilet(3, '미개방', null);
final _unknown = _toilet(4, '정시', null);
final _unknownBaby = _toilet(5, '정시', '(평일)09:00~18:00', baby: 'Y');

const _operating = FilterState(isOperatingNow: true);

void main() {
  late _FakeRepository repository;
  late MapNotifier notifier;

  List<int?> shown() =>
      notifier.state.filteredToiletList.map((t) => t.seq).toList();

  Future<void> load(List<ToiletModel> toilets) {
    repository.toilets = toilets;
    return notifier.loadToilets(37.5, 127, 500);
  }

  setUp(() {
    repository = _FakeRepository();
    notifier = MapNotifier(repository, now: () => DateTime(2026, 12, 23, 23));
  });
  tearDown(() => notifier.dispose());

  group('제안 수 N', () {
    test('운영종료와 미개방은 세지 않는다', () async {
      await load([_closed, _notOpen, _unknown, _unknownBaby]);
      notifier.applyFilter(_operating);
      expect(shown(), isEmpty);
      expect(notifier.state.unknownHoursOffer, 2);
    });

    test('다른 필터도 모두 만족해야 센다', () async {
      await load([_closed, _unknown, _unknownBaby]);
      notifier.applyFilter(_operating.copyWith(hasBaby: true));
      expect(notifier.state.unknownHoursOffer, 1);
      notifier.applyFilter(_operating.copyWith(hasCctv: true));
      expect(notifier.state.unknownHoursOffer, 0);
    });

    test('운영중인 곳이 있거나 운영중 필터가 꺼져 있으면 0', () async {
      await load([_open, _unknown]);
      notifier.applyFilter(_operating);
      expect(shown(), [1]);
      expect(notifier.state.unknownHoursOffer, 0);

      await load([_unknown]);
      notifier.applyFilter(const FilterState(hasBaby: true));
      expect(shown(), isEmpty);
      expect(notifier.state.unknownHoursOffer, 0);
    });

    test('24시간 필터를 함께 켜면 제안하지 않는다', () async {
      await load([_closed, _unknown]);
      notifier.applyFilter(_operating.copyWith(isAlwaysOpen: true));
      expect(shown(), isEmpty);
      expect(notifier.state.unknownHoursOffer, 0);
    });

    test('N이 0이면 눌러도 바뀌지 않는다', () async {
      await load([_closed]);
      notifier.applyFilter(_operating);
      notifier.showUnknownHours();
      expect(notifier.state.showingUnknownHours, isFalse);
    });
  });

  group('미확인 보기', () {
    setUp(() async {
      await load([_closed, _notOpen, _unknown, _unknownBaby]);
      notifier.applyFilter(_operating);
      notifier.showUnknownHours();
    });

    test('누르면 미확인인 곳만 나온다', () {
      expect(notifier.state.showingUnknownHours, isTrue);
      expect(shown(), [4, 5]);
      expect(notifier.state.unknownHoursOffer, 0);
    });

    test('운영중만 보기로 되돌린다', () {
      notifier.hideUnknownHours();
      expect(notifier.state.showingUnknownHours, isFalse);
      expect(shown(), isEmpty);
      expect(notifier.state.unknownHoursOffer, 2);
    });

    test('필터를 바꾸거나 끄면 풀린다', () {
      notifier.applyFilter(_operating.copyWith(hasBaby: true));
      expect(notifier.state.showingUnknownHours, isFalse);
      expect(shown(), isEmpty);

      notifier.showUnknownHours();
      expect(shown(), [5]);
      notifier.applyFilter(const FilterState());
      expect(notifier.state.showingUnknownHours, isFalse);
      expect(shown(), [2, 3, 4, 5]);
    });

    test('옮긴 곳에도 운영중인 곳이 없으면 이어진다', () async {
      await load([_closed, _unknown]);
      expect(notifier.state.showingUnknownHours, isTrue);
      expect(shown(), [4]);
    });

    test('옮긴 곳에 운영중인 곳이 있으면 풀린다', () async {
      await load([_open, _unknown]);
      expect(notifier.state.showingUnknownHours, isFalse);
      expect(shown(), [1]);

      // 다시 0건인 곳으로 가도 저절로 켜지지 않는다.
      await load([_unknown]);
      expect(shown(), isEmpty);
      expect(notifier.state.unknownHoursOffer, 1);
    });

    test('옮긴 곳에 미확인인 곳도 없으면 풀린다', () async {
      await load([_closed]);
      expect(notifier.state.showingUnknownHours, isFalse);
      expect(notifier.state.unknownHoursOffer, 0);
    });

    test('불러오기에 실패하면 보던 상태를 유지한다', () async {
      repository.fail = true;
      await notifier.loadToilets(37.6, 127, 500);
      expect(notifier.state.error, isNotNull);
      expect(notifier.state.showingUnknownHours, isTrue);
      expect(shown(), [4, 5]);
    });
  });

  group('위젯', () {
    // 좁은 화면과 큰 글씨에서도 넘치지 않아야 한다.
    Future<void> pump(WidgetTester tester, Widget child) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, app) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.5)),
            child: app!,
          ),
          home: Scaffold(body: Center(child: child)),
        ),
      );
    }

    testWidgets('0건 안내의 두 버튼', (tester) async {
      final taps = <String>[];
      await pump(
        tester,
        NoOpenToiletCard(
          unknownCount: 12,
          onShowUnknown: () => taps.add('show'),
          onClearFilter: () => taps.add('clear'),
        ),
      );
      await tester.tap(find.text('시간 미확인 12곳도 보기'));
      await tester.tap(find.text('필터 해제'));
      expect(taps, ['show', 'clear']);
      expect(find.byTooltip('안내 닫기'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('미확인 보기 표시와 되돌리기', (tester) async {
      var back = 0;
      await pump(
        tester,
        UnknownHoursNotice(count: 12, onShowOpenOnly: () => back++),
      );
      expect(find.text('시간 미확인 12곳을 보고 있어요'), findsOneWidget);
      await tester.tap(find.text('운영중만 보기'));
      expect(back, 1);
      expect(tester.takeException(), isNull);
    });
  });
}
