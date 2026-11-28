import 'package:droobi/core/navigation/walking_estimate.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('assumed walking speed is 0.9 m/s (blind white-cane pedestrian)', () {
    expect(blindPedestrianWalkingSpeedMps, 0.9);
  });

  group('estimatedWalkingMinutes', () {
    test('unknown distance gives no estimate', () {
      expect(estimatedWalkingMinutes(null), isNull);
      expect(estimatedWalkingMinutes(double.nan), isNull);
    });

    test('no distance left is 0 minutes', () {
      expect(estimatedWalkingMinutes(0), 0);
      expect(estimatedWalkingMinutes(-3), 0);
    });

    test('distance / 0.9 m/s, rounded up to whole minutes', () {
      // 54 m = 60 s exactly.
      expect(estimatedWalkingMinutes(54), 1);
      expect(estimatedWalkingMinutes(55), 2);
      // Any distance left is at least 1 minute.
      expect(estimatedWalkingMinutes(5), 1);
      // 184 m = 204.4 s = 3.4 min -> 4.
      expect(estimatedWalkingMinutes(184), 4);
      // 500 m = 555.6 s = 9.26 min -> 10.
      expect(estimatedWalkingMinutes(500), 10);
      // 1 km = 1111.1 s = 18.5 min -> 19.
      expect(estimatedWalkingMinutes(1000), 19);
    });
  });

  group('approximateDistanceMeters', () {
    test('unknown and zero', () {
      expect(approximateDistanceMeters(null), isNull);
      expect(approximateDistanceMeters(0), 0);
    });

    test('nearest 5 m below 100 m, never shown as 0 while walking', () {
      expect(approximateDistanceMeters(2), 5);
      expect(approximateDistanceMeters(43), 45);
      expect(approximateDistanceMeters(97.4), 95);
    });

    test('nearest 10 m below 1 km, nearest 100 m above', () {
      expect(approximateDistanceMeters(184), 180);
      expect(approximateDistanceMeters(186), 190);
      expect(approximateDistanceMeters(1240), 1200);
    });
  });
}
