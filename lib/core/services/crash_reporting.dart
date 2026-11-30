import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

/// Firebase Crashlytics 연결.
///
/// google-services.json 이 없는 빌드(로컬·CI)에서는 [Firebase.initializeApp] 이
/// 실패한다. 이때도 앱은 계속 동작해야 하므로 예외를 삼키고 [isEnabled] 를
/// false 로 둔 채 debugPrint 로만 남긴다.
class CrashReporting {
  CrashReporting._();

  static bool _enabled = false;

  /// Crashlytics 로 실제 전송 중인지 여부.
  static bool get isEnabled => _enabled;

  /// Firebase 초기화 + Flutter/플랫폼 오류 핸들러 연결.
  /// 어떤 경우에도 throw 하지 않는다.
  static Future<void> init({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    // 핸들러는 Firebase 성공 여부와 무관하게 먼저 건다.
    // (초기화 실패 시에도 오류가 콘솔에 남도록)
    final previousFlutterOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      if (_enabled) {
        FirebaseCrashlytics.instance.recordFlutterFatalError(details);
      }
      if (previousFlutterOnError != null) {
        previousFlutterOnError(details);
      } else {
        FlutterError.presentError(details);
      }
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      record(error, stack, fatal: true, reason: 'PlatformDispatcher.onError');
      return true;
    };

    try {
      await Firebase.initializeApp().timeout(timeout);
      // 디버그 빌드에서는 수집하지 않는다(개발 중 노이즈 방지).
      await FirebaseCrashlytics.instance
          .setCrashlyticsCollectionEnabled(!kDebugMode)
          .timeout(timeout);
      _enabled = true;
    } catch (e, st) {
      _enabled = false;
      debugPrint('[CrashReporting] Firebase 비활성(google-services.json 없음?): $e');
      if (kDebugMode) debugPrint('$st');
    }
  }

  /// 치명적이지 않은 오류 기록. Crashlytics 가 꺼져 있으면 debugPrint 만.
  static void record(
    Object error,
    StackTrace? stack, {
    bool fatal = false,
    String? reason,
  }) {
    debugPrint('[CrashReporting] ${reason ?? 'error'}: $error');
    if (!_enabled) return;
    unawaited(
      FirebaseCrashlytics.instance
          .recordError(error, stack, fatal: fatal, reason: reason)
          .catchError((Object _) {}),
    );
  }

  /// 마지막 크래시 직전 흐름을 보기 위한 짧은 로그(브레드크럼).
  static void log(String message) {
    if (!_enabled) return;
    unawaited(
      FirebaseCrashlytics.instance.log(message).catchError((Object _) {}),
    );
  }
}
