import 'package:droobi/l10n/l10n.dart';
import 'package:droobi/models/destination.dart';
import 'package:droobi/models/lat_lon.dart';
import 'package:droobi/models/navigation_direction.dart';
import 'package:droobi/models/route_result.dart';
import 'package:droobi/screens/destination/destination_search_screen.dart';
import 'package:droobi/screens/home/home_screen.dart';
import 'package:droobi/screens/navigation/live_navigation_screen.dart';
import 'package:droobi/screens/university/university_locations_screen.dart';
import 'package:droobi/services/navigation/navigation_service.dart';
import 'package:droobi/services/search/destination_search_service.dart';
import 'package:droobi/state/belt_connection_notifier.dart';
import 'package:droobi/state/destination_search_notifier.dart';
import 'package:droobi/state/navigation_notifier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ui_test_harness.dart';

/// A navigating snapshot: 184 m left (shown as ≈ 180 m), which at the
/// assumed 0.9 m/s is 204 s, rounded up to 4 minutes.
NavigationSnapshot _snapshot({
  NavigationState state = NavigationState.navigating,
  bool offRoute = false,
}) =>
    NavigationSnapshot(
      state: state,
      accuracyMeters: 6,
      distanceFromRouteMeters: offRoute ? 14 : 2.4,
      heading: 87,
      relativeAngle: 92,
      direction: NavigationDirection.right,
      headingSource: HeadingSource.compass,
      remainingMeters: 184,
      distanceToNextTurnMeters: 23,
      nextTurnAngleDegrees: 88,
      courseOffsetDegrees: 4,
      isOffRoute: offRoute,
      route: const RouteResult(
        polyline: [
          LatLon(latitude: 32.41, longitude: 35.33),
          LatLon(latitude: 32.42, longitude: 35.34),
        ],
        distanceMeters: 200,
        durationSeconds: 160,
        destinationSnapMeters: 1.3,
      ),
    );

const _destination = LatLon(latitude: 32.42, longitude: 35.34);

Widget _screen(
  AppLanguage language, {
  bool campus = true,
  String? name = 'Faculty of Engineering',
  NavigationSnapshot? snapshot,
  double textScale = 1.0,
}) =>
    localizedApp(
      language: language,
      textScale: textScale,
      overrides: navigationOverrides(snapshot ?? _snapshot()),
      home: LiveNavigationScreen(
        destination: _destination,
        campusNavigation: campus,
        destinationName: name,
      ),
    );

