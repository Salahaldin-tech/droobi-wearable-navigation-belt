import 'package:droobi/l10n/l10n.dart';
import 'package:droobi/screens/navigation/safety/safety_alert_dialog.dart';
import 'package:droobi/screens/navigation/safety/safety_checklist_panel.dart';
import 'package:droobi/services/safety/navigation_safety_controller.dart';
import 'package:droobi/services/safety/safety_requirement.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_test_harness.dart';

NavigationSafetyState _state(
  Map<SafetyRequirement, RequirementStatus> problems, {
  bool beltSkipped = false,
  SafetyRequirement? pausedBy,
}) =>
    NavigationSafetyState(
      checked: true,
      beltSkipped: beltSkipped,
      pausedBy: pausedBy,
      statuses: {
        for (final r in SafetyRequirement.values)
          r: problems[r] ?? RequirementStatus.ok,
      },
    );

class _Calls {
  final resolved = <SafetyRequirement>[];
  int skips = 0;
  int rechecks = 0;
  int starts = 0;
}

Widget _panel(
  AppLanguage language,
  NavigationSafetyState state,
  _Calls calls, {
  double textScale = 1.0,
}) =>
    localizedApp(
      language: language,
      textScale: textScale,
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: SafetyChecklistPanel(
            safety: state,
            onResolve: calls.resolved.add,
            onSkipBelt: () => calls.skips++,
            onRecheck: () => calls.rechecks++,
            onStart: () => calls.starts++,
          ),
        ),
      ),
    );

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.tap(find.text(label));
  await tester.pump();
}

