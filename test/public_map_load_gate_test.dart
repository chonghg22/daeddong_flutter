import 'package:flutter_test/flutter_test.dart';

import 'package:daeddong/features/map/presentation/public_map_load_gate.dart';

void main() {
  test(
    'personal flow invalidates delayed map requests without blocking future public browsing',
    () {
      final gate = PublicMapLoadGate();
      final old = gate.ticket;
      expect(gate.allows(old), isTrue);
      expect(gate.pause(), isTrue);
      expect(gate.pause(), isFalse);
      expect(gate.ticket, isNull);
      expect(gate.allows(old), isFalse);
      gate.resume();
      expect(gate.allows(old), isFalse);
      expect(gate.allows(gate.ticket), isTrue);
    },
  );
}
