import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show appBuildName, appBuildNumber;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daeddong/core/analytics/umami_client.dart';

enum FirstRunChoice {
  useLocation('use_location'),
  browseMap('browse_map');

  const FirstRunChoice(this.value);
  final String value;
}

enum FirstRunSource { gps, map }

enum FirstRunOutcome {
  found('found'),
  empty('empty'),
  error('error'),
  locationUnavailable('location_unavailable');

  const FirstRunOutcome(this.value);
  final String value;
}

/// 앱 사용 이벤트 측정(셀프호스팅 Umami).
///
/// 보내는 값은 이벤트 이름과 아래의 짧은 구간·종류 문자열뿐이다.
/// 위치 좌표, 기기 ID, 광고 ID, 화장실 ID·이름은 보내지 않는다.
/// 모든 이벤트의 data 에는 앱 버전([versionData])이 함께 들어간다.
/// `.env` 에 `UMAMI_HOST`·`UMAMI_WEBSITE_ID` 가 없으면 아무것도 보내지 않는다.
///
/// | 이벤트 | data |
/// | --- | --- |
/// | app_first_open | - |
/// | app_open | start(cold/resume), day(d0…d30+), first_of_day, return_d1?, return_d7? |
/// | location_permission | result(granted/denied/permanently_denied), step(already/requested/guide_cancelled) |
/// | first_run_choice | choice(use_location/browse_map) |
/// | first_run_result | source(gps/map), result, elapsed(구간) |
/// | map_first_load | result(success/fail), time(구간), count(구간) 또는 error(network/other) |
/// | nearby_card | result(found/empty/error) |
/// | nearby_action | action(directions/info/widen/clear_filter/show_unknown/retry/browse/close) |
/// | marker_tap | - |
/// | detail_view | - |
/// | directions | app(naver/kakao) |
/// | favorite_add / favorite_remove | - |
class Analytics {
  Analytics({
    UmamiClient? client,
    SharedPreferences? preferences,
    DateTime Function()? now,
  }) : _client = client,
       _preferences = preferences,
       _now = now ?? DateTime.now;

  /// 앱 전역 인스턴스. [init] 전에는 전송이 꺼진 상태.
  static Analytics instance = Analytics();

  static const installIdKey = 'analytics_install_id';
  static const installDateKey = 'analytics_install_date_ms';
  static const lastOpenDayKey = 'analytics_last_open_day';

  /// 이전 버전(분석 도입 전)에서 업데이트한 사용자의 설치일 추정용.
  static const legacyInstallDateKey = 'review_prompt_install_date_ms';

  /// 백그라운드에 이만큼 있다가 돌아오면 새 app_open 으로 본다.
  static const resumeGap = Duration(minutes: 30);

  UmamiClient? _client;
  SharedPreferences? _preferences;
  final DateTime Function() _now;
  final Stopwatch _sinceStart = Stopwatch()..start();
  DateTime? _installDate;
  DateTime? _pausedAt;
  bool _mapFirstLoadReported = false;
  Duration? _firstRunChoiceAt;
  final _firstRunReportedSources = <FirstRunSource>{};

  bool get isEnabled => _client?.isEnabled ?? false;