void main() {
  setUpAll(loadAppFonts);

  group('English', () {
    testWidgets('offers only the next fix and calls it', (tester) async {
      usePhoneSize(tester, phoneSizes.values.last);
      final calls = _Calls();
      await tester.pumpWidget(_panel(
        AppLanguage.english,
        _state({
          SafetyRequirement.locationService: RequirementStatus.actionNeeded,
          SafetyRequirement.belt: RequirementStatus.actionNeeded,
        }),
        calls,
      ));

      expect(find.text('Before you start'), findsOneWidget);
      expect(find.text('Turn on location'), findsOneWidget);
      expect(find.text('Connect belt'), findsNothing,
          reason: 'one step at a time');
      expect(find.text('Continue without the belt'), findsNothing,
          reason: 'location comes first');
      expect(find.text('Start navigation'), findsNothing);

      await _tap(tester, 'Turn on location');
      await _tap(tester, 'Check again');
      expect(calls.resolved, [SafetyRequirement.locationService]);
      expect(calls.rechecks, 1);
    });

    testWidgets('a missing belt can be connected or skipped', (tester) async {
      usePhoneSize(tester, phoneSizes.values.last);
      final calls = _Calls();
      await tester.pumpWidget(_panel(
        AppLanguage.english,
        _state({SafetyRequirement.belt: RequirementStatus.actionNeeded}),
        calls,
      ));

      await _tap(tester, 'Connect belt');
      await _tap(tester, 'Continue without the belt');
      expect(calls.resolved, [SafetyRequirement.belt]);
      expect(calls.skips, 1);
      expect(
        find.text('Guidance will be on screen only, without vibration.'),
        findsOneWidget,
      );
    });

    testWidgets('a blocked permission sends the user to app settings',
        (tester) async {
      final calls = _Calls();
      await tester.pumpWidget(_panel(
        AppLanguage.english,
        _state({
          SafetyRequirement.locationPermission: RequirementStatus.blocked,
        }),
        calls,
      ));
      expect(find.text('Open app settings'), findsOneWidget);
      expect(find.textContaining('Blocked.'), findsOneWidget);
    });

    testWidgets('a connecting belt shows progress and no button',
        (tester) async {
      final calls = _Calls();
      await tester.pumpWidget(_panel(
        AppLanguage.english,
        _state({SafetyRequirement.belt: RequirementStatus.inProgress}),
        calls,
      ));
      expect(find.text('Connecting…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Connect belt'), findsNothing);
    });

    testWidgets('ready: Start navigation; paused and ready: Resume',
        (tester) async {
      final calls = _Calls();
      await tester.pumpWidget(_panel(AppLanguage.english, _state({}), calls));
      expect(find.text('Ready to go'), findsOneWidget);
      await _tap(tester, 'Start navigation');
      expect(calls.starts, 1);

      await tester.pumpWidget(_panel(
        AppLanguage.english,
        _state({}, pausedBy: SafetyRequirement.belt),
        calls,
      ));
      expect(find.text('Navigation paused'), findsOneWidget);
      expect(find.text('Resume navigation'), findsOneWidget);
    });

    testWidgets('a skipped belt is shown as not used', (tester) async {
      final calls = _Calls();
      await tester.pumpWidget(_panel(
        AppLanguage.english,
        _state({SafetyRequirement.belt: RequirementStatus.actionNeeded},
            beltSkipped: true),
        calls,
      ));
      expect(find.text('Not used on this trip'), findsNWidgets(3));
      expect(find.text('Start navigation'), findsOneWidget);
    });

    testWidgets('each row is read as one "title: status" item',
        (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_panel(
        AppLanguage.english,
        _state({SafetyRequirement.bluetooth: RequirementStatus.actionNeeded}),
        _Calls(),
      ));
      expect(find.bySemanticsLabel('Bluetooth: Bluetooth is turned off.'),
          findsOneWidget);
      expect(find.bySemanticsLabel('Location (GPS): On'), findsOneWidget);
      handle.dispose();
    });
  });

  group('Arabic', () {
    testWidgets('right-to-left with Arabic wording', (tester) async {
      final calls = _Calls();
      await tester.pumpWidget(_panel(
        AppLanguage.arabic,
        _state({SafetyRequirement.belt: RequirementStatus.actionNeeded}),
        calls,
      ));
      expect(
        Directionality.of(tester.element(find.byType(SafetyChecklistPanel))),
        TextDirection.rtl,
      );
      expect(find.text('قبل أن تبدأ'), findsOneWidget);
      expect(find.text('توصيل الحزام'), findsOneWidget);
      expect(find.text('المتابعة بدون الحزام'), findsOneWidget);
      await _tap(tester, 'توصيل الحزام');
      expect(calls.resolved, [SafetyRequirement.belt]);
    });
  });

  group('fits every phone size', () {
    for (final language in AppLanguage.values) {
      for (final entry in phoneSizes.entries) {
        testWidgets('${language.code} · ${entry.key} · large text',
            (tester) async {
          usePhoneSize(tester, entry.value);
          await expectNoFlutterErrors(() async {
            await tester.pumpWidget(_panel(
              language,
              _state({
                SafetyRequirement.bluetoothPermission:
                    RequirementStatus.blocked,
                SafetyRequirement.belt: RequirementStatus.actionNeeded,
              }),
              _Calls(),
              textScale: 1.3,
            ));
            await tester.pump();
          });
        });
      }
    }
  });

  group('pause dialog', () {
    /// Opens the dialog; the returned getter reads its result once closed.
    Future<bool? Function()> open(
      WidgetTester tester,
      AppLanguage language,
      SafetyRequirement requirement,
      RequirementStatus status,
    ) async {
      bool? result;
      await tester.pumpWidget(localizedApp(
        language: language,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => result = await showSafetyAlertDialog(
                  context,
                  requirement: requirement,
                  status: status,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return () => result;
    }

    testWidgets('explains the pause and returns true for the fix',
        (tester) async {
      final result = await open(tester, AppLanguage.english,
          SafetyRequirement.locationService, RequirementStatus.actionNeeded);

      expect(find.text('Location was turned off'), findsOneWidget);
      expect(find.textContaining('Stop walking'), findsOneWidget);

      // Tapping outside does not dismiss it.
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.text('Location was turned off'), findsOneWidget);

      await tester.tap(find.text('Turn on location'));
      await tester.pumpAndSettle();
      expect(result(), isTrue);
    });

    testWidgets('"Not now" returns false', (tester) async {
      final result = await open(tester, AppLanguage.english,
          SafetyRequirement.bluetooth, RequirementStatus.actionNeeded);
      expect(find.text('Bluetooth was turned off'), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(find.text('Bluetooth was turned off'), findsNothing);
      expect(result(), isFalse);
    });

    testWidgets('while the belt reconnects there is only OK', (tester) async {
      final result = await open(tester, AppLanguage.arabic,
          SafetyRequirement.belt, RequirementStatus.inProgress);
      expect(find.text('انقطع اتصال الحزام'), findsOneWidget);
      expect(find.text('ليس الآن'), findsNothing);
      await tester.tap(find.text('حسنًا'));
      await tester.pumpAndSettle();
      expect(result(), isFalse);
    });
  });
}