Future<void> _start(WidgetTester tester) async {
  await tester.pump(); // post-frame start()
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

class _OneResultSearch implements DestinationSearchService {
  @override
  Future<List<Destination>> searchDestinations(String query,
          {String? city}) async =>
      const [
        Destination(
          name: 'Al-Amal Pharmacy',
          latitude: 32.46,
          longitude: 35.30,
        ),
      ];
}

/// App fakes plus the navigation fakes, without overriding the belt
/// service twice.
List<Override> _flowOverrides() => [
      ...appOverrides(),
      navigationServiceProvider
          .overrideWithValue(FakeNavigationService(_snapshot())),
      beltNavigationBridgeProvider.overrideWithValue(FakeBeltBridge()),
      destinationSearchServiceProvider.overrideWithValue(_OneResultSearch()),
      ...safetyReadyOverrides(),
    ];

void main() {
  setUpAll(loadAppFonts);

  for (final language in AppLanguage.values) {
    final ar = language == AppLanguage.arabic;
    final distance = ar ? '≈ 180 م' : '≈ 180 m';
    final time = ar ? '≈ 4 دقائق' : '≈ 4 min';
    final directionText = ar ? 'يمينًا' : 'RIGHT';

    for (final campus in [true, false]) {
      final origin = campus ? 'Uni' : 'Home';
      for (final entry in phoneSizes.entries) {
        testWidgets(
            '$origin navigation · ${entry.key} · ${language.code}: '
            'trip info, guidance, no overflow', (tester) async {
          usePhoneSize(tester, entry.value);
          await tester.pumpWidget(_screen(language, campus: campus));
          await _start(tester);
          expect(tester.takeException(), isNull);

          // Trip card: destination, approximate distance, walking time.
          expect(find.text('Faculty of Engineering'), findsOneWidget);
          expect(find.text(distance), findsOneWidget);
          expect(find.text(time), findsOneWidget);
          expect(find.text(ar ? 'المسافة المتبقية' : 'Distance left'),
              findsOneWidget);
          expect(find.text(ar ? 'وقت المشي' : 'Walking time'),
              findsOneWidget);

          // The testing-route label is gone in both languages.
          expect(find.textContaining('TEST ROUTING'), findsNothing);
          expect(find.textContaining('TESTING ROUTE'), findsNothing);
          expect(find.textContaining('OSRM'), findsNothing);

          // The action button stays pinned on screen.
          expect(find.byType(ElevatedButton), findsOneWidget);

          // Direction arrow and instruction (scrolled into view on the
          // smallest phones).
          await tester.scrollUntilVisible(
            find.text(directionText),
            100,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.byIcon(Icons.arrow_forward), findsOneWidget);
          expect(find.text(directionText), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('long name at 1.3x text, smallest phone · ${language.code}',
        (tester) async {
      usePhoneSize(tester, const Size(320, 568));
      await tester.pumpWidget(_screen(
        language,
        name: ar
            ? 'كلية العلوم الطبية المساعدة – المبنى A – المدخل الرئيسي الشرقي'
            : 'Allied Medical Sciences – AMS-A – Main East Entrance Building',
        textScale: 1.3,
        snapshot: _snapshot(offRoute: true),
      ));
      await _start(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('off-route warning · ${language.code}', (tester) async {
      usePhoneSize(tester, const Size(384, 832));
      await tester.pumpWidget(_screen(language, snapshot: _snapshot(offRoute: true)));
      await _start(tester);
      expect(
        find.text(ar
            ? 'أنت خارج المسار بمسافة 14 م'
            : 'You are off the route by 14 m'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('arrived state · ${language.code}', (tester) async {
      usePhoneSize(tester, const Size(360, 640));
      await tester.pumpWidget(_screen(
        language,
        snapshot: _snapshot(state: NavigationState.arrived),
      ));
      await _start(tester);
      expect(find.text(ar ? 'لقد وصلت' : 'You have arrived'), findsWidgets);
      expect(find.text(ar ? 'تم' : 'Done'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no name falls back to a generic label · ${language.code}',
        (tester) async {
      usePhoneSize(tester, const Size(384, 832));
      await tester.pumpWidget(_screen(language, name: null));
      await _start(tester);
      expect(find.text(ar ? 'الوجهة المحددة' : 'Selected destination'),
          findsOneWidget);
    });

    testWidgets('started from the Uni screen · ${language.code}',
        (tester) async {
      usePhoneSize(tester, const Size(412, 2000));
      await tester.pumpWidget(localizedApp(
        language: language,
        overrides: _flowOverrides(),
        home: const UniversityLocationsScreen(),
      ));
      await _settle(tester);

      final card = ar ? 'كلية الهندسة' : 'Faculty of Engineering';
      await tester.tap(find.text(card));
      await _settle(tester);

      final screen = tester.widget<LiveNavigationScreen>(
        find.byType(LiveNavigationScreen),
      );
      expect(screen.campusNavigation, isTrue);
      expect(screen.destinationName, card);
      expect(find.text(card), findsOneWidget);
      expect(find.text(distance), findsOneWidget);
      expect(find.text(time), findsOneWidget);
      expect(find.text(directionText), findsOneWidget);
      expect(find.textContaining('TEST ROUTING'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('started from Home → Search · ${language.code}',
        (tester) async {
      SharedPreferences.setMockInitialValues(
          {'droobi_welcome_completed_v1': true});
      usePhoneSize(tester, const Size(412, 915));
      await tester.pumpWidget(localizedApp(
        language: language,
        overrides: _flowOverrides(),
        home: const HomeScreen(),
      ));
      await _settle(tester);

      await tester.tap(find.text(ar ? 'ابحث عن وجهة...' : 'Search destination...'));
      await _settle(tester);
      expect(find.byType(DestinationSearchScreen), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'pharmacy');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await _settle(tester);
      await tester.tap(find.text('Al-Amal Pharmacy'));
      await _settle(tester);

      final screen = tester.widget<LiveNavigationScreen>(
        find.byType(LiveNavigationScreen),
      );
      expect(screen.campusNavigation, isFalse);
      expect(screen.destinationName, 'Al-Amal Pharmacy');
      expect(find.text('Al-Amal Pharmacy'), findsOneWidget);
      expect(find.text(distance), findsOneWidget);
      expect(find.text(time), findsOneWidget);
      expect(find.text(directionText), findsOneWidget);
      expect(find.textContaining('TEST ROUTING'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
