import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daeddong/core/services/review_prompt_service.dart';

class _FakeReviewRequester implements ReviewRequester {
  bool available = true;
  int requestCount = 0;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<void> requestReview() async {
    requestCount += 1;
  }
}

void main() {
  late DateTime now;
  late _FakeReviewRequester requester;
  late ReviewPromptService service;

  Future<void> createService() async {
    final prefs = await SharedPreferences.getInstance();
    requester = _FakeReviewRequester();
    service = ReviewPromptService(
      preferences: prefs,
      requester: requester,
      now: () => now,
    );
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    now = DateTime(2026, 1, 1);
    await createService();
  });

  test(
    'does not request before install age and launch gates are met',
    () async {
      await service.recordAppLaunch();

      final requested = await service.recordSuccessfulCoreActionAndMaybeRequest(
        ReviewTrigger.favoriteAdded,
      );

      expect(requested, isFalse);
      expect(requester.requestCount, 0);
    },
  );

  test(
    'requests after three days, three launches, and a core action',
    () async {
      await service.recordAppLaunch();
      now = now.add(const Duration(days: 1));
      await service.recordAppLaunch();
      now = now.add(const Duration(days: 2));
      await service.recordAppLaunch();

      final requested = await service.recordSuccessfulCoreActionAndMaybeRequest(
        ReviewTrigger.navigation,
      );

      expect(requested, isTrue);
      expect(requester.requestCount, 1);
    },
  );

  test('does not request during the 90 day cooldown', () async {
    await service.recordAppLaunch();
    now = now.add(const Duration(days: 1));
    await service.recordAppLaunch();
    now = now.add(const Duration(days: 2));
    await service.recordAppLaunch();

    expect(
      await service.recordSuccessfulCoreActionAndMaybeRequest(
        ReviewTrigger.navigation,
      ),
      isTrue,
    );

    expect(
      await service.recordSuccessfulCoreActionAndMaybeRequest(
        ReviewTrigger.favoriteAdded,
      ),
      isFalse,
    );
    expect(requester.requestCount, 1);
  });

  test('requests again after cooldown but stops at lifetime cap', () async {
    await service.recordAppLaunch();
    await service.recordAppLaunch();
    now = now.add(const Duration(days: 3));
    await service.recordAppLaunch();

    for (var i = 0; i < ReviewPromptConfig.maxAttemptCount; i += 1) {
      expect(
        await service.recordSuccessfulCoreActionAndMaybeRequest(
          ReviewTrigger.navigation,
        ),
        isTrue,
      );
      now = now.add(ReviewPromptConfig.cooldown);
    }

    expect(
      await service.recordSuccessfulCoreActionAndMaybeRequest(
        ReviewTrigger.navigation,
      ),
      isFalse,
    );
    expect(requester.requestCount, ReviewPromptConfig.maxAttemptCount);
  });

  test('does not count unavailable platform as a request attempt', () async {
    requester.available = false;
    await service.recordAppLaunch();
    await service.recordAppLaunch();
    now = now.add(const Duration(days: 3));
    await service.recordAppLaunch();

    expect(
      await service.recordSuccessfulCoreActionAndMaybeRequest(
        ReviewTrigger.favoriteAdded,
      ),
      isFalse,
    );

    requester.available = true;
    expect(
      await service.recordSuccessfulCoreActionAndMaybeRequest(
        ReviewTrigger.favoriteAdded,
      ),
      isTrue,
    );
    expect(requester.requestCount, 1);
  });
}
