import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daeddong/core/constants/app_constants.dart';

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('플랫폼마다 자기 테스트 배너 ID 와 .env 키를 쓴다', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(
      AppConstants.bannerAdUnitId,
      'ca-app-pub-3940256099942544/6300978111',
    );
    expect(AppConstants.bannerAdUnitIdKey, 'ADMOB_DAEDDONG_BANNER_ID');

    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(
      AppConstants.bannerAdUnitId,
      'ca-app-pub-3940256099942544/2934735716',
    );
    expect(AppConstants.bannerAdUnitIdKey, 'ADMOB_DAEDDONG_IOS_BANNER_ID');
  });
}
