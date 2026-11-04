import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talentbay_candidate/core/utils/firebase_error_handler.dart';
import 'package:talentbay_candidate/features/auth/views/register_screen.dart';

void main() {
  group('Recruiter vs Candidate Duplicate Feedback Tests', () {
    const expectedEmailError =
        'This email is already linked to a Recruiter account. Please use a different email address to register as a Candidate.';
    const expectedPhoneError =
        'This phone number is already linked to a Recruiter account. Please use a different phone number to register as a Candidate.';

    test('Exact constants match requirements character-for-character', () {
      expect(FirebaseErrorHandler.recruiterEmailErrorMessage, expectedEmailError);
      expect(FirebaseErrorHandler.recruiterPhoneErrorMessage, expectedPhoneError);
    });

    test('FirebaseErrorHandler maps recruiter email error from FirebaseAuthException', () {
      final authException = FirebaseAuthException(
        code: 'wrong-role',
        message: 'This email is already linked to a Recruiter account. Please use a different email address to register as a Candidate.',
      );
      expect(FirebaseErrorHandler.getMessage(authException), expectedEmailError);
    });

    test('FirebaseErrorHandler maps recruiter email error from FirebaseFunctionsException', () {
      final functionsException = FirebaseFunctionsException(
        code: 'already-exists',
        message: 'This email is already linked to a Recruiter account. Please use a different email address to register as a Candidate.',
      );
      expect(FirebaseErrorHandler.getMessage(functionsException), expectedEmailError);
    });

    test('FirebaseErrorHandler maps recruiter phone error from FirebaseFunctionsException', () {
      final functionsException = FirebaseFunctionsException(
        code: 'already-exists',
        message: 'This phone number is already linked to a Recruiter account. Please use a different phone number to register as a Candidate.',
      );
      expect(FirebaseErrorHandler.getMessage(functionsException), expectedPhoneError);
    });

    test('FirebaseErrorHandler detects recruiter keyword in generic exceptions and formats properly', () {
      final genericEmailEx = Exception('recruiter account already has this email address');
      expect(FirebaseErrorHandler.getMessage(genericEmailEx), expectedEmailError);

      final genericPhoneEx = Exception('recruiter account found with this phone number');
      expect(FirebaseErrorHandler.getMessage(genericPhoneEx), expectedPhoneError);
    });

    test('FirebaseErrorHandler preserves regular errors when not recruiter related', () {
      final wrongPasswordEx = FirebaseAuthException(
        code: 'wrong-password',
      );
      expect(FirebaseErrorHandler.getMessage(wrongPasswordEx), 'Incorrect email or password. Please try again.');

      final invalidEmailEx = FirebaseAuthException(
        code: 'invalid-email',
      );
      expect(FirebaseErrorHandler.getMessage(invalidEmailEx), 'Please enter a valid email address.');
    });

    testWidgets('RegisterScreen renders email and phone fields with large viewport', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: RegisterScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('REGISTER'), findsOneWidget);
      expect(find.text('Email'), findsOneWidget);
      expect(find.text('Mobile Number (Optional)'), findsOneWidget);
      expect(find.text('BECOME A MEMBER'), findsOneWidget);
    });

    testWidgets('Shows validation snackbar when email is invalid', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: RegisterScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('BECOME A MEMBER'));
      await tester.pumpAndSettle();

      expect(find.text('Please enter a valid email address.'), findsOneWidget);
    });
  });
}
