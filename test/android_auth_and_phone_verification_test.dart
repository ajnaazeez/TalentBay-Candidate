import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:talentbay_candidate/core/utils/firebase_error_handler.dart';
import 'package:talentbay_candidate/features/auth/controllers/auth_controller.dart';
import 'package:talentbay_candidate/features/auth/repositories/auth_repository.dart';
import 'package:talentbay_candidate/features/auth/views/otp_verification_screen.dart';
import 'package:talentbay_candidate/firebase_options.dart';

class _FakeUserCredential implements UserCredential {
  @override
  AdditionalUserInfo? get additionalUserInfo => null;

  @override
  AuthCredential? get credential => null;

  @override
  User? get user => null;
}

class _FakeAuthRepository implements AuthRepository {
  bool verifyEmailOtpResult = true;
  Object? signInError;
  Object? signUpError;
  int verifyEmailOtpCalls = 0;
  int signUpCalls = 0;
  int signInCalls = 0;
  int verifyPhoneCalls = 0;
  int updatePhoneCalls = 0;
  String? lastSignedUpEmail;
  String? lastSignedUpPassword;
  String? lastSignedInEmail;
  String? lastSignedInPassword;
  String? lastPhoneNumber;
  int? lastForceResendingToken;
  String? lastSubmittedSmsCode;

  void Function({
    required String phoneNumber,
    required Function(String, int?) codeSent,
    required Function(FirebaseAuthException) verificationFailed,
    required Function(String) codeAutoRetrievalTimeout,
    Function(PhoneAuthCredential)? verificationCompleted,
    int? forceResendingToken,
  })? onVerifyPhoneNumber;

  @override
  Stream<User?> get authStateChanges => const Stream.empty();

  @override
  Future<UserCredential> signInWithEmail(String email, String password) async {
    signInCalls++;
    lastSignedInEmail = email;
    lastSignedInPassword = password;
    if (signInError != null) throw signInError!;
    return _FakeUserCredential();
  }

  @override
  Future<void> signUpWithEmail({
    required String email,
    required String password,
    String? firstName,
    String? lastName,
    String? phoneNumber,
  }) async {
    signUpCalls++;
    lastSignedUpEmail = email;
    lastSignedUpPassword = password;
    if (signUpError != null) throw signUpError!;
  }

  @override
  Future<bool> verifyEmailOtp(String email, String otp) async {
    verifyEmailOtpCalls++;
    return verifyEmailOtpResult;
  }

  @override
  Future<void> sendEmailOtp(String email, {String? phoneNumber}) async {}

  @override
  Future<void> verifyPhoneNumber({
    required String phoneNumber,
    required Function(String, int?) codeSent,
    required Function(FirebaseAuthException) verificationFailed,
    required Function(String) codeAutoRetrievalTimeout,
    Function(PhoneAuthCredential)? verificationCompleted,
    int? forceResendingToken,
  }) async {
    verifyPhoneCalls++;
    lastPhoneNumber = phoneNumber;
    lastForceResendingToken = forceResendingToken;
    if (onVerifyPhoneNumber != null) {
      onVerifyPhoneNumber!(
        phoneNumber: phoneNumber,
        codeSent: codeSent,
        verificationFailed: verificationFailed,
        codeAutoRetrievalTimeout: codeAutoRetrievalTimeout,
        verificationCompleted: verificationCompleted,
        forceResendingToken: forceResendingToken,
      );
    }
  }

  @override
  Future<void> updatePhoneNumber(PhoneAuthCredential credential) async {
    updatePhoneCalls++;
    lastSubmittedSmsCode = credential.smsCode;
  }

  @override
  Future<UserCredential> signInWithPhoneCredential(
    PhoneAuthCredential credential,
  ) async {
    lastSubmittedSmsCode = credential.smsCode;
    return _FakeUserCredential();
  }

  @override
  Future<void> claimVerifiedPhone(String phoneNumber) async {}

