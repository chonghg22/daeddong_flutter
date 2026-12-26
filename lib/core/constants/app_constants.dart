import 'package:flutter_dotenv/flutter_dotenv.dart';

class AppConstants {
  AppConstants._();

  static String get naverMapClientId => dotenv.env['NAVER_MAP_CLIENT_ID']!;

  static String get supabaseUrl => dotenv.env['SUPABASE_URL']!;
  static String get supabaseAnonKey => dotenv.env['SUPABASE_ANON_KEY']!;

  static const double defaultLat = 37.5665;
  static const double defaultLng = 126.9780;

  /// 앱 안 개인정보처리방침 링크. 지금 Play 스토어에 등록된 주소와 같다.
  /// 방침을 옮기면 여기와 Play Console 을 함께 바꾼다.
  static const String privacyPolicyUrl =
      'https://raw.githubusercontent.com/chonghg22/daeddong-client-frontend/main/docs/privacy-policy.md';

  // ── AdMob ──────────────────────────────────────────────────────────
  static const bool _isRelease = bool.fromEnvironment('dart.vm.product');

  static const String _testBannerAdUnitId =
      'ca-app-pub-3940256099942544/6300978111';

  static String get bannerAdUnitId {
    if (!_isRelease) return _testBannerAdUnitId;
    final releaseBannerId = dotenv.env['ADMOB_DAEDDONG_BANNER_ID'];
    if (releaseBannerId == null || releaseBannerId.isEmpty) {
      throw StateError('ADMOB_DAEDDONG_BANNER_ID is missing in release build.');
    }
    return releaseBannerId;
  }
}