  /// `.env` 설정을 읽어 전역 인스턴스를 만들고 app_first_open/app_open 을 보낸다.
  /// 실패해도 throw 하지 않는다(측정이 앱 시작을 막으면 안 됨).
  static Future<void> init() async {
    try {
      final config = UmamiConfig(
        host: _env('UMAMI_HOST'),
        websiteId: _env('UMAMI_WEBSITE_ID'),
      );
      if (!config.isEnabled) {
        debugPrint('[Analytics] 설정 없음 → 전송 끔');
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      final analytics = Analytics(preferences: prefs);
      final sessionId = await analytics._ensureInstallId(prefs);
      analytics._client = UmamiClient(
        config: config,
        sessionId: sessionId,
        userAgent: _userAgent(),
        commonData: versionData(appBuildName, appBuildNumber),
      );
      instance = analytics;
      await analytics.recordLaunch();
    } catch (e) {
      debugPrint('[Analytics] init 실패(무시): $e');
    }
  }

  static String _env(String key) {
    try {
      return dotenv.env[key] ?? '';
    } catch (_) {
      return '';
    }
  }

  /// 이벤트에 붙일 앱 버전. 값이 없으면 그 키만 빼고 이벤트는 그대로 보낸다.
  ///
  /// Umami 는 숫자를 `12.0000` 으로 저장하므로 버전 코드도 문자열로 보낸다.
  @visibleForTesting
  static Map<String, Object> versionData(String? name, String? code) => {
    if (name != null && name.isNotEmpty) 'app_version': name,
    if (code != null && code.isNotEmpty) 'app_build': code,
  };

  /// Umami 가 OS 를 구분할 정도만. 기기 모델·OS 버전은 넣지 않는다.
  static String _userAgent() {
    final os = Platform.isIOS
        ? 'iPhone; CPU iPhone OS like Mac OS X'
        : 'Linux; Android';
    return 'Mozilla/5.0 ($os) DaeddongApp';
  }

  /// 앱 시작 시 1회: 설치 첫 실행이면 app_first_open, 그리고 app_open.
  Future<void> recordLaunch() async {
    try {
      final prefs = await _prefs();
      var firstOpen = false;
      final stored = prefs.getInt(installDateKey);
      if (stored != null) {
        _installDate = DateTime.fromMillisecondsSinceEpoch(stored);
      } else {
        final legacy = prefs.getInt(legacyInstallDateKey);
        // 분석 도입 전부터 쓰던 사용자면 첫 실행이 아니다.
        firstOpen = legacy == null;
        _installDate = legacy != null
            ? DateTime.fromMillisecondsSinceEpoch(legacy)
            : _now();
        await prefs.setInt(
          installDateKey,
          _installDate!.millisecondsSinceEpoch,
        );
      }
      if (firstOpen) _track('app_first_open');
      await _trackAppOpen(prefs, cold: true);
    } catch (e) {
      debugPrint('[Analytics] recordLaunch 실패(무시): $e');
    }
  }

  /// 앱이 백그라운드로 갈 때.
  void onPaused() => _pausedAt = _now();

  /// 앱이 다시 앞으로 올 때. 오래 떠나 있었으면 app_open 을 보낸다.
  Future<void> onResumed() async {
    final pausedAt = _pausedAt;
    _pausedAt = null;
    if (pausedAt == null || _now().difference(pausedAt) < resumeGap) return;
    try {
      await _trackAppOpen(await _prefs(), cold: false);
    } catch (_) {}
  }

  Future<void> _trackAppOpen(
    SharedPreferences prefs, {
    required bool cold,
  }) async {
    final install = _installDate ?? _now();
    final day = daysBetween(install, _now());
    final firstOfDay = prefs.getInt(lastOpenDayKey) != day;
    if (firstOfDay) await prefs.setInt(lastOpenDayKey, day);
    _track('app_open', {
      'start': cold ? 'cold' : 'resume',
      'day': dayBucket(day),
      'first_of_day': firstOfDay,
      if (firstOfDay && day == 1) 'return_d1': true,
      if (firstOfDay && day == 7) 'return_d7': true,
    });
  }

  /// 위치 권한 결과: granted / denied / permanently_denied.
  /// [step]: already(이미 결정됨) / requested(시스템 팝업) / guide_cancelled(안내 팝업에서 취소).
  void locationPermission(String result, {required String step}) =>
      _track('location_permission', {'result': result, 'step': step});

  void firstRunChoice(FirstRunChoice choice) {
    if (_firstRunChoiceAt != null) return;
    _firstRunChoiceAt = _sinceStart.elapsed;
    _track('first_run_choice', {'choice': choice.value});
  }

  /// 첫 실행 동안 각 탐색 방식에서 처음 도달한 결과만 기록한다.
  void firstRunResult(FirstRunSource source, FirstRunOutcome outcome) {
    if (!_firstRunReportedSources.add(source)) return;
    _track('first_run_result', {
      'source': source.name,
      'result': outcome.value,
      'elapsed': durationBucket(
        _sinceStart.elapsed - (_firstRunChoiceAt ?? Duration.zero),
      ),
    });
  }

  /// 앱 실행 후 처음 화장실 목록을 받았을 때(성공/실패) 1회.
  void mapFirstLoad({
    required bool success,
    int toiletCount = 0,
    bool networkError = false,
  }) {
    if (_mapFirstLoadReported) return;
    _mapFirstLoadReported = true;
    _track('map_first_load', {
      'result': success ? 'success' : 'fail',
      'time': durationBucket(_sinceStart.elapsed),
      if (success) 'count': countBucket(toiletCount),
      if (!success) 'error': networkError ? 'network' : 'other',
    });
  }

  /// 두 번째 실행부터 뜨는 가까운 화장실 카드의 결과: found / empty / error.
  void nearbyCard(String result) => _track('nearby_card', {'result': result});

  /// 그 카드에서 누른 버튼.
  void nearbyAction(String action) =>
      _track('nearby_action', {'action': action});

  void markerTap() => _track('marker_tap');

  void detailView() => _track('detail_view');

  /// 길 안내 앱 종류만: naver / kakao.
  void directions(String app) => _track('directions', {'app': app});

  void favoriteAdd() => _track('favorite_add');

  void favoriteRemove() => _track('favorite_remove');

  void myToiletAdd() => _client?.trackWithoutSession('my_toilet_add');

  void myToiletDelete() => _client?.trackWithoutSession('my_toilet_delete');

  void _track(String name, [Map<String, Object>? data]) {
    try {
      _client?.track(name, data);
    } catch (_) {}
  }

  Future<SharedPreferences> _prefs() async =>
      _preferences ??= await SharedPreferences.getInstance();

  Future<String> _ensureInstallId(SharedPreferences prefs) async {
    final existing = prefs.getString(installIdKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final id = randomId();
    await prefs.setString(installIdKey, id);
    return id;
  }

  /// 설치마다 새로 만드는 무작위 UUID v4 (기기·계정과 무관).
  @visibleForTesting
  static String randomId([Random? random]) {
    final r = random ?? Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
        '${h.substring(16, 20)}-${h.substring(20)}';
  }

  /// 설치일과 오늘 사이의 달력 날짜 차이(기기 현지 날짜 기준).
  @visibleForTesting
  static int daysBetween(DateTime from, DateTime to) {
    final a = DateTime.utc(from.year, from.month, from.day);
    final b = DateTime.utc(to.year, to.month, to.day);
    final d = b.difference(a).inDays;
    return d < 0 ? 0 : d;
  }

  @visibleForTesting
  static String dayBucket(int day) {
    if (day <= 1) return 'd$day';
    if (day < 7) return 'd2_6';
    if (day == 7) return 'd7';
    if (day < 14) return 'd8_13';
    if (day < 30) return 'd14_29';
    return 'd30+';
  }

  @visibleForTesting
  static String durationBucket(Duration d) {
    final ms = d.inMilliseconds;
    if (ms < 1000) return '<1s';
    if (ms < 2000) return '1-2s';
    if (ms < 3000) return '2-3s';
    if (ms < 5000) return '3-5s';
    if (ms < 10000) return '5-10s';
    return '10s+';
  }

  @visibleForTesting
  static String countBucket(int n) {
    if (n <= 0) return '0';
    if (n < 10) return '1-9';
    if (n < 50) return '10-49';
    if (n < 100) return '50-99';
    return '100+';
  }
}
