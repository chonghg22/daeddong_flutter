import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// [launchUrl] 과 같은 모양의 실행 함수(테스트에서 바꿔 끼우기 위함).
typedef UrlLaunchFn = Future<bool> Function(Uri url, {LaunchMode mode});

/// URL 을 열고, 실패하면 예외 대신 false 를 돌려준다.
///
/// Android 에서 [launchUrl] 은 처리할 앱이 없으면(예: 카카오맵·네이버맵 미설치)
/// false 가 아니라 `PlatformException(ACTIVITY_NOT_FOUND)` 를 던진다.
/// 그대로 두면 호출부의 스토어/웹 대체 경로가 실행되지 않아 버튼이 아무 반응을 하지 않는다.
Future<bool> safeLaunchUrl(
  Uri url, {
  LaunchMode mode = LaunchMode.platformDefault,
  UrlLaunchFn launcher = launchUrl,
}) async {
  try {
    return await launcher(url, mode: mode);
  } catch (e) {
    debugPrint('[safeLaunchUrl] ${url.scheme} 실행 실패: $e');
    return false;
  }
}
