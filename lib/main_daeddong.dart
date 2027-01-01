import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_naver_map/flutter_naver_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:daeddong/core/analytics/analytics.dart';
import 'package:daeddong/core/constants/app_constants.dart';
import 'package:daeddong/core/router/app_router.dart';
import 'package:daeddong/core/services/review_prompt_service.dart';
import 'package:daeddong/core/services/ads_bootstrap.dart';
import 'package:daeddong/core/services/crash_reporting.dart';
import 'package:daeddong/core/theme/app_theme.dart';

const _initTimeout = Duration(seconds: 8);

// ignore: unused_element
AppLifecycleListener? _lifecycleListener;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 가장 먼저: 잡히지 않은 오류가 앱을 죽이지 않고 로그로 남도록.
  await CrashReporting.init();

  // 각 초기화는 실패·지연되어도 첫 화면이 뜨도록 개별로 감싼다.
  await _safeInit('dotenv', () => dotenv.load());
  // 사용 이벤트 측정. 설정이 없으면 꺼짐. 리뷰 게이팅보다 먼저 돌아야
  // 업데이트 사용자를 첫 실행으로 잘못 세지 않는다(설치일 키 공유).
  await _safeInit('Analytics', Analytics.init);
  await Future.wait([
    _safeInit(
      'Supabase',
      () => Supabase.initialize(
        url: AppConstants.supabaseUrl,
        anonKey: AppConstants.supabaseAnonKey,
      ),
    ),
    _safeInit(
      'NaverMap',
      () => FlutterNaverMap().init(
        clientId: AppConstants.naverMapClientId,
        onAuthFailed: (ex) => CrashReporting.record(
          ex,
          StackTrace.current,
          reason: 'Naver Map auth failed: ${ex.message}',
        ),
      ),
    ),
    // 실행 횟수 기록(인앱 리뷰 게이팅). 실패해도 앱 시작을 막지 않는다.
    _safeInit('ReviewPrompt', () => ReviewPromptService().recordAppLaunch()),
  ]);

  runApp(const ProviderScope(child: DaeddongApp()));

  // 백그라운드에서 오래 있다 돌아오면 재방문(app_open)으로 센다.
  _lifecycleListener = AppLifecycleListener(
    onPause: () => Analytics.instance.onPaused(),
    onResume: () => unawaited(Analytics.instance.onResumed()),
  );

  // 광고 SDK 초기화는 첫 화면 이후로 미룬다(느린 네트워크에서 시작 지연 방지).
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(AdsBootstrap.start());
  });
}

/// [body] 를 timeout 과 함께 실행하고, 실패해도 throw 하지 않는다.
Future<void> _safeInit(String name, Future<void> Function() body) async {
  try {
    CrashReporting.log('init $name');
    await body().timeout(_initTimeout);
  } catch (e, st) {
    CrashReporting.record(e, st, reason: '$name 초기화 실패');
  }
}

class DaeddongApp extends StatelessWidget {
  const DaeddongApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: '대똥여지도',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      builder: avoidSideCutout,
      routerConfig: appRouter,
    );
  }
}

/// iPhone 을 가로로 돌리면 카메라 자리가 옆으로 와서 왼쪽·오른쪽 버튼을 가린다.
/// 양옆만 비운다. 세로 화면과 Android 는 그대로다.
@visibleForTesting
Widget avoidSideCutout(BuildContext context, Widget? child) {
  final content = child ?? const SizedBox.shrink();
  if (defaultTargetPlatform != TargetPlatform.iOS) return content;
  return ColoredBox(
    color: Theme.of(context).colorScheme.surface,
    child: SafeArea(top: false, bottom: false, child: content),
  );
}
