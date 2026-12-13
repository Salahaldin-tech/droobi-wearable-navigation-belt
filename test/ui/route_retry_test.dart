import 'dart:async';

import 'package:droobi/l10n/l10n.dart';
import 'package:droobi/models/lat_lon.dart';
import 'package:droobi/models/navigation_direction.dart';
import 'package:droobi/models/route_result.dart';
import 'package:droobi/screens/navigation/live_navigation_screen.dart';
import 'package:droobi/services/navigation/navigation_service.dart';
import 'package:droobi/services/routing/osrm_routing_service.dart';
import 'package:droobi/state/belt_connection_notifier.dart';
import 'package:droobi/state/navigation_notifier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_test_harness.dart';

const _destination = LatLon(latitude: 32.42, longitude: 35.34);

const _navigating = NavigationSnapshot(
  state: NavigationState.navigating,
  accuracyMeters: 6,
  distanceFromRouteMeters: 1,
  heading: 0,
  relativeAngle: 0,
  direction: NavigationDirection.forward,
  remainingMeters: 120,
  route: RouteResult(
    polyline: [
      LatLon(latitude: 32.41, longitude: 35.33),
      LatLon(latitude: 32.42, longitude: 35.34),
    ],
    distanceMeters: 120,
    durationSeconds: 90,
  ),
);

/// Fails the first [failures] starts the way the real service does (a
/// routeUnavailable snapshot, then a thrown error), then navigates.
class _FlakyNavigationService extends FakeNavigationService {
  _FlakyNavigationService({this.failures = 1}) : super(_navigating);

  final int failures;
  final _out = StreamController<NavigationSnapshot>.broadcast();
  int starts = 0;

  @override
  Stream<NavigationSnapshot> get snapshots => _out.stream;

  @override
  Future<void> start({
    required destination,
    destinationCandidates,
    bool campusNavigation = false,
  }) async {
    starts++;
    _out.add(const NavigationSnapshot(state: NavigationState.starting));
    if (starts <= failures) {
      const message = OsrmRoutingService.timeoutMessage;
      _out.add(const NavigationSnapshot(
        state: NavigationState.routeUnavailable,
        errorMessage: message,
      ));
      throw const NavigationFailure(message);
    }
    _out.add(_navigating);
  }
}

Widget _screen(AppLanguage language, _FlakyNavigationService service) =>
    localizedApp(
      language: language,
      overrides: [
        navigationServiceProvider.overrideWithValue(service),
        beltConnectionServiceProvider.overrideWithValue(FakeBeltService()),
        beltNavigationBridgeProvider.overrideWithValue(FakeBeltBridge()),
        ...safetyReadyOverrides(),
      ],
      home: const LiveNavigationScreen(
        destination: _destination,
        campusNavigation: true,
        destinationName: 'Faculty of Engineering',
      ),
    );

Future<void> _pump(WidgetTester tester) async {
  await tester.pump(); // post-frame start()
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _tap(WidgetTester tester, String label) async {
  // Small phones may need a scroll to reach the button, as a user would.
  await tester.ensureVisible(find.text(label));
  await tester.pump();
  await tester.tap(find.text(label));
  await _pump(tester);
}

void main() {
  setUpAll(loadAppFonts);

  for (final (language, tryAgain, timeout) in [
    (
      AppLanguage.english,
      'Try again',
      OsrmRoutingService.timeoutMessage,
    ),
    (
      AppLanguage.arabic,
      'حاول مرة أخرى',
      ServiceMessages.arabic(OsrmRoutingService.timeoutMessage)!,
    ),
  ]) {
    for (final entry in phoneSizes.entries) {
      testWidgets(
          'route failure offers Try again · ${language.code} · ${entry.key}',
          (tester) async {
        usePhoneSize(tester, entry.value);
        final service = _FlakyNavigationService();
        await tester.pumpWidget(_screen(language, service));
        await _pump(tester);

        expect(service.starts, 1);
        expect(find.text(timeout), findsOneWidget);
        expect(find.text(tryAgain), findsOneWidget);
        expect(tester.takeException(), isNull);

        await _tap(tester, tryAgain);

        expect(service.starts, 2);
        expect(find.text(timeout), findsNothing);
        expect(find.text(tryAgain), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('a retry that fails again shows the button again',
      (tester) async {
    usePhoneSize(tester, phoneSizes.values.last);
    final service = _FlakyNavigationService(failures: 2);
    await tester.pumpWidget(_screen(AppLanguage.english, service));
    await _pump(tester);

    await _tap(tester, 'Try again');

    expect(service.starts, 2);
    expect(find.text(OsrmRoutingService.timeoutMessage), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('no Try again button while navigating', (tester) async {
    usePhoneSize(tester, phoneSizes.values.last);
    final service = _FlakyNavigationService(failures: 0);
    await tester.pumpWidget(_screen(AppLanguage.english, service));
    await _pump(tester);

    expect(find.text('Try again'), findsNothing);
  });
}
