import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:daeddong/core/analytics/analytics.dart';

/// 앱을 떠났다가 돌아온 횟수와, 그때를 새로 연 것으로 볼지.
typedef AppReturn = ({int count, bool reopened});

/// 앱을 한 번 연 동안의 상태. 지도 화면은 탭을 오갈 때마다 새로 만들어지므로 화면 밖에 둔다.
///
/// 화면이 완전히 가려진 시간만 잰다. 권한이나 위치 정확도 팝업은 앱을 가리지 않아 세지
/// 않고, 설정이나 지도 앱에 잠깐 다녀온 것은 [staleAfter] 보다 짧아 알리지 않는다.
class OpenSession extends StateNotifier<AppReturn> {
  OpenSession({DateTime Function() now = DateTime.now})
    : _now = now,
      super((count: 0, reopened: false)) {
    _lifecycle = AppLifecycleListener(
      onHide: () => _hiddenAt ??= _now(),
      onResume: _onResume,
    );
  }

  /// 이만큼 떠나 있었으면 다른 곳으로 옮겨 갔을 수 있다.
  static const staleAfter = Duration(minutes: 5);

  /// 이만큼 떠나 있었으면 새로 연 것으로 본다. app_open 을 다시 세는 기준과 같다.
  static const reopenAfter = Analytics.resumeGap;

  final DateTime Function() _now;
  late final AppLifecycleListener _lifecycle;
  DateTime? _hiddenAt;

  /// 이번에 연 동안 가까운 화장실 카드를 더 띄우지 않는지.
  bool cardDone = false;

  void _onResume() {
    final hiddenAt = _hiddenAt;
    _hiddenAt = null;
    if (hiddenAt == null) return;
    final away = _now().difference(hiddenAt);
    if (away < staleAfter) return;
    final reopened = away >= reopenAfter;
    if (reopened) cardDone = false;
    state = (count: state.count + 1, reopened: reopened);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }
}

final openSessionProvider = StateNotifierProvider<OpenSession, AppReturn>(
  (ref) => OpenSession(),
);
