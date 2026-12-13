import 'dart:async';

import 'package:droobi/core/enums/belt_connection_state.dart';
import 'package:droobi/l10n/l10n.dart';
import 'package:droobi/models/lat_lon.dart';
import 'package:droobi/models/navigation_direction.dart';
import 'package:droobi/models/route_result.dart';
import 'package:droobi/screens/navigation/live_navigation_screen.dart';
import 'package:droobi/services/accessibility/feedback_service.dart';
import 'package:droobi/services/navigation/navigation_service.dart';
import 'package:droobi/services/safety/device_readiness_service.dart';
import 'package:droobi/services/safety/navigation_safety_controller.dart';
import 'package:droobi/state/belt_connection_notifier.dart';
import 'package:droobi/state/navigation_notifier.dart';
import 'package:droobi/state/navigation_safety_notifier.dart';
import 'package:droobi/state/voice_command_notifier.dart'
    show feedbackServiceProvider;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../services/safety/safety_fakes.dart';
import 'ui_test_harness.dart';

const _navigating = NavigationSnapshot(
  state: NavigationState.navigating,
  accuracyMeters: 5,
  distanceFromRouteMeters: 1,
  heading: 0,
  relativeAngle: 0,
  direction: NavigationDirection.forward,
  remainingMeters: 150,
  route: RouteResult(
    polyline: [
      LatLon(latitude: 32.41, longitude: 35.33),
      LatLon(latitude: 32.42, longitude: 35.34),
    ],
    distanceMeters: 150,
    durationSeconds: 120,
  ),
);

/// A navigation update showing [direction] (null: still calculating).
NavigationSnapshot _towards(
  NavigationDirection? direction, {
  NavigationState state = NavigationState.navigating,
}) =>
    NavigationSnapshot(
      state: state,
      accuracyMeters: 5,
      distanceFromRouteMeters: 1,
      heading: 0,
      relativeAngle: 0,
      direction: direction,
      remainingMeters: 150,
      route: _navigating.route,
    );

/// Records starts and stops; emits what the real service would.
class _CountingNavigation implements NavigationService {
  final _out = StreamController<NavigationSnapshot>.broadcast();
  int starts = 0;
  int stops = 0;

  /// The first [failures] starts fail like an unreachable route server.
  int failures = 0;

  void emit(NavigationSnapshot snapshot) => _out.add(snapshot);

  @override
  Stream<NavigationSnapshot> get snapshots => _out.stream;

  @override
  Future<void> start({
    required LatLon destination,
    List<LatLon>? destinationCandidates,
    bool campusNavigation = false,
  }) async {
    starts++;
    if (starts <= failures) {
      const message = 'The routing server did not respond in time. '
          'Please try again.';
      _out.add(const NavigationSnapshot(
        state: NavigationState.routeUnavailable,
        errorMessage: message,
      ));
      throw const NavigationFailure(message);
    }
    _out.add(_navigating);
  }

