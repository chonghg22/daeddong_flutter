import 'dart:async';

import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'package:daeddong/core/services/crash_reporting.dart';

/// AdMob 초기화를 첫 화면 이후로 미루고, 배너는 초기화가 끝난 뒤 로드한다.
class AdsBootstrap {
  AdsBootstrap._();

  static Completer<bool>? _completer;

  /// 초기화 결과(성공 true). [start] 전에 호출해도 [start] 가 끝나면 완료된다.
  static Future<bool> get ready => (_completer ??= Completer<bool>()).future;

  /// 첫 프레임 이후에 호출. 실패해도 throw 하지 않는다.
  static Future<void> start({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final completer = _completer ??= Completer<bool>();
    if (completer.isCompleted) return;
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
