import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum ReviewTrigger { navigation, favoriteAdded }

class ReviewPromptConfig {
  static const minInstalledAge = Duration(days: 3);
  static const minLaunchCount = 3;
  static const minCoreActionCount = 1;
  static const cooldown = Duration(days: 90);
  static const maxAttemptCount = 3;
}

abstract class ReviewRequester {
  Future<bool> isAvailable();

  Future<void> requestReview();
}

class InAppReviewRequester implements ReviewRequester {
  InAppReviewRequester([InAppReview? inAppReview])
    : _inAppReview = inAppReview ?? InAppReview.instance;

  final InAppReview _inAppReview;

  @override
  Future<bool> isAvailable() => _inAppReview.isAvailable();

  @override
  Future<void> requestReview() => _inAppReview.requestReview();
}

class ReviewPromptService {
  ReviewPromptService({
    SharedPreferences? preferences,
    ReviewRequester? requester,
    DateTime Function()? now,
  }) : _preferences = preferences,
       _requester = requester ?? InAppReviewRequester(),
       _now = now ?? DateTime.now;

  static const _installDateKey = 'review_prompt_install_date_ms';
  static const _launchCountKey = 'review_prompt_launch_count';
  static const _coreActionCountKey = 'review_prompt_core_action_count';
  static const _lastAttemptDateKey = 'review_prompt_last_attempt_date_ms';
  static const _attemptCountKey = 'review_prompt_attempt_count';
  static const _lastAttemptTriggerKey = 'review_prompt_last_attempt_trigger';

  SharedPreferences? _preferences;
  final ReviewRequester _requester;
  final DateTime Function() _now;

  /// 앱 시작 시 기록한 실행 횟수로 기존 설치를 구분한다.
  Future<bool> isFirstLaunch() async =>
      (await _prefs()).getInt(_launchCountKey) == 1;

  Future<void> recordAppLaunch() async {
    final prefs = await _prefs();
    await _ensureInstallDate(prefs);
    await prefs.setInt(
      _launchCountKey,
      (prefs.getInt(_launchCountKey) ?? 0) + 1,
    );
  }

  Future<bool> recordSuccessfulCoreActionAndMaybeRequest(
    ReviewTrigger trigger,
  ) async {
    final prefs = await _prefs();
    await _ensureInstallDate(prefs);
    await prefs.setInt(
      _coreActionCountKey,
      (prefs.getInt(_coreActionCountKey) ?? 0) + 1,
    );

    return maybeRequestReview(trigger);
  }

  Future<bool> maybeRequestReview(ReviewTrigger trigger) async {
    final prefs = await _prefs();
    await _ensureInstallDate(prefs);

    try {
      if (!_isEligible(prefs)) return false;
      if (!await _requester.isAvailable()) return false;

      await _recordAttempt(prefs, trigger);
      await _requester.requestReview();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<SharedPreferences> _prefs() async {
    return _preferences ??= await SharedPreferences.getInstance();
  }

  Future<void> _ensureInstallDate(SharedPreferences prefs) async {
    if (prefs.getInt(_installDateKey) != null) return;
    await prefs.setInt(_installDateKey, _now().millisecondsSinceEpoch);
  }

  bool _isEligible(SharedPreferences prefs) {
    final now = _now();
    final installDateMs = prefs.getInt(_installDateKey);
    if (installDateMs == null) return false;

    final installDate = DateTime.fromMillisecondsSinceEpoch(installDateMs);
    if (now.difference(installDate) < ReviewPromptConfig.minInstalledAge) {
      return false;
    }

    if ((prefs.getInt(_launchCountKey) ?? 0) <
        ReviewPromptConfig.minLaunchCount) {
      return false;
    }

    if ((prefs.getInt(_coreActionCountKey) ?? 0) <
        ReviewPromptConfig.minCoreActionCount) {
      return false;
    }

    if ((prefs.getInt(_attemptCountKey) ?? 0) >=
        ReviewPromptConfig.maxAttemptCount) {
      return false;
    }

    final lastAttemptDateMs = prefs.getInt(_lastAttemptDateKey);
    if (lastAttemptDateMs == null) return true;

    final lastAttemptDate = DateTime.fromMillisecondsSinceEpoch(
      lastAttemptDateMs,
    );
    return now.difference(lastAttemptDate) >= ReviewPromptConfig.cooldown;
  }

  Future<void> _recordAttempt(
    SharedPreferences prefs,
    ReviewTrigger trigger,
  ) async {
    await prefs.setInt(_lastAttemptDateKey, _now().millisecondsSinceEpoch);
    await prefs.setString(_lastAttemptTriggerKey, trigger.name);
    await prefs.setInt(
      _attemptCountKey,
      (prefs.getInt(_attemptCountKey) ?? 0) + 1,
    );
  }
}

final reviewPromptServiceProvider = Provider<ReviewPromptService>(
  (ref) => ReviewPromptService(),
);
