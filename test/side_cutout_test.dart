import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daeddong/main_daeddong.dart';

void main() {
  testWidgets('옆으로 온 카메라 자리는 iPhone 에서만 비운다', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(874, 402)
      ..padding = const FakeViewPadding(left: 62, right: 62, bottom: 20);
    addTearDown(tester.view.reset);
    const key = Key('content');
    await tester.pumpWidget(
      const MaterialApp(
        builder: avoidSideCutout,
        home: SizedBox.expand(key: key),
      ),
    );
    expect(
      tester.getRect(find.byKey(key)),
      defaultTargetPlatform == TargetPlatform.iOS
          ? const Rect.fromLTRB(62, 0, 812, 402)
          : const Rect.fromLTRB(0, 0, 874, 402),
    );
  }, variant: TargetPlatformVariant.mobile());
}
