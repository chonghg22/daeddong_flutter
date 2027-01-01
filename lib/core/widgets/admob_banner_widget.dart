import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'package:daeddong/core/constants/app_constants.dart';
import 'package:daeddong/core/services/ads_bootstrap.dart';
import 'package:daeddong/core/services/crash_reporting.dart';

/// 고정 높이(50px) AdMob 배너 위젯.
/// 광고 로드 전에도 높이를 유지해 레이아웃이 흔들리지 않습니다.
class AdmobBannerWidget extends StatefulWidget {
  const AdmobBannerWidget({super.key});

  @override
  State<AdmobBannerWidget> createState() => _AdmobBannerWidgetState();
}

class _AdmobBannerWidgetState extends State<AdmobBannerWidget> {
  BannerAd? _bannerAd;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _loadAd();
  }

  Future<void> _loadAd() async {
    // MobileAds 초기화(첫 화면 이후 시작)가 끝난 뒤 로드한다.
    final ready = await AdsBootstrap.ready;
    if (!ready || !mounted) return;

    final String adUnitId;
    try {
      adUnitId = AppConstants.bannerAdUnitId;
    } catch (e, st) {
      // 릴리스 빌드에서 .env 의 배너 ID 누락 → 광고 없이 동작.
      CrashReporting.record(e, st, reason: 'AdMob 배너 ID 없음');
      return;
    }

    _bannerAd = BannerAd(
      adUnitId: adUnitId,
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (_) {
          if (mounted) setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, error) {
          debugPrint(
            '[AdmobBannerWidget] onAdFailedToLoad code=${error.code} message=${error.message}',
          );
          ad.dispose();
          _bannerAd = null;
        },
      ),
    )..load();
  }

  @override
  void dispose() {
    _bannerAd?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 50,
      child: _loaded && _bannerAd != null
          ? _buildAd(_bannerAd!)
          : const SizedBox.shrink(),
    );
  }

  Widget _buildAd(BannerAd ad) {
    final view = AdWidget(ad: ad);
    if (defaultTargetPlatform != TargetPlatform.iOS) return view;
    // iOS 는 광고보다 넓게 그리면 남는 양옆이 검게 나온다.
    return Center(
      child: SizedBox(width: ad.size.width.toDouble(), child: view),
    );
  }
}
