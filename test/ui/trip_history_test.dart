import 'dart:async';

import 'package:droobi/l10n/l10n.dart';
import 'package:droobi/models/completed_trip.dart';
import 'package:droobi/models/destination.dart';
import 'package:droobi/models/lat_lon.dart';
import 'package:droobi/models/navigation_direction.dart';
import 'package:droobi/screens/history/history_screen.dart';
import 'package:droobi/screens/home/home_screen.dart';
import 'package:droobi/screens/navigation/live_navigation_screen.dart';
import 'package:droobi/screens/university/university_locations_screen.dart';
import 'package:droobi/services/firebase/auth_service.dart';
import 'package:droobi/services/history/trip_history_store.dart';
import 'package:droobi/services/navigation/navigation_service.dart';
import 'package:droobi/services/search/destination_search_service.dart';
import 'package:droobi/state/auth_state_notifier.dart';
import 'package:droobi/state/belt_connection_notifier.dart';
import 'package:droobi/state/destination_search_notifier.dart';
import 'package:droobi/state/navigation_notifier.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ui_test_harness.dart';

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

/// Navigation service whose snapshots the test emits step by step.
class _ScriptedNavigation implements NavigationService {
  final _controller = StreamController<NavigationSnapshot>.broadcast();
  int starts = 0;
  int stops = 0;
  bool? lastCampus;

  void emit(NavigationState state) => _controller.add(NavigationSnapshot(
        state: state,
        direction: NavigationDirection.forward,
        remainingMeters: state == NavigationState.arrived ? 0 : 120,
        accuracyMeters: 5,
      ));

  @override
  Stream<NavigationSnapshot> get snapshots => _controller.stream;

  @override
  Future<void> start({
    required destination,
    destinationCandidates,
    bool campusNavigation = false,
  }) async {
    starts++;
    lastCampus = campusNavigation;
  }

  @override
  Future<void> stop() async => stops++;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeAuth implements AuthService {
  int signOuts = 0;

  @override
  Future<void> signOut() async => signOuts++;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _OneResultSearch implements DestinationSearchService {
  @override
  Future<List<Destination>> searchDestinations(String query,
          {String? city}) async =>
      const [
        Destination(name: 'Al-Amal Pharmacy', latitude: 32.46, longitude: 35.3),
      ];
}

List<Override> _overrides(
  _ScriptedNavigation nav, {
  _FakeAuth? auth,
}) =>
    [
      ...appOverrides(),
      navigationServiceProvider.overrideWithValue(nav),
      beltNavigationBridgeProvider.overrideWithValue(FakeBeltBridge()),
      destinationSearchServiceProvider.overrideWithValue(_OneResultSearch()),
      if (auth != null) authServiceProvider.overrideWithValue(auth),
      ...safetyReadyOverrides(),
    ];

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

/// Saved trips for the test user, read straight from device storage.
Future<List<CompletedTrip>> _saved(WidgetTester tester) async {
  late List<CompletedTrip> trips;
  await tester.runAsync(() async {
    trips = await const TripHistoryStore().load(testUser.uid);
  });
  return trips;
}

/// Lets pending SharedPreferences writes finish.
Future<void> _flush(WidgetTester tester) async {
  await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)));
  await tester.pump();
}

