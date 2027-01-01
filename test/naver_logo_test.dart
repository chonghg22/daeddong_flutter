import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daeddong/core/widgets/admob_banner_widget.dart';
import 'package:daeddong/features/map/presentation/first_run_card.dart';

import 'map_harness.dart';

void main() {
  for (final (size, scale) in const [
    (Size(402, 760), 1.0),
    (Size(360, 640), 1.0),
    (Size(320, 568), 2.0),
    (Size(640, 360), 1.0),
    (Size(800, 360), 1.0),
  ]) {
    for (final firstLaunch in [true, false]) {
      testWidgets('네이버 로고가 가려지지 않는다 '
          '${size.width}x${size.height} 글꼴 $scale 첫 실행 $firstLaunch', (
        tester,
      ) async {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final harness = MapHarness(tester, firstLaunch: firstLaunch);
        await harness.pump(app: harness.shell);

        final options = harness.map.options;
        // 지도 중심을 옮기는 여백은 쓰지 않는다.
        expect(options.contentPadding, EdgeInsets.zero);

        // 플러그인은 로고(48x17) 오른쪽 16px 뒤에 축척(최대 94px)을 그린다.
        final slot = tester.getRect(find.byType(AdmobBannerWidget));
        final banner = Rect.fromCenter(
          center: slot.center,
          width: 320,
          height: slot.height,
        );
        final wide = size.width > 600;
        final logo = Rect.fromLTWH(
          options.logoMargin.left,
          slot.bottom - options.logoMargin.bottom - 17,
          // 640 폭에서는 축척이 길면 광고에 닿을 수 있어 로고만 본다.
          wide ? 48 : 48 + 16 + 94,
          17,
        );
        expect(logo.overlaps(banner), isFalse);
        // 좁은 화면은 광고 바로 위, 넓은 화면은 광고 옆.
        expect(banner.top - logo.bottom, wide ? lessThan(0) : 6);
        for (final covering in [
          find.byTooltip('내 위치'),
          find.byType(FloatingActionButton),
          find.byType(FirstRunCard),
        ]) {
          for (final element in covering.evaluate()) {
            final rect = tester.getRect(find.byWidget(element.widget));
            expect(logo.overlaps(rect), isFalse, reason: '$covering $rect');
          }
        }
        expect(
          find.byType(FirstRunCard),
          firstLaunch ? findsOneWidget : findsNothing,
        );
      });
    }
  }
}
