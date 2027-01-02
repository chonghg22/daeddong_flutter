import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
// 플러그인이 실제로 네이티브에 보내는 호출을 보려면 같은 채널과 코덱이 필요하다.
// ignore: implementation_imports
import 'package:google_mobile_ads/src/ad_instance_manager.dart';

import 'package:daeddong/core/services/ads_bootstrap.dart';
import 'package:daeddong/core/widgets/admob_banner_widget.dart';

void main() {
  /// 광고 SDK 를 초기화하고 배너를 그린 뒤, 네이티브에 간 호출을 돌려준다.
  Future<List<MethodCall>> loadBanner(
    WidgetTester tester, {
    bool failFirstPartyId = false,
  }) async {
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(instanceManager.channel, (call) async {
      calls.add(call);
      if (call.method == 'MobileAds#setSameAppKeyEnabled' && failFirstPartyId) {
        throw PlatformException(code: 'fail');
      }
      return call.method == 'MobileAds#initialize'
          ? InitializationStatus(const {})
          : null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(instanceManager.channel, null),
    );
    AdsBootstrap.reset();
    addTearDown(AdsBootstrap.reset);

    await tester.pumpWidget(const AdmobBannerWidget());
    await AdsBootstrap.start();
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    return calls.where((c) => c.method != '_init').toList();
  }

  List<String> methods(List<MethodCall> calls) => [
    for (final call in calls)
      if (call.method != 'disposeAd') call.method,
  ];

  MethodCall bannerCall(List<MethodCall> calls) =>
      calls.singleWhere((c) => c.method == 'loadBannerAd');

  testWidgets('iPhone: 자사 ID 를 끈 뒤 초기화하고 비맞춤 광고만 요청한다', (tester) async {
    final calls = await loadBanner(tester);

    expect(methods(calls), [
      'MobileAds#setSameAppKeyEnabled',
      'MobileAds#initialize',
      'loadBannerAd',
    ]);
    expect(calls.first.arguments, {'isEnabled': false});
    expect(
      bannerCall(calls).arguments['request'],
      const AdRequest(nonPersonalizedAds: true),
    );
    // 디버그 빌드는 늘 Google 시험용 배너를 쓴다.
    expect(
      bannerCall(calls).arguments['adUnitId'],
      'ca-app-pub-3940256099942544/2934735716',
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iPhone: 자사 ID 를 끄지 못하면 광고를 요청하지 않는다', (tester) async {
    final calls = await loadBanner(tester, failFirstPartyId: true);

    expect(methods(calls), ['MobileAds#setSameAppKeyEnabled']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('Android: 광고 요청은 기본값 그대로다', (tester) async {
    final calls = await loadBanner(tester);

    expect(methods(calls), ['MobileAds#initialize', 'loadBannerAd']);
    final request = bannerCall(calls).arguments['request'] as AdRequest;
    expect(request, const AdRequest());
    expect(request.nonPersonalizedAds, isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
