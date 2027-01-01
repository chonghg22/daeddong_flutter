import 'package:flutter/foundation.dart';

/// 전역 오류 핸들러.
///
/// 별도 크래시 수집 SDK는 쓰지 않는다. 크래시 확인은 Play Console의
/// Android vitals와 App Store Connect의 충돌 보고로 한다(네이티브 크래시만 집계,
/// Dart 예외는 집계 안 됨).
/// 여기서는 잡히지 않은 Dart 오류가 앱을 종료시키지 않도록 받아서
/// debugPrint로만 남긴다.
class CrashReporting {
  CrashReporting._();

  /// Flutter/플랫폼 오류 핸들러 연결. 어떤 경우에도 throw 하지 않는다.
  static Future<void> init() async {
    final previousFlutterOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      if (previousFlutterOnError != null) {
        previousFlutterOnError(details);
      } else {
        FlutterError.presentError(details);
      }
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      record(error, stack, fatal: true, reason: 'PlatformDispatcher.onError');
      // true: 처리됨으로 표시해 앱이 종료되지 않게 한다.
      return true;
    };
  }

  /// 오류 기록(debugPrint).
  static void record(
    Object error,
    StackTrace? stack, {
    bool fatal = false,
    String? reason,
  }) {
    debugPrint(
      '[CrashReporting]${fatal ? ' fatal' : ''} '
      '${reason ?? 'error'}: $error',
    );
    if (kDebugMode && stack != null) debugPrint('$stack');
  }

  /// 디버그용 짧은 흐름 로그.
  static void log(String message) {
    if (kDebugMode) debugPrint('[CrashReporting] $message');
  }
}