  @override
  Future<void> stop() async {
    stops++;
    _out.add(const NavigationSnapshot(state: NavigationState.stopped));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Rig {
  _Rig({
    FakeDeviceReadiness? readiness,
    BeltConnectionState belt = BeltConnectionState.connected,
  })  : readiness = readiness ?? FakeDeviceReadiness(),
        belt = FakeSafetyBelt(belt);

  final FakeDeviceReadiness readiness;
  final FakeSafetyBelt belt;
  final navigation = _CountingNavigation();
  final alerter = RecordingSafetyAlerter();
  final speech = RecordingFeedbackService();

  Widget app(AppLanguage language) => localizedApp(
        language: language,
        overrides: [
          navigationServiceProvider.overrideWithValue(navigation),
          beltConnectionServiceProvider.overrideWithValue(FakeBeltService()),
          beltNavigationBridgeProvider.overrideWithValue(FakeBeltBridge()),
          navigationSafetyProvider.overrideWith(
            (ref) =>
                NavigationSafetyController(readiness: readiness, belt: belt),
          ),
          safetyAlerterProvider.overrideWithValue(alerter),
          feedbackServiceProvider.overrideWithValue(speech),
        ],
        home: const LiveNavigationScreen(
          destination: LatLon(latitude: 32.42, longitude: 35.34),
          campusNavigation: true,
          destinationName: 'Faculty of Engineering',
        ),
      );

  List<String> get urgentAlerts => [
        for (final (message, urgent) in alerter.alerts)
          if (urgent) message
      ];

  List<String> get gentleAlerts => [
        for (final (message, urgent) in alerter.alerts)
          if (!urgent) message
      ];
}

Future<void> _open(WidgetTester tester, _Rig rig,
    [AppLanguage language = AppLanguage.english]) async {
  usePhoneSize(tester, phoneSizes['large 412x915']!);
  await tester.pumpWidget(rig.app(language));
  await tester.pump(); // post-frame safety check
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.pump();
  await tester.tap(find.text(label));
  await _settle(tester);
}

/// Taps [label] in the pause dialog (the checklist behind it may show the
/// same fix button).
Future<void> _tapInDialog(WidgetTester tester, String label) async {
  await tester.tap(find.descendant(
    of: find.byType(AlertDialog),
    matching: find.text(label),
  ));
  await _settle(tester);
}

void main() {
  setUpAll(loadAppFonts);

  testWidgets('a ready phone starts navigating at once', (tester) async {
    final rig = _Rig();
    await _open(tester, rig);
    expect(rig.navigation.starts, 1);
    expect(find.text('FORWARD'), findsOneWidget);
    expect(find.text('Before you start'), findsNothing);
    expect(rig.alerter.alerts, isEmpty);
  });

  testWidgets('location off: nothing starts until it is fixed', (tester) async {
    final rig = _Rig(readiness: FakeDeviceReadiness(locationOn: false));
    await _open(tester, rig);

    expect(rig.navigation.starts, 0);
    expect(find.text('Before you start'), findsOneWidget);
    expect(find.text('Safety check'), findsOneWidget);
    expect(rig.gentleAlerts.single, contains('Location is turned off.'));

    await _tap(tester, 'Turn on location');
    expect(rig.readiness.calls, ['openLocationSettings']);

    rig.readiness.switchLocation(true);
    await _settle(tester);
    expect(find.text('Ready to go'), findsOneWidget);
    expect(rig.navigation.starts, 0, reason: 'starting is the user\'s choice');

    await _tap(tester, 'Start navigation');
    expect(rig.navigation.starts, 1);
    expect(find.text('FORWARD'), findsOneWidget);
  });

  testWidgets('no belt: the user may continue with on-screen guidance',
      (tester) async {
    final rig = _Rig(belt: BeltConnectionState.disconnected);
    await _open(tester, rig);
    expect(find.text('Connect belt'), findsOneWidget);

    await _tap(tester, 'Continue without the belt');
    await _tap(tester, 'Start navigation');
    expect(rig.navigation.starts, 1);
  });

  testWidgets('connecting the belt from the checklist', (tester) async {
    final rig = _Rig(belt: BeltConnectionState.disconnected);
    await _open(tester, rig);
    await _tap(tester, 'Connect belt');
    expect(rig.belt.scanRequests, 1);
    expect(find.text('Ready to go'), findsOneWidget);
  });

  testWidgets('a hazard pauses navigation, alerts, and resumes when fixed',
      (tester) async {
    final rig = _Rig();
    await _open(tester, rig);
    expect(rig.navigation.starts, 1);

    rig.readiness.switchLocation(false);
    await _settle(tester);

    expect(rig.navigation.stops, 1, reason: 'guidance stops at once');
    expect(rig.urgentAlerts.single, startsWith('Location was turned off.'));
    expect(find.text('Location was turned off'), findsWidgets);

    await _tapInDialog(tester, 'Not now');
    expect(find.text('Navigation paused'), findsOneWidget);
    expect(find.text('Paused'), findsOneWidget);
    expect(find.text('FORWARD'), findsNothing);

    rig.readiness.switchLocation(true);
    await _settle(tester);
    expect(rig.gentleAlerts,
        contains('Everything is ready again. Tap Resume navigation.'));

    await _tap(tester, 'Resume navigation');
    expect(rig.navigation.starts, 2);
    expect(find.text('FORWARD'), findsOneWidget);
    expect(find.text('Navigation paused'), findsNothing);
  });

  testWidgets('the pause dialog\'s fix opens the right setting',
      (tester) async {
    final rig = _Rig();
    await _open(tester, rig);
    rig.readiness.switchLocation(false);
    await _settle(tester);

    await _tapInDialog(tester, 'Turn on location');
    expect(rig.readiness.calls, ['openLocationSettings']);
  });

  testWidgets('losing the belt pauses navigation', (tester) async {
    final rig = _Rig();
    await _open(tester, rig);
    rig.belt.emit(BeltConnectionState.reconnecting);
    await _settle(tester);

    expect(rig.navigation.stops, 1);
    expect(find.text('The belt disconnected'), findsWidgets);
    await _tapInDialog(tester, 'OK');
    expect(find.text('Connecting…'), findsOneWidget);
  });

  testWidgets('returning from settings re-checks permissions', (tester) async {
    final rig = _Rig();
    await _open(tester, rig);
    rig.readiness.location = PermissionState.denied;

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _settle(tester);

    expect(find.text('Location permission was removed'), findsWidgets);
    expect(rig.navigation.stops, 1);
  });

  testWidgets('lost GPS signal warns without pausing', (tester) async {
    final rig = _Rig();
    await _open(tester, rig);
    rig.navigation.emit(const NavigationSnapshot(
      state: NavigationState.gpsUnavailable,
      errorMessage: 'GPS stream error: test',
    ));
    await _settle(tester);

    expect(rig.gentleAlerts.single, startsWith('GPS signal lost.'));
    expect(rig.navigation.stops, 0);
    expect(find.text('Navigation paused'), findsNothing);
  });

  testWidgets('Try again after a failed start keeps safety monitoring on',
      (tester) async {
    final rig = _Rig();
    rig.navigation.failures = 1;
    await _open(tester, rig);
    expect(find.text('Try again'), findsOneWidget);

    await _tap(tester, 'Try again');
    expect(rig.navigation.starts, 2);
    expect(find.text('FORWARD'), findsOneWidget);

    rig.readiness.switchLocation(false);
    await _settle(tester);
    expect(rig.navigation.stops, 1);
    expect(find.text('Location was turned off'), findsWidgets);
  });

  testWidgets('no alarm after arrival', (tester) async {
    final rig = _Rig();
    await _open(tester, rig);
    rig.navigation
        .emit(const NavigationSnapshot(state: NavigationState.arrived));
    await _settle(tester);
    rig.belt.emit(BeltConnectionState.disconnected);
    await _settle(tester);

    expect(rig.urgentAlerts, isEmpty);
    expect(find.text('You have arrived'), findsWidgets);
  });

  testWidgets('Arabic: pause dialog and checklist are right-to-left',
      (tester) async {
    final rig = _Rig();
    await _open(tester, rig, AppLanguage.arabic);
    rig.readiness.switchBluetooth(false);
    await _settle(tester);

    expect(find.text('تم إيقاف البلوتوث'), findsWidgets);
    expect(rig.urgentAlerts.single, startsWith('تم إيقاف البلوتوث'));
    await _tapInDialog(tester, 'تشغيل البلوتوث');
    expect(rig.readiness.calls, ['requestBluetoothOn']);
    expect(find.text('استئناف الملاحة'), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.text('استئناف الملاحة'))),
      TextDirection.rtl,
    );
  });

