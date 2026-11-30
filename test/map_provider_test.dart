import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:daeddong/features/map/providers/map_provider.dart';

void main() {
  group('isNetworkError', () {
    test('detects timeout and socket errors', () {
      expect(isNetworkError(TimeoutException('x')), isTrue);
      expect(isNetworkError(const SocketException('Failed host lookup')),
          isTrue);
    });

    test('ignores other errors', () {
      expect(isNetworkError(const FormatException('bad json')), isFalse);
    });
  });
}
