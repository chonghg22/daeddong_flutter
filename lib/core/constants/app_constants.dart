import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

class AppConstants {
  AppConstants._();

  static String get naverMapClientId => dotenv.env['NAVER_MAP_CLIENT_ID']!;

  static String get supabaseUrl => dotenv.env['SUPABASE_URL']!;
  static String get supabaseAnonKey => dotenv.env['SUPABASE_ANON_KEY']!;

  static const double defaultLat = 37.5665;
  static const double defaultLng = 126.9780;

  /// 앱 안 개인정보처리방침 링크(GitHub Pages, 저장소 daeddong-privacy).
  /// 방침을 옮기면 여기와 Play Console 을 함께 바꾼다.
  static const String privacyPolicyUrl =
      'https://chonghg22.github.io/daeddong-privacy/';

  // ── AdMob ──────────────────────────────────────────────────────────
  static const bool _isRelease = bool.fromEnvironment('dart.vm.product');

  // Google 공개 테스트 배너 ID. 광고 단위 ID 는 플랫폼마다 따로 쓴다.
  static const String _androidTestBannerAdUnitId =
      'ca-app-pub-3940256099942544/6300978111';
  static const String _iosTestBannerAdUnitId =
      'ca-app-pub-3940256099942544/2934735716';

  /// 릴리스 빌드에서 배너 ID 를 읽는 `.env` 키. iOS 의 AdMob "앱 ID" 는
  /// `ios/Flutter/Daeddong.xcconfig` 에 있다.
  static String get bannerAdUnitIdKey =>
      defaultTargetPlatform == TargetPlatform.iOS
      ? 'ADMOB_DAEDDONG_IOS_BANNER_ID'
      : 'ADMOB_DAEDDONG_BANNER_ID';

  static String get bannerAdUnitId {
    if (!_isRelease) {
      return defaultTargetPlatform == TargetPlatform.iOS
          ? _iosTestBannerAdUnitId
          : _androidTestBannerAdUnitId;
    }
    final key = bannerAdUnitIdKey;
    final releaseBannerId = dotenv.env[key];
    if (releaseBannerId == null || releaseBannerId.isEmpty) {
      throw StateError('$key is missing in release build.');
    }
    return releaseBannerId;
  }
}
