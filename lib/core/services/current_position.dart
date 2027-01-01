import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';

/// 현재 위치를 한 번 구한다. [timeLimit] 안에 못 구하면 [TimeoutException].
///
/// Android 는 위치를 구하기 전에 Google 위치 정확도 팝업을 띄울 수 있다. 팝업이
/// 떠 있는 시간이 제한에 들어가지 않도록, 앱이 화면 맨 앞에 있을 때만 시간을 재고
/// 돌아오면 처음부터 다시 잰다. 돌아오지 않아도 [maxWait] 이 지나면 끝난다.
///
/// `getCurrentPosition` 은 자체 제한 없이는 취소할 수 없어서, 구독을 끊으면 위치
/// 요청도 멈추는 `getPositionStream` 을 쓴다.
///
/// iOS 는 이 스트림의 첫 값으로 예전에 구해 둔 위치를 줄 수 있다. 그러면 새 위치를
/// [_freshWait] 만큼 더 기다리고, 안 오면 [_maxCachedAge] 안의 값만 쓴다.
Future<Position> getCurrentPositionOnce({
  Duration timeLimit = const Duration(seconds: 10),
  Duration maxWait = const Duration(minutes: 2),
}) async {
  final result = Completer<Position>();

  void fail(Object error, [StackTrace? stackTrace]) {
    if (!result.isCompleted) result.completeError(error, stackTrace);
  }

  void timeOut() => fail(TimeoutException('현재 위치를 구하지 못함'));

  Timer? timer;
  void onStateChange(AppLifecycleState? state) {
    timer?.cancel();
    timer = state == null || state == AppLifecycleState.resumed
        ? Timer(timeLimit, timeOut)
        : null;
  }

  Timer? cachedTimer;
  final maxTimer = Timer(maxWait, timeOut);
  final lifecycle = AppLifecycleListener(onStateChange: onStateChange);
  onStateChange(WidgetsBinding.instance.lifecycleState);
  final positions =
      Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      ).listen(
        (position) {
          void complete() {
            if (!result.isCompleted) result.complete(position);
          }

          if (defaultTargetPlatform != TargetPlatform.iOS) return complete();
          final age = DateTime.now().difference(position.timestamp);
          if (age <= const Duration(seconds: 10)) return complete();
          if (age > _maxCachedAge) return;
          cachedTimer?.cancel();
          cachedTimer = Timer(_freshWait, complete);
        },
        onError: fail,
        onDone: () => fail(StateError('위치 요청이 결과 없이 끝남')),
      );

  try {
    return await result.future;
  } finally {
    timer?.cancel();
    cachedTimer?.cancel();
    maxTimer.cancel();
    lifecycle.dispose();
    unawaited(positions.cancel());
  }
}

const _freshWait = Duration(seconds: 3);
const _maxCachedAge = Duration(minutes: 5);
