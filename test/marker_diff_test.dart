import 'package:flutter_test/flutter_test.dart';

import 'package:daeddong/data/models/toilet_model.dart';
import 'package:daeddong/features/map/presentation/marker_diff.dart';

ToiletModel t(int? seq, double lat, double lng) =>
    ToiletModel(seq: seq, latitude: lat, longitude: lng);

void main() {
  group('markerIdFor', () {
    test('uses seq when present', () {
      expect(markerIdFor(t(7, 37.5, 127.0)), 'toilet_7');
    });

    test('is stable from coordinates when seq is null', () {
      expect(markerIdFor(t(null, 37.5, 127.0)),
          markerIdFor(t(null, 37.5, 127.0)));
    });
  });

  group('selectMarkerTargets', () {
    test('drops toilets without coordinates', () {
      final r = selectMarkerTargets(
        [t(1, 37.5, 127.0), const ToiletModel(seq: 2)],
        centerLat: 37.5,
        centerLng: 127.0,
      );
      expect(r.keys, ['toilet_1']);
    });

    test(
      'drops non-finite and out-of-range coordinates before deduplication',
      () {
        final valid = t(1, 37.5, 127);
        final targets = selectMarkerTargets(
          [
            t(1, double.nan, 127),
            t(2, 37.5, double.infinity),
            t(3, -91, 127),
            t(4, 37.5, 181),
            valid,
            valid,
          ],
          centerLat: 37.5,
          centerLng: 127,
        );
        expect(targets, {'toilet_1': valid});
      },
    );

    test('keeps the nearest maxCount toilets', () {
      final list = [
        for (var i = 0; i < 10; i++) t(i, 37.5 + i * 0.001, 127.0),
      ].reversed.toList();
      final r = selectMarkerTargets(
        list,
        centerLat: 37.5,
        centerLng: 127.0,
        maxCount: 3,
      );
      expect(r.keys.toSet(), {'toilet_0', 'toilet_1', 'toilet_2'});
    });
  });

  group('diffMarkers', () {
    Map<String, ToiletModel> m(List<ToiletModel> l) =>
        {for (final x in l) markerIdFor(x): x};

    test('no change when same set', () {
      final a = m([t(1, 37.5, 127.0), t(2, 37.6, 127.0)]);
      expect(diffMarkers(a, Map.of(a)).isEmpty, isTrue);
    });

    test('adds and removes only the difference', () {
      final a = m([t(1, 37.5, 127.0), t(2, 37.6, 127.0)]);
      final b = m([t(2, 37.6, 127.0), t(3, 37.7, 127.0)]);
      final d = diffMarkers(a, b);
      expect(d.clearAll, isFalse);
      expect(d.toRemove, {'toilet_1'});
      expect(d.toAdd, {'toilet_3'});
    });

    test('re-adds a marker whose position changed', () {
      final a = m([t(1, 37.5, 127.0)]);
      final b = m([t(1, 37.55, 127.0)]);
      final d = diffMarkers(a, b);
      expect(d.toRemove, {'toilet_1'});
      expect(d.toAdd, {'toilet_1'});
    });

    test('falls back to clearAll when most markers go away', () {
      final a = m([for (var i = 0; i < 200; i++) t(i, 37.5, 127.0)]);
      final b = m([for (var i = 1000; i < 1010; i++) t(i, 37.5, 127.0)]);
      final d = diffMarkers(a, b, clearThreshold: 100);
      expect(d.clearAll, isTrue);
      expect(d.toAdd.length, 10);
    });
  });
}
