import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'package:daeddong/core/services/crash_reporting.dart';

/// AdMob 초기화를 첫 화면 이후로 미루고, 배너는 초기화가 끝난 뒤 로드한다.
class AdsBootstrap {
  AdsBootstrap._();

  static Completer<bool>? _completer;

  /// 초기화 결과(성공 true). [start] 전에 호출해도 [start] 가 끝나면 완료된다.
  static Future<bool> get ready => (_completer ??= Completer<bool>()).future;

  /// 배너 광고 요청. iPhone 은 추적 허용을 묻지 않으므로 비맞춤 광고만 받는다.
  static AdRequest get bannerRequest =>
      defaultTargetPlatform == TargetPlatform.iOS
      ? const AdRequest(nonPersonalizedAds: true)
      : const AdRequest();

  @visibleForTesting
  static void reset() => _completer = null;

  /// 첫 프레임 이후에 호출. 실패해도 throw 하지 않는다.
  static Future<void> start({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final completer = _completer ??= Completer<bool>();
    if (completer.isCompleted) return;
    try {
      // iPhone: 같은 개발자의 앱을 잇는 Google 게시자 자사 ID 를 끈다. 첫 광고 요청부터
      // 적용되도록 초기화보다 먼저 부른다. Android 에서는 아무 일도 하지 않는다.
      await MobileAds.instance.setSameAppKeyEnabled(false).timeout(timeout);
    } catch (e, st) {
      // 꺼졌는지 모르면 광고를 띄우지 않는다.
      CrashReporting.record(e, st, reason: '게시자 자사 ID 끄기 실패');
      completer.complete(false);
      return;
    }
    try {
      await MobileAds.instance.initialize().timeout(timeout);
      completer.complete(true);
    } catch (e, st) {
      CrashReporting.record(e, st, reason: 'MobileAds.initialize 실패');
      // 시간 초과는 SDK 가 계속 초기화 중이므로 배너 로드는 시도한다.
      // 그 밖의 예외(SDK 오류)면 배너를 띄우지 않는다.
      completer.complete(e is TimeoutException);
    }
  }
}
