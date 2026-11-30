import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:daeddong/core/utils/safe_launch.dart';

void main() {
  final appUrl = Uri.parse('nmap://navigation?dlat=37.5&dlng=127.0');

  test('앱이 없어 ACTIVITY_NOT_FOUND 를 던지면 false 를 돌려준다', () async {
    Future<bool> throwing(
      Uri url, {
      LaunchMode mode = LaunchMode.platformDefault,
    }) => throw PlatformException(code: 'ACTIVITY_NOT_FOUND');

    expect(await safeLaunchUrl(appUrl, launcher: throwing), isFalse);
  });

  test('실행 결과와 mode 를 그대로 전달한다', () async {
    LaunchMode? received;
    Future<bool> ok(
      Uri url, {
      LaunchMode mode = LaunchMode.platformDefault,
    }) async {
      received = mode;
      return true;
    }

    expect(
      await safeLaunchUrl(
        appUrl,
        mode: LaunchMode.externalApplication,
        launcher: ok,
      ),
      isTrue,
    );
    expect(received, LaunchMode.externalApplication);
  });

  test('launcher 가 false 면 false', () async {
    Future<bool> no(
      Uri url, {
      LaunchMode mode = LaunchMode.platformDefault,
    }) async => false;

    expect(await safeLaunchUrl(appUrl, launcher: no), isFalse);
  });
}
