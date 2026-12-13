import 'dart:async';

import 'package:droobi/l10n/l10n.dart';
import 'package:droobi/screens/auth/sign_in_screen.dart';
import 'package:droobi/services/firebase/auth_service.dart';
import 'package:droobi/state/auth_state_notifier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_test_harness.dart';

/// Records reset requests; can fail or wait on demand.
class _ResetAuth implements AuthService {
  _ResetAuth({this.failure});

  final AuthFailure? failure;
  Completer<void>? gate;
  final requests = <(String, String?)>[];
  int signIns = 0;

  @override
  Future<void> sendPasswordResetEmail({
    required String email,
    String? languageCode,
  }) async {
    requests.add((email, languageCode));
    if (gate != null) await gate!.future;
    final f = failure;
    if (f != null) throw f;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _pumpSignIn(
  WidgetTester tester,
  _ResetAuth auth, {
  AppLanguage language = AppLanguage.english,
}) async {
  usePhoneSize(tester, const Size(384, 832));
  await tester.pumpWidget(localizedApp(
    language: language,
    overrides: [
      ...appOverrides(),
      authServiceProvider.overrideWithValue(auth),
    ],
    home: const SignInScreen(),
  ));
  await _settle(tester);
  // No layout errors (the Arabic header used to overflow on narrow phones).
  expect(tester.takeException(), isNull);
}

Finder _dialogField() => find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );

void main() {
  for (final language in AppLanguage.values) {
    for (final entry in phoneSizes.entries) {
      for (final scale in [1.0, 1.3]) {
        testWidgets('sign-in header fits · ${entry.key} · ${scale}x · '
            '${language.code}', (tester) async {
          usePhoneSize(tester, entry.value);
          await tester.pumpWidget(localizedApp(
            language: language,
            textScale: scale,
            overrides: appOverrides(),
            home: const SignInScreen(),
          ));
          await _settle(tester);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  for (final language in AppLanguage.values) {
    final ar = language == AppLanguage.arabic;

    testWidgets('request a reset email, then return to sign in · '
        '${language.code}', (tester) async {
      final auth = _ResetAuth();
      await _pumpSignIn(tester, auth, language: language);

      // The email typed on the sign-in form is carried into the dialog.
      await tester.enterText(find.byType(TextField).first, ' student@example.com ');
      await tester.enterText(find.byType(TextField).at(1), 'old-password');
      await tester.tap(find.text(ar ? 'نسيت كلمة المرور؟' : 'Forgot password?'));
      await _settle(tester);

      expect(find.text(ar ? 'إعادة تعيين كلمة المرور' : 'Reset your password'),
          findsOneWidget);
      expect(tester.widget<TextField>(_dialogField()).controller!.text,
          'student@example.com');

      await tester.tap(
          find.text(ar ? 'إرسال رابط إعادة التعيين' : 'Send reset link'));
      await _settle(tester);

      expect(auth.requests, [('student@example.com', ar ? 'ar' : 'en')]);
      expect(find.text(ar ? 'تحقق من بريدك الإلكتروني' : 'Check your email'),
          findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining('student@example.com'),
        ),
        findsOneWidget,
      );

      await tester.tap(
          find.text(ar ? 'العودة إلى تسجيل الدخول' : 'Back to sign in'));
      await _settle(tester);

      expect(find.byType(AlertDialog), findsNothing);
      final fields = tester.widgetList<TextField>(find.byType(TextField)).toList();
      expect(fields[0].controller!.text, 'student@example.com');
      // The old password is cleared so the new one can be typed.
      expect(fields[1].controller!.text, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('empty and invalid emails are caught before sending · '
        '${language.code}', (tester) async {
      final auth = _ResetAuth();
      await _pumpSignIn(tester, auth, language: language);
      await tester.tap(find.text(ar ? 'نسيت كلمة المرور؟' : 'Forgot password?'));
      await _settle(tester);

      final send = find.text(ar ? 'إرسال رابط إعادة التعيين' : 'Send reset link');
      await tester.tap(send);
      await _settle(tester);
      expect(
        find.text(ar
            ? 'يرجى إدخال بريدك الإلكتروني.'
            : 'Please enter your email address.'),
        findsOneWidget,
      );

      await tester.enterText(_dialogField(), 'not-an-email');
      await tester.tap(send);
      await _settle(tester);
      expect(
        find.text(ar
            ? 'يبدو أن البريد الإلكتروني غير صالح. يرجى التحقق منه والمحاولة مرة أخرى.'
            : "That email address doesn't look valid. Please check and try again."),
        findsOneWidget,
      );
      expect(auth.requests, isEmpty);
    });
  }

  testWidgets('Firebase errors are shown and the user can try again',
      (tester) async {
    final auth = _ResetAuth(
      failure: const AuthFailure(
        AuthErrorType.networkError,
        'Network error. Please check your connection and try again.',
      ),
    );
    await _pumpSignIn(tester, auth);
    await tester.tap(find.text('Forgot password?'));
    await _settle(tester);
    await tester.enterText(_dialogField(), 'student@example.com');
    await tester.tap(find.text('Send reset link'));
    await _settle(tester);

    expect(
      find.text('Network error. Please check your connection and try again.'),
      findsOneWidget,
    );
    // Still on the form, with the email kept, ready to retry.
    expect(find.text('Reset your password'), findsOneWidget);
    expect(find.text('Send reset link'), findsOneWidget);
  });

  testWidgets('sending shows progress and cannot be sent twice',
      (tester) async {
    final auth = _ResetAuth()..gate = Completer<void>();
    await _pumpSignIn(tester, auth);
    await tester.tap(find.text('Forgot password?'));
    await _settle(tester);
    await tester.enterText(_dialogField(), 'student@example.com');
    await tester.tap(find.text('Send reset link'));
    await tester.pump();

    expect(find.bySemanticsLabel('Sending reset link'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    expect(auth.requests, hasLength(1));

    auth.gate!.complete();
    await _settle(tester);
    expect(find.text('Check your email'), findsOneWidget);
  });

  testWidgets('Cancel closes the dialog without sending', (tester) async {
    final auth = _ResetAuth();
    await _pumpSignIn(tester, auth);
    await tester.tap(find.text('Forgot password?'));
    await _settle(tester);
    await tester.tap(find.text('Cancel'));
    await _settle(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(auth.requests, isEmpty);
  });

  testWidgets('dialog meets accessibility guidelines', (tester) async {
    final handle = tester.ensureSemantics();
    await _pumpSignIn(tester, _ResetAuth());
    await tester.tap(find.text('Forgot password?'));
    await _settle(tester);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    handle.dispose();
  });
}
