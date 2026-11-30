import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_naver_map/flutter_naver_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:daeddong/core/constants/app_constants.dart';
import 'package:daeddong/core/router/app_router.dart';
import 'package:daeddong/core/services/review_prompt_service.dart';
import 'package:daeddong/core/services/ads_bootstrap.dart';
import 'package:daeddong/core/services/crash_reporting.dart';
import 'package:daeddong/core/theme/app_theme.dart';

const _initTimeout = Duration(seconds: 8);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 가장 먼저: 이후 초기화 실패도 Crashlytics 에 남도록.
  await CrashReporting.init();

  // 각 초기화는 실패·지연되어도 첫 화면이 뜨도록 개별로 감싼다.
  await _safeInit('dotenv', () => dotenv.load());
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
      routerConfig: appRouter,
    );
  }
}