Widget _navApp(
  _ScriptedNavigation nav, {
  AppLanguage language = AppLanguage.english,
  bool campus = false,
  String name = 'Faculty of Engineering',
}) =>
    localizedApp(
      language: language,
      overrides: _overrides(nav),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => LiveNavigationScreen(
                    destination: const LatLon(latitude: 32.4, longitude: 35.3),
                    campusNavigation: campus,
                    destinationName: name,
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('open'));
  await tester.pump(); // push
  await tester.pump(); // post-frame start()
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(loadAppFonts);
  setUp(() => SharedPreferences.setMockInitialValues(
      {'droobi_welcome_completed_v1': true}));

  // -------------------------------------------------------------------------
  // Only completed trips are saved
  // -------------------------------------------------------------------------

  group('Saving trips', () {
    testWidgets('started, navigated and arrived → saved once', (tester) async {
      final nav = _ScriptedNavigation();
      await tester.pumpWidget(_navApp(nav, campus: true));
      await _open(tester);

      nav.emit(NavigationState.starting);
      nav.emit(NavigationState.navigating);
      await tester.pump();
      nav.emit(NavigationState.arrived);
      await tester.pump();
      // A repeated arrival for the same session must not duplicate it.
      nav.emit(NavigationState.arrived);
      await tester.pump();
      await _flush(tester);

      final trips = await _saved(tester);
      expect(trips, hasLength(1));
      expect(trips.single.destinationName, 'Faculty of Engineering');
      expect(trips.single.campus, isTrue);
      expect(
        DateTime.now().difference(trips.single.completedAt).inMinutes,
        lessThan(1),
      );
    });

    testWidgets('stopped before arrival → not saved', (tester) async {
      final nav = _ScriptedNavigation();
      await tester.pumpWidget(_navApp(nav));
      await _open(tester);
      nav.emit(NavigationState.navigating);
      await tester.pump();

      await tester.tap(find.byType(ElevatedButton)); // Stop navigation
      await _settle(tester);
      await _flush(tester);

      expect(nav.stops, greaterThan(0));
      expect(await _saved(tester), isEmpty);
    });

    testWidgets('left with Back before arrival → not saved', (tester) async {
      final nav = _ScriptedNavigation();
      await tester.pumpWidget(_navApp(nav));
      await _open(tester);
      nav.emit(NavigationState.navigating);
      await tester.pump();

      await tester.pageBack();
      await _settle(tester);
      await _flush(tester);

      expect(find.byType(LiveNavigationScreen), findsNothing);
      expect(await _saved(tester), isEmpty);
    });

    testWidgets('interrupted (route / GPS failure) → not saved',
        (tester) async {
      final nav = _ScriptedNavigation();
      await tester.pumpWidget(_navApp(nav));
      await _open(tester);
      nav.emit(NavigationState.navigating);
      nav.emit(NavigationState.gpsUnavailable);
      nav.emit(NavigationState.routeUnavailable);
      nav.emit(NavigationState.stopped);
      await tester.pump();
      await _flush(tester);
      expect(await _saved(tester), isEmpty);
    });

    testWidgets('only selected/started (never navigating) → not saved',
        (tester) async {
      final nav = _ScriptedNavigation();
      await tester.pumpWidget(_navApp(nav));
      await _open(tester);
      nav.emit(NavigationState.starting);
      await tester.pump();
      // An arrival the session never navigated towards is ignored.
      nav.emit(NavigationState.arrived);
      await tester.pump();
      await _flush(tester);
      expect(nav.starts, 1);
      expect(await _saved(tester), isEmpty);
    });

    testWidgets('two separate completed trips → two entries', (tester) async {
      final nav = _ScriptedNavigation();
      await tester.pumpWidget(_navApp(nav, name: 'Gate 3'));
      for (var i = 0; i < 2; i++) {
        await _open(tester);
        nav.emit(NavigationState.navigating);
        nav.emit(NavigationState.arrived);
        await tester.pump();
        await _flush(tester);
        await tester.tap(find.byType(ElevatedButton)); // Done
        await _settle(tester);
      }
      expect(await _saved(tester), hasLength(2));
    });

    testWidgets('Uni flow: tap a campus card, arrive → saved as campus trip',
        (tester) async {
      final nav = _ScriptedNavigation();
      usePhoneSize(tester, const Size(412, 2000));
      await tester.pumpWidget(localizedApp(
        language: AppLanguage.arabic,
        overrides: _overrides(nav),
        home: const UniversityLocationsScreen(),
      ));
      await _settle(tester);
      await tester.tap(find.text('كلية الهندسة'));
      await _settle(tester);
      expect(nav.lastCampus, isTrue);

      nav.emit(NavigationState.navigating);
      nav.emit(NavigationState.arrived);
      await tester.pump();
      await _flush(tester);

      final trips = await _saved(tester);
      expect(trips.single.destinationName, 'كلية الهندسة');
      expect(trips.single.campus, isTrue);
    });

    testWidgets('Home flow: Home → Search → result, arrive → saved',
        (tester) async {
      final nav = _ScriptedNavigation();
      usePhoneSize(tester, const Size(412, 915));
      await tester.pumpWidget(localizedApp(
        language: AppLanguage.english,
        overrides: _overrides(nav),
        home: const HomeScreen(),
      ));
      await _settle(tester);
      await tester.tap(find.text('Search destination...'));
      await _settle(tester);
      await tester.enterText(find.byType(TextField), 'pharmacy');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await _settle(tester);
      await tester.tap(find.text('Al-Amal Pharmacy'));
      await _settle(tester);
      expect(nav.lastCampus, isFalse);

      nav.emit(NavigationState.navigating);
      nav.emit(NavigationState.arrived);
      await tester.pump();
      await _flush(tester);

      final trips = await _saved(tester);
      expect(trips.single.destinationName, 'Al-Amal Pharmacy');
      expect(trips.single.campus, isFalse);
    });
  });

  // -------------------------------------------------------------------------
  // History screen
  // -------------------------------------------------------------------------

  group('History screen', () {
    for (final language in AppLanguage.values) {
      final ar = language == AppLanguage.arabic;

      testWidgets('empty state · ${language.code}', (tester) async {
        usePhoneSize(tester, const Size(360, 640));
        await tester.pumpWidget(localizedApp(
          language: language,
          overrides: appOverrides(),
          home: const HistoryScreen(),
        ));
        await _settle(tester);
        expect(
          find.text(ar ? 'لا توجد رحلات مكتملة بعد' : 'No completed trips yet'),
          findsOneWidget,
        );
        expect(find.text(ar ? 'ابحث عن وجهة' : 'Search for a destination'),
            findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      for (final entry in phoneSizes.entries) {
        testWidgets('trips grouped by day · ${entry.key} · ${language.code}',
            (tester) async {
          final now = DateTime.now();
          final today = DateTime(now.year, now.month, now.day, 0, 30);
          SharedPreferences.setMockInitialValues({});
          await tester.runAsync(() async {
            const store = TripHistoryStore();
            await store.add(
              testUser.uid,
              CompletedTrip(
                id: '1',
                destinationName: 'Faculty of Engineering',
                completedAt: today,
                campus: true,
              ),
            );
            await store.add(
              testUser.uid,
              CompletedTrip(
                id: '2',
                destinationName:
                    'Allied Medical Sciences – AMS-A, main east entrance',
                completedAt: DateTime(now.year, now.month, now.day - 1, 13, 15),
                campus: true,
              ),
            );
            await store.add(
              testUser.uid,
              CompletedTrip(
                id: '3',
                destinationName: 'Al-Amal Pharmacy',
                completedAt: DateTime(2025, 3, 7, 18, 5),
              ),
            );
          });

          usePhoneSize(tester, entry.value);
          await tester.pumpWidget(localizedApp(
            language: language,
            overrides: appOverrides(),
            home: const HistoryScreen(),
          ));
          await _settle(tester);

          expect(find.text(ar ? 'أكملت 3 رحلات.' : 'You have completed 3 trips.'),
              findsOneWidget);
          // The newest trip is the large "Last arrival" ticket.
          expect(find.text(ar ? 'آخر وصول' : 'Last arrival'), findsOneWidget);
          expect(find.text('Faculty of Engineering'), findsOneWidget);
          expect(find.text(ar ? 'اليوم، 12:30 ص' : 'Today, 12:30 AM'),
              findsOneWidget);
          expect(find.text(ar ? 'اذهب مرة أخرى' : 'Go again'), findsOneWidget);
          // Older trips: grouped by day, with the time on the stub.
          expect(find.text(ar ? 'أمس' : 'Yesterday'), findsOneWidget);
          expect(find.text('1:15'), findsOneWidget);
          await tester.scrollUntilVisible(
            find.text('Al-Amal Pharmacy'),
            100,
            scrollable: find.byType(Scrollable).first,
          );
          expect(
            find.text(ar ? 'الجمعة 7 مارس 2025' : 'Friday, 7 March 2025'),
            findsOneWidget,
          );
          expect(find.text('6:05'), findsOneWidget);
          expect(find.text(ar ? 'م' : 'PM'), findsNWidgets(2));
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('1.3x text on the smallest phone · ${language.code}',
          (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.runAsync(() => const TripHistoryStore().add(
              testUser.uid,
              CompletedTrip(
                id: '1',
                destinationName:
                    'Deanship of Admission and Registration, north entrance',
                completedAt: DateTime.now(),
              ),
            ));
        usePhoneSize(tester, const Size(320, 568));
        await tester.pumpWidget(localizedApp(
          language: language,
          textScale: 1.3,
          overrides: appOverrides(),
          home: const HistoryScreen(),
        ));
        await _settle(tester);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a completed trip appears in History after an app restart',
        (tester) async {
      final nav = _ScriptedNavigation();
      await tester.pumpWidget(_navApp(nav, name: 'Cafeteria'));
      await _open(tester);
      nav.emit(NavigationState.navigating);
      nav.emit(NavigationState.arrived);
      await tester.pump();
      await _flush(tester);

      // "Restart": a brand-new app with fresh providers, same device storage.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(localizedApp(
        language: AppLanguage.english,
        overrides: appOverrides(),
        home: const HistoryScreen(),
      ));
      await _settle(tester);
      expect(find.text('Cafeteria'), findsOneWidget);
      expect(find.textContaining('Today, '), findsOneWidget);
    });
  });

  // -------------------------------------------------------------------------
  // Navigating to a past trip again
  // -------------------------------------------------------------------------

  group('Go again', () {
    const engineering = LatLon(latitude: 32.2271, longitude: 35.2214);
    const pharmacy = LatLon(latitude: 32.4601, longitude: 35.3002);

    Future<void> seedTwo(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final now = DateTime.now();
      await tester.runAsync(() async {
        const store = TripHistoryStore();
        await store.add(
          testUser.uid,
          CompletedTrip(
            id: 'eng',
            destinationName: 'Faculty of Engineering',
            completedAt: DateTime(now.year, now.month, now.day, 14, 32),
            campus: true,
            latitude: engineering.latitude,
            longitude: engineering.longitude,
          ),
        );
        await store.add(
          testUser.uid,
          CompletedTrip(
            id: 'pharm',
            destinationName: 'Al-Amal Pharmacy',
            completedAt: DateTime(now.year, now.month, now.day, 9, 10),
            latitude: pharmacy.latitude,
            longitude: pharmacy.longitude,
          ),
        );
      });
    }

    Future<void> pumpHistory(
      WidgetTester tester,
      _ScriptedNavigation nav, {
      AppLanguage language = AppLanguage.english,
    }) async {
      usePhoneSize(tester, const Size(384, 832));
      await tester.pumpWidget(localizedApp(
        language: language,
        overrides: _overrides(nav),
        home: const HistoryScreen(),
      ));
      await _settle(tester);
    }

    LiveNavigationScreen openedScreen(WidgetTester tester) =>
        tester.widget<LiveNavigationScreen>(find.byType(LiveNavigationScreen));

    for (final language in AppLanguage.values) {
      final ar = language == AppLanguage.arabic;

      testWidgets('TalkBack: each ticket is one button that navigates · '
          '${language.code}', (tester) async {
        final handle = tester.ensureSemantics();
        final nav = _ScriptedNavigation();
        await seedTwo(tester);
        await pumpHistory(tester, nav, language: language);

        final latest = find.semantics.byLabel(ar
            ? 'آخر وصول: Faculty of Engineering. الجامعة. '
                'اليوم، الوصول الساعة 2:32 م.'
            : 'Last arrival: Faculty of Engineering. University. '
                'Today, arrived at 2:32 PM.');
        final older = find.semantics.byLabel(ar
            ? 'Al-Amal Pharmacy. وجهة. اليوم، الوصول الساعة 9:10 ص.'
            : 'Al-Amal Pharmacy. Destination. Today, arrived at 9:10 AM.');
        for (final ticket in [latest, older]) {
          expect(ticket, findsOne);
          final node = ticket.evaluate().single;
          final data = node.getSemanticsData();
          expect(data.flagsCollection.isButton, isTrue);
          expect(data.hasAction(SemanticsAction.tap), isTrue);
          // TalkBack: "Double-tap to navigate there again".
          expect(
            node.hintOverrides?.onTapHint,
            ar ? 'الانتقال إليها مرة أخرى' : 'navigate there again',
          );
        }

        // Double-tap (accessibility action) on an older, off-campus trip.
        tester.semantics.tap(older);
        await _settle(tester);
        final screen = openedScreen(tester);
        expect(screen.destination.latitude, pharmacy.latitude);
        expect(screen.destination.longitude, pharmacy.longitude);
        expect(screen.destinationName, 'Al-Amal Pharmacy');
        expect(screen.campusNavigation, isFalse);
        expect(nav.starts, 1);
        expect(nav.lastCampus, isFalse);
        handle.dispose();
      });
    }

    testWidgets('finger tap on the Last arrival ticket uses campus navigation',
        (tester) async {
      final nav = _ScriptedNavigation();
      await seedTwo(tester);
      await pumpHistory(tester, nav);

      await tester.tap(find.text('Go again'));
      await _settle(tester);
      final screen = openedScreen(tester);
      expect(screen.destination.latitude, engineering.latitude);
      expect(screen.destinationName, 'Faculty of Engineering');
      expect(screen.campusNavigation, isTrue);
      expect(nav.lastCampus, isTrue);
    });

    testWidgets('going again and arriving saves a new completed trip',
        (tester) async {
      final nav = _ScriptedNavigation();
      await seedTwo(tester);
      await pumpHistory(tester, nav);

      await tester.tap(find.text('Al-Amal Pharmacy'));
      await _settle(tester);
      nav.emit(NavigationState.navigating);
      nav.emit(NavigationState.arrived);
      await tester.pump();
      await _flush(tester);

      // The seeded trips are at fixed times today, so before 2:32 PM the new
      // trip is not the newest one: find it by name instead of by position.
      final trips = await _saved(tester);
      expect(trips, hasLength(3));
      final pharmacyTrips =
          trips.where((t) => t.destinationName == 'Al-Amal Pharmacy').toList();
      expect(pharmacyTrips, hasLength(2));
      expect(pharmacyTrips.map((t) => t.latitude),
          everyElement(pharmacy.latitude));
    });

    testWidgets('going again and stopping saves nothing new', (tester) async {
      final nav = _ScriptedNavigation();
      await seedTwo(tester);
      await pumpHistory(tester, nav);

      await tester.tap(find.text('Al-Amal Pharmacy'));
      await _settle(tester);
      nav.emit(NavigationState.navigating);
      await tester.pump();
      await tester.pageBack();
      await _settle(tester);
      await _flush(tester);
      expect(await _saved(tester), hasLength(2));
      expect(find.byType(HistoryScreen), findsOneWidget);
    });

    testWidgets('trips saved before coordinates were stored still open',
        (tester) async {
      final nav = _ScriptedNavigation();
      SharedPreferences.setMockInitialValues({
        TripHistoryStore.keyFor(testUser.uid):
            '[{"id":"1733480000000000@32.2271,35.2214","name":"Gate 3",'
                '"completedAt":"${DateTime.now().toUtc().toIso8601String()}",'
                '"campus":true}]',
      });
      await pumpHistory(tester, nav);
      await tester.tap(find.text('Gate 3'));
      await _settle(tester);
      final screen = openedScreen(tester);
      expect(screen.destination.latitude, 32.2271);
      expect(screen.destination.longitude, 35.2214);
      expect(screen.campusNavigation, isTrue);
    });

    testWidgets('a trip without a location explains instead of navigating',
        (tester) async {
      final nav = _ScriptedNavigation();
      SharedPreferences.setMockInitialValues({
        TripHistoryStore.keyFor(testUser.uid):
            '[{"id":"no-location","name":"Gate 3",'
                '"completedAt":"${DateTime.now().toUtc().toIso8601String()}"}]',
      });
      await pumpHistory(tester, nav);
      await tester.tap(find.text('Gate 3'));
      await _settle(tester);
      expect(find.byType(LiveNavigationScreen), findsNothing);
      expect(find.textContaining('no saved location'), findsOneWidget);
      expect(nav.starts, 0);
    });

    testWidgets('History uses Droobi browns only (nothing near-black)',
        (tester) async {
      final nav = _ScriptedNavigation();
      await seedTwo(tester);
      await pumpHistory(tester, nav);

      double lum(Color c) => c.computeLuminance();
      // brown 800 (#4E3E35) is the darkest allowed text color.
      final darkest = lum(const Color(0xFF4E3E35));
      final history = find.byType(HistoryScreen);
      for (final paragraph in tester.renderObjectList<RenderParagraph>(
          find.descendant(of: history, matching: find.byType(RichText)))) {
        paragraph.text.visitChildren((span) {
          final color = span.style?.color;
          if (color != null) {
            expect(lum(color), greaterThanOrEqualTo(darkest - 0.001),
                reason: 'Text "${span.toPlainText()}" uses $color');
          }
          return true;
        });
      }
    });
  });

  // -------------------------------------------------------------------------
  // Deleting history (and screen-reader accessibility)
  // -------------------------------------------------------------------------

  group('Deleting history', () {
    Future<void> seed(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final now = DateTime.now();
      await tester.runAsync(() async {
        const store = TripHistoryStore();
        await store.add(
          testUser.uid,
          CompletedTrip(
            id: 'gate',
            destinationName: 'Gate 3',
            completedAt: DateTime(now.year, now.month, now.day, 14, 32),
            campus: true,
          ),
        );
        await store.add(
          testUser.uid,
          CompletedTrip(
            id: 'cafe',
            destinationName: 'Cafeteria',
            completedAt: DateTime(now.year, now.month, now.day, 9, 10),
            campus: true,
          ),
        );
      });
    }

    Future<void> pumpHistory(
      WidgetTester tester,
      AppLanguage language, {
      Size size = const Size(384, 832),
    }) async {
      usePhoneSize(tester, size);
      await tester.pumpWidget(localizedApp(
        language: language,
        overrides: appOverrides(),
        home: const HistoryScreen(),
      ));
      await _settle(tester);
    }

    for (final language in AppLanguage.values) {
      final ar = language == AppLanguage.arabic;
      final deleteAll = ar ? 'حذف كل الرحلات' : 'Delete all trips';
      final gateDelete = ar
          ? 'حذف الرحلة: Gate 3، ${'اليوم'}، 2:32 م'
          : 'Delete trip: Gate 3, Today, 2:32 PM';

      testWidgets('delete one trip: labeled button, confirm, cancel · '
          '${language.code}', (tester) async {
        final handle = tester.ensureSemantics();
        await seed(tester);
        await pumpHistory(tester, language);

        // Each trip has its own screen-reader button with a full label and
        // a double-tap action, exactly what TalkBack focuses and activates.
        final button = find.semantics.byLabel(gateDelete);
        expect(button, findsOne);
        final node = button.evaluate().single;
        expect(node.flagsCollection.isButton, isTrue);
        expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);

        // Cancel keeps the trip.
        tester.semantics.tap(button);
        await _settle(tester);
        expect(find.text(ar ? 'حذف هذه الرحلة؟' : 'Delete this trip?'),
            findsOneWidget);
        await tester.tap(find.text(ar ? 'إلغاء' : 'Cancel'));
        await _settle(tester);
        expect(find.text('Gate 3'), findsOneWidget);
        expect(await _saved(tester), hasLength(2));

        // Delete removes only that trip, and the result is announced.
        tester.semantics.tap(find.semantics.byLabel(gateDelete));
        await _settle(tester);
        await tester.tap(find.text(ar ? 'حذف' : 'Delete'));
        await _settle(tester);
        await _flush(tester);
        expect(find.text('Gate 3'), findsNothing);
        expect(find.text('Cafeteria'), findsOneWidget);
        expect(find.text(ar ? 'تم حذف الرحلة' : 'Trip deleted'),
            findsOneWidget);
        expect((await _saved(tester)).single.id, 'cafe');
        handle.dispose();
      });

      testWidgets('delete all trips: at the top, confirm → empty · '
          '${language.code}', (tester) async {
        final handle = tester.ensureSemantics();
        await seed(tester);
        // Smallest phone: the button must be visible without scrolling.
        await pumpHistory(tester, language, size: const Size(320, 568));

        final button = find.semantics.byLabel(deleteAll);
        expect(button, findsOne);
        // Reached before any trip (top of the screen, above the first day).
        expect(
          tester.getTopLeft(find.text(deleteAll)).dy,
          lessThan(tester.getTopLeft(find.text(ar ? 'اليوم' : 'Today')).dy),
        );
        expect(tester.getBottomLeft(find.text(deleteAll)).dy, lessThan(568));

        tester.semantics.tap(button);
        await _settle(tester);
        expect(find.text(ar ? 'حذف كل الرحلات؟' : 'Delete all trips?'),
            findsOneWidget);
        await tester.tap(find.text(ar ? 'حذف الكل' : 'Delete all'));
        await _settle(tester);
        await _flush(tester);

        expect(find.text(ar ? 'لا توجد رحلات مكتملة بعد' : 'No completed trips yet'),
            findsOneWidget);
        expect(find.text(ar ? 'تم حذف كل الرحلات' : 'All trips deleted'),
            findsOneWidget);
        expect(await _saved(tester), isEmpty);
        handle.dispose();
      });

      testWidgets('finger tap on the trash icon also works · ${language.code}',
          (tester) async {
        await seed(tester);
        await pumpHistory(tester, language);
        await tester.tap(find.byTooltip(ar ? 'حذف الرحلة' : 'Delete trip').first);
        await _settle(tester);
        await tester.tap(find.text(ar ? 'حذف' : 'Delete'));
        await _settle(tester);
        await _flush(tester);
        expect(await _saved(tester), hasLength(1));
      });

      testWidgets('meets accessibility guidelines · ${language.code}',
          (tester) async {
        final handle = tester.ensureSemantics();
        await seed(tester);
        await pumpHistory(tester, language);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));

        // The confirmation dialog too.
        await tester.tap(find.text(deleteAll));
        await _settle(tester);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      });
    }
  });

  // -------------------------------------------------------------------------
  // Side panel
  // -------------------------------------------------------------------------

  group('Side panel', () {
    for (final language in AppLanguage.values) {
      final ar = language == AppLanguage.arabic;

      testWidgets('order, History link and Log out · ${language.code}',
          (tester) async {
        final auth = _FakeAuth();
        usePhoneSize(tester, const Size(384, 832));
        await tester.pumpWidget(localizedApp(
          language: language,
          overrides: _overrides(_ScriptedNavigation(), auth: auth),
          home: const HomeScreen(),
        ));
        await _settle(tester);

        await tester.tap(find.bySemanticsLabel(ar ? 'فتح القائمة' : 'Open menu').first);
        await _settle(tester);

        final labels = ar
            ? ['الرئيسية', 'المفضلة', 'الجامعة', 'سجل الرحلات', 'الإعدادات',
                'من نحن', 'تسجيل الخروج']
            : ['Home', 'Favorites', 'University', 'History', 'Settings',
                'About Us', 'Log out'];
        // The menu is the newest route, so its texts come last in the tree.
        double y(String t) => tester.getTopLeft(find.text(t).last).dy;
        for (var i = 0; i < labels.length - 1; i++) {
          expect(y(labels[i]) < y(labels[i + 1]), isTrue,
              reason: '${labels[i]} above ${labels[i + 1]}');
        }
        // Log out sits at the very bottom of the panel.
        expect(y(labels.last), greaterThan(832 - 120));
        expect(tester.takeException(), isNull);

        // History opens the History screen.
        await tester.tap(find.text(ar ? 'سجل الرحلات' : 'History').last);
        await _settle(tester);
        expect(find.byType(HistoryScreen), findsOneWidget);
        // pageBack() only knows the English "Back" tooltip.
        await tester.tap(find.byType(BackButton));
        await _settle(tester);

        // Log out uses the existing sign-out.
        await tester.tap(find.bySemanticsLabel(ar ? 'فتح القائمة' : 'Open menu').first);
        await _settle(tester);
        await tester.tap(find.text(ar ? 'تسجيل الخروج' : 'Log out').last);
        await _settle(tester);
        expect(auth.signOuts, 1);
      });
    }
  });
}