  @override
  Future<void> syncPhoneToAccount({
    required String uid,
    required String phoneNumber,
  }) async {}

  @override
  Future<Map<String, dynamic>> loginWithPhoneOtp(String idToken) async => {};

  @override
  Future<void> verifyUserRole(User user) async {}

  @override
  Future<void> sendPasswordResetEmail(String email) async {}

  @override
  Future<UserCredential> signInWithCredential(AuthCredential credential) async =>
      _FakeUserCredential();

  @override
  Future<UserCredential> signInWithPhoneOtp(
    PhoneAuthCredential credential,
  ) async =>
      _FakeUserCredential();

  @override
  Future<void> signOut() async {}

  @override
  Future<void> deleteAccount() async {}
}

void main() {
  group('Android Firebase Configuration Invariants', () {
    test('build.gradle.kts, google-services.json, and DefaultFirebaseOptions match', () {
      final gradle = File('android/app/build.gradle.kts').readAsStringSync();
      expect(gradle, contains('applicationId = "com.waqttix.talentbay.candidate"'));
      expect(gradle, contains('namespace = "com.waqttix.talentbay.candidate"'));

      final googleServicesRaw =
          File('android/app/google-services.json').readAsStringSync();
      final googleServices =
          jsonDecode(googleServicesRaw) as Map<String, dynamic>;
      final projectInfo =
          googleServices['project_info'] as Map<String, dynamic>;
      expect(projectInfo['project_id'], 'talent-bay-d0b92');
      expect(
        projectInfo['project_id'],
        DefaultFirebaseOptions.android.projectId,
      );

      final clients = (googleServices['client'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final candidateClient = clients.firstWhere(
        (c) =>
            ((c['client_info'] as Map<String, dynamic>)['android_client_info']
                as Map<String, dynamic>)['package_name'] ==
            'com.waqttix.talentbay.candidate',
      );
      expect(
        (candidateClient['client_info'] as Map<String, dynamic>)['mobilesdk_app_id'],
        DefaultFirebaseOptions.android.appId,
      );

      final certHashes = (candidateClient['oauth_client'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .where((o) => o['android_info'] != null)
          .map((o) => (o['android_info'] as Map<String, dynamic>)['certificate_hash']
              .toString()
              .toLowerCase())
          .toSet();
      // Active debug keystore SHA-1 and release upload keystore SHA-1
      expect(certHashes, contains('2d1c44e34dd85f52261b9a3cd9e1da8816d5fd3f'));
      expect(certHashes, contains('9ef1876e88728309752a3f75759560b914fb664e'));
    });
  });

  group('Android FirebaseErrorHandler Mappings', () {
    test('maps Android Play Integrity, reCAPTCHA, quota, and credential errors clearly', () {
      expect(
        FirebaseErrorHandler.getMessage(
          FirebaseAuthException(code: 'app-not-authorized'),
        ),
        contains('App verification failed on this device'),
      );
      expect(
        FirebaseErrorHandler.getMessage(
          FirebaseAuthException(code: 'invalid-app-credential'),
        ),
        contains('App verification failed on this device'),
      );
      expect(
        FirebaseErrorHandler.getMessage(
          FirebaseAuthException(code: 'captcha-check-failed'),
        ),
        'Security verification was cancelled or failed. Please try again.',
      );
      expect(
        FirebaseErrorHandler.getMessage(
          FirebaseAuthException(code: 'quota-exceeded'),
        ),
        'SMS verification quota exceeded. Please try again later.',
      );
      expect(
        FirebaseErrorHandler.getMessage(
          FirebaseAuthException(code: 'channel-error'),
        ),
        'Please fill in all required fields and try again.',
      );
      expect(
        FirebaseErrorHandler.getMessage(
          FirebaseAuthException(
            code: 'internal-error',
            message: 'An internal error has occurred.',
          ),
        ),
        'Something went wrong. Please try again.',
      );
      expect(
        FirebaseErrorHandler.getMessage(
          FirebaseAuthException(
            code: 'invalid-credential',
            message: 'The supplied auth credential is incorrect.',
          ),
        ),
        'Incorrect email or password. Please try again.',
      );
    });
  });

  group('AuthController Signup, Login & Phone Retry Tests', () {
    testWidgets('signUpWithEmail creates account and releases navigation hold cleanly', (tester) async {
      final fakeRepo = _FakeAuthRepository();
      late ProviderContainer container;
      late BuildContext capturedContext;

      final router = GoRouter(
        initialLocation: '/otp-verification',
        routes: [
          GoRoute(
            path: '/otp-verification',
            builder: (context, _) => Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                capturedContext = context;
                return const Scaffold(body: Text('OTP_SCREEN'));
              },
            ),
          ),
          GoRoute(
            path: '/home',
            builder: (_, _) => const Scaffold(body: Text('HOME_SCREEN')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(fakeRepo)],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      final ok = await container
          .read(authControllerProvider.notifier)
          .signUpWithEmail(
            capturedContext,
            email: 'newuser@example.com',
            password: 'Password123',
            firstName: 'Asha',
            lastName: 'Rao',
          );
      await tester.pumpAndSettle();

      expect(ok, isTrue);
      expect(fakeRepo.signUpCalls, 1);
      expect(container.read(authNavigationHoldProvider), isFalse);
      expect(find.text('HOME_SCREEN'), findsOneWidget);
    });

    testWidgets('signInWithEmail surfaces wrong-role / invalid-credential and releases hold', (tester) async {
      final fakeRepo = _FakeAuthRepository()
        ..signInError = FirebaseAuthException(
          code: 'wrong-role',
          message:
              'This email is already linked to a Recruiter account. Please use a different email address to register as a Candidate.',
        );
      late WidgetRef capturedRef;
      late BuildContext capturedContext;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(fakeRepo)],
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  capturedRef = ref;
                  capturedContext = context;
                  return const Text('LOGIN_SCREEN');
                },
              ),
            ),
          ),
        ),
      );

      await capturedRef
          .read(authControllerProvider.notifier)
          .signInWithEmail(capturedContext, 'recruiter@example.com', 'Secret123');
      await tester.pump();

      expect(fakeRepo.signInCalls, 1);
      expect(capturedRef.read(authNavigationHoldProvider), isFalse);
      expect(find.text(FirebaseErrorHandler.recruiterEmailErrorMessage), findsOneWidget);
    });

    testWidgets('sendOtp resets loading state on codeAutoRetrievalTimeout so retry works', (tester) async {
      final fakeRepo = _FakeAuthRepository()
        ..onVerifyPhoneNumber = ({
          required String phoneNumber,
          required Function(String, int?) codeSent,
          required Function(FirebaseAuthException) verificationFailed,
          required Function(String) codeAutoRetrievalTimeout,
          Function(PhoneAuthCredential)? verificationCompleted,
          int? forceResendingToken,
        }) {
          codeAutoRetrievalTimeout('vid_timeout');
        };
      late WidgetRef capturedRef;
      late BuildContext capturedContext;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(fakeRepo)],
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  capturedRef = ref;
                  capturedContext = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await capturedRef.read(authControllerProvider.notifier).sendOtp(
            context: capturedContext,
            phoneNumber: '+919876543210',
          );
      expect(fakeRepo.verifyPhoneCalls, 1);
      expect(capturedRef.read(authControllerProvider).isLoading, isFalse);

      await capturedRef.read(authControllerProvider.notifier).sendOtp(
            context: capturedContext,
            phoneNumber: '+919876543210',
          );
      expect(fakeRepo.verifyPhoneCalls, 2);
    });
  });

  group('OtpVerificationScreen Android Flow Regression Tests', () {
    testWidgets('email_register resets _isProcessing so verificationFailed does not lock screen', (tester) async {
      final fakeRepo = _FakeAuthRepository()
        ..onVerifyPhoneNumber = ({
          required String phoneNumber,
          required Function(String, int?) codeSent,
          required Function(FirebaseAuthException) verificationFailed,
          required Function(String) codeAutoRetrievalTimeout,
          Function(PhoneAuthCredential)? verificationCompleted,
          int? forceResendingToken,
        }) {
          verificationFailed(
            FirebaseAuthException(code: 'app-not-authorized'),
          );
        };

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(fakeRepo)],
          child: const MaterialApp(
            home: OtpVerificationScreen(
              verificationId: 'email_otp_new@example.com',
              phoneNumber: 'new@example.com',
              verificationType: 'email_register',
              registrationData: {
                'email': 'new@example.com',
                'password': 'Password123',
                'firstName': 'Asha',
                'lastName': 'Rao',
                'phoneNumber': '+919876543210',
              },
            ),
          ),
        ),
      );
      await tester.pump();

      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(6));
      for (var i = 0; i < 6; i++) {
        await tester.enterText(fields.at(i), '${i + 1}');
      }
      await tester.pumpAndSettle();

      expect(fakeRepo.verifyEmailOtpCalls, 1);
      expect(fakeRepo.verifyPhoneCalls, 1);
      expect(find.textContaining('App verification failed on this device'), findsOneWidget);

      // Re-tapping VERIFY skips re-verifying already-deleted email OTP and retries phone verification
      await tester.tap(find.text('VERIFY'));
      await tester.pumpAndSettle();
      expect(fakeRepo.verifyEmailOtpCalls, 1);
      expect(fakeRepo.verifyPhoneCalls, 2);
    });

    testWidgets('Resend Code updates active verificationId so new OTP replaces expired verificationId', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final fakeRepo = _FakeAuthRepository()
        ..onVerifyPhoneNumber = ({
          required String phoneNumber,
          required Function(String, int?) codeSent,
          required Function(FirebaseAuthException) verificationFailed,
          required Function(String) codeAutoRetrievalTimeout,
          Function(PhoneAuthCredential)? verificationCompleted,
          int? forceResendingToken,
        }) {
          codeSent('new_vid_after_resend', 42);
        };

      late ProviderContainer container;
      final router = GoRouter(
        initialLocation: '/otp-verification',
        routes: [
          GoRoute(
            path: '/otp-verification',
            builder: (_, _) => Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                return const OtpVerificationScreen(
                  verificationId: '',
                  phoneNumber: '+919876543210',
                  verificationType: 'phone_link',
                );
              },
            ),
          ),
          GoRoute(
            path: '/home',
            builder: (_, _) => const Scaffold(body: Text('HOME_SCREEN')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(fakeRepo)],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      // Before resend, empty/expired verificationId is rejected without calling Firebase
      final fields = find.byType(TextField);
      for (var i = 0; i < 6; i++) {
        await tester.enterText(fields.at(i), '9');
      }
      await tester.pump();
      expect(fakeRepo.updatePhoneCalls, 0);

      // Fast-forward 60s countdown timer so Resend Code becomes active (and snackbar auto-dismisses)
      await tester.pump(const Duration(seconds: 61));
      await tester.ensureVisible(find.text('Resend Code'));
      expect(find.text('Resend Code'), findsOneWidget);

      await tester.tap(find.text('Resend Code'));
      await tester.pump();
      expect(fakeRepo.verifyPhoneCalls, 1);

      await tester.ensureVisible(find.text('VERIFY'));
      await tester.tap(find.text('VERIFY'));
      await tester.pumpAndSettle();

      expect(fakeRepo.updatePhoneCalls, 1);
      expect(fakeRepo.lastSubmittedSmsCode, '999999');
      expect(container.read(authControllerProvider).isLoading, isFalse);
      expect(find.text('HOME_SCREEN'), findsOneWidget);
    });
  });
}