  group('without the belt the phone speaks the directions', () {
    Future<_Rig> startWithoutBelt(WidgetTester tester,
        [AppLanguage language = AppLanguage.english]) async {
      final rig = _Rig(belt: BeltConnectionState.disconnected);
      await _open(tester, rig, language);
      await _tap(
        tester,
        language == AppLanguage.english
            ? 'Continue without the belt'
            : 'المتابعة بدون الحزام',
      );
      await _tap(
        tester,
        language == AppLanguage.english ? 'Start navigation' : 'ابدأ الملاحة',
      );
      expect(rig.navigation.starts, 1);
      return rig;
    }

    Future<void> show(
        WidgetTester tester, _Rig rig, NavigationSnapshot s) async {
      rig.navigation.emit(s);
      await tester.pump(); // deliver the update
      await tester.pump(); // draw it
    }

    testWidgets('the initial direction is spoken twice', (tester) async {
      final rig = await startWithoutBelt(tester);
      expect(find.text('FORWARD'), findsOneWidget);
      expect(
          rig.speech.spoken, [('forward. forward.', AnnouncementPriority.low)]);
    });

    testWidgets('each new direction is spoken twice', (tester) async {
      final rig = await startWithoutBelt(tester);
      await show(tester, rig, _towards(NavigationDirection.left));
      await show(tester, rig, _towards(NavigationDirection.forwardRight));
      expect(find.text('FORWARD RIGHT'), findsOneWidget);
      expect(rig.speech.messages, [
        'forward. forward.',
        'left. left.',
        'forward right. forward right.',
      ]);
    });

    testWidgets('GPS updates with the same direction stay silent',
        (tester) async {
      final rig = await startWithoutBelt(tester);
      for (var i = 0; i < 15; i++) {
        await show(tester, rig, _towards(NavigationDirection.forward));
      }
      expect(rig.speech.messages, ['forward. forward.']);
    });

    testWidgets('the same direction after a gap is not repeated',
        (tester) async {
      final rig = await startWithoutBelt(tester);
      await show(tester, rig, _towards(NavigationDirection.left));
      // Signal lost, then still calculating, then the same direction.
      await show(
          tester, rig, _towards(null, state: NavigationState.gpsUnavailable));
      await show(tester, rig, _towards(null));
      await show(tester, rig, _towards(NavigationDirection.left));
      expect(rig.speech.messages, ['forward. forward.', 'left. left.']);
    });

    testWidgets('slow speech never holds back navigation updates',
        (tester) async {
      final rig = _Rig(belt: BeltConnectionState.disconnected);
      rig.speech.holdSpeech = true; // the engine never finishes speaking
      await _open(tester, rig);
      await _tap(tester, 'Continue without the belt');
      await _tap(tester, 'Start navigation');

      await show(tester, rig, _towards(NavigationDirection.left));
      expect(find.text('LEFT'), findsOneWidget);
      await show(tester, rig, _towards(NavigationDirection.right));
      expect(find.text('RIGHT'), findsOneWidget);
      expect(rig.speech.messages,
          ['forward. forward.', 'left. left.', 'right. right.']);

      // The trip still finishes normally while speech is pending.
      await show(
          tester,
          rig,
          const NavigationSnapshot(
            state: NavigationState.arrived,
            remainingMeters: 0,
          ));
      expect(find.text('You have arrived'), findsWidgets);
      rig.speech.finishSpeech();
    });

    testWidgets('safety alerts keep priority; resuming announces again',
        (tester) async {
      final rig = await startWithoutBelt(tester);
      rig.readiness.switchLocation(false);
      await _settle(tester);

      // The pause alert goes out as urgent (high priority); directions are
      // only ever spoken at low priority, so they cannot talk over it.
      expect(rig.urgentAlerts.length, 1);
      expect(rig.navigation.stops, 1);
      expect(rig.speech.spoken.map((s) => s.$2).toSet(),
          {AnnouncementPriority.low});
      expect(rig.speech.messages, ['forward. forward.']);

      await _tapInDialog(tester, 'Not now');
      rig.readiness.switchLocation(true);
      await _settle(tester);
      await _tap(tester, 'Resume navigation');
      expect(rig.navigation.starts, 2);
      expect(rig.speech.messages, ['forward. forward.', 'forward. forward.']);
    });

    testWidgets('once the belt connects, directions are no longer spoken',
        (tester) async {
      final rig = await startWithoutBelt(tester);
      rig.belt.emit(BeltConnectionState.connected);
      await _settle(tester);
      await show(tester, rig, _towards(NavigationDirection.left));
      expect(rig.speech.messages, ['forward. forward.']);
    });

    testWidgets('Arabic: the direction is spoken in Arabic', (tester) async {
      final rig = await startWithoutBelt(tester, AppLanguage.arabic);
      await show(tester, rig, _towards(NavigationDirection.left));
      expect(
          rig.speech.messages, ['إلى الأمام. إلى الأمام.', 'يسارًا. يسارًا.']);
    });
  });

