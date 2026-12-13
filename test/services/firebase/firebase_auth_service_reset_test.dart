import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:droobi/services/firebase/auth_service.dart';
import 'package:droobi/services/firebase/firebase_auth_service.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:flutter_test/flutter_test.dart';

/// Records the calls the service makes to Firebase Auth.
class _FakeFirebaseAuth implements fb.FirebaseAuth {
  _FakeFirebaseAuth({this.errorCode});

  final String? errorCode;
  final calls = <String>[];

  @override
  Future<void> setLanguageCode(String? languageCode) async {
    calls.add('lang:$languageCode');
  }

  @override
  Future<void> sendPasswordResetEmail({
    required String email,
    fb.ActionCodeSettings? actionCodeSettings,
  }) async {
    calls.add('reset:$email');
    final code = errorCode;
    if (code != null) throw fb.FirebaseAuthException(code: code);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UnusedFirestore implements FirebaseFirestore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

FirebaseAuthService _service(_FakeFirebaseAuth auth) =>
    FirebaseAuthService(firebaseAuth: auth, firestore: _UnusedFirestore());

void main() {
  test('asks Firebase to send the reset email, in the chosen language',
      () async {
    final auth = _FakeFirebaseAuth();
    await _service(auth)
        .sendPasswordResetEmail(email: 'student@example.com', languageCode: 'ar');
    expect(auth.calls, ['lang:ar', 'reset:student@example.com']);
  });

  test('an unknown address looks the same as a sent email (privacy)', () async {
    final auth = _FakeFirebaseAuth(errorCode: 'user-not-found');
    await expectLater(
      _service(auth).sendPasswordResetEmail(email: 'nobody@example.com'),
      completes,
    );
  });

  final cases = {
    'invalid-email': AuthErrorType.invalidEmail,
    'missing-email': AuthErrorType.invalidEmail,
    'too-many-requests': AuthErrorType.tooManyRequests,
    'network-request-failed': AuthErrorType.networkError,
    'internal-error': AuthErrorType.unknown,
  };
  for (final entry in cases.entries) {
    test('Firebase "${entry.key}" becomes a plain message', () async {
      final auth = _FakeFirebaseAuth(errorCode: entry.key);
      await expectLater(
        _service(auth).sendPasswordResetEmail(email: 'a@example.com'),
        throwsA(isA<AuthFailure>()
            .having((f) => f.type, 'type', entry.value)
            .having((f) => f.message, 'message', isNotEmpty)),
      );
    });
  }
}
