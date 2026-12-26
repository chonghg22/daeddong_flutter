import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:daeddong/core/constants/app_constants.dart';
import 'package:daeddong/core/utils/safe_launch.dart';
import 'package:daeddong/features/favorites/presentation/favorites_screen.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> choosePolicy(WidgetTester tester, UrlLaunchFn launcher) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(home: FavoritesScreen(launcher: launcher)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('더보기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('개인정보처리방침'));
    await tester.pumpAndSettle();
  }

  testWidgets('더보기에서 방침을 외부 브라우저로 연다', (tester) async {
    final opened = <(Uri, LaunchMode)>[];
    await choosePolicy(tester, (
      url, {
      mode = LaunchMode.platformDefault,
    }) async {
      opened.add((url, mode));
      return true;
    });

    expect(opened, [
      (
        Uri.parse(AppConstants.privacyPolicyUrl),
        LaunchMode.externalApplication,
      ),
    ]);
    expect(find.text('개인정보처리방침을 열 수 없어요.'), findsNothing);
  });

  testWidgets('열지 못하면 알려 준다', (tester) async {
    await choosePolicy(
      tester,
      (url, {mode = LaunchMode.platformDefault}) async => false,
    );

    expect(find.text('개인정보처리방침을 열 수 없어요.'), findsOneWidget);
  });
}