  testWidgets('with the belt, directions are not spoken', (tester) async {
    final rig = _Rig();
    await _open(tester, rig);
    expect(rig.navigation.starts, 1);
    rig.navigation.emit(_towards(NavigationDirection.left));
    await tester.pump();
    await tester.pump();
    rig.navigation.emit(_towards(NavigationDirection.right));
    await tester.pump();
    await tester.pump();
    expect(find.text('RIGHT'), findsOneWidget);
    expect(rig.speech.spoken, isEmpty);
  });

  testWidgets('TalkBack reads the current direction as one item',
      (tester) async {
    final semantics = tester.ensureSemantics();
    final rig = _Rig();
    await _open(tester, rig);
    expect(find.bySemanticsLabel('Next direction: forward'), findsOneWidget);

    rig.navigation.emit(_towards(NavigationDirection.backLeft));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.bySemanticsLabel('Next direction: back left'), findsOneWidget);
    expect(find.bySemanticsLabel('Next direction: forward'), findsNothing);
    semantics.dispose();
  });

  testWidgets('TalkBack reads the direction in Arabic', (tester) async {
    final semantics = tester.ensureSemantics();
    await _open(tester, _Rig(), AppLanguage.arabic);
    expect(find.bySemanticsLabel('الاتجاه التالي: إلى الأمام'), findsOneWidget);
    semantics.dispose();
  });
}
