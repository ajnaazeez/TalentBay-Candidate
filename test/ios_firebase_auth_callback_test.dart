import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:talentbay_candidate/core/router/router.dart';

void main() {
  group('isExternalFirebaseAuthCallbackUri', () {
    test('detects app-1-* firebaseauth/link URL from TestFlight screenshot', () {
      final uri = Uri.parse(
        'app-1-615421954739-ios-c7ef87513c6ff6a1627ec6://firebaseauth/link'
        '?deep_link_id=https%3A%2F%2Ftalent-bay-d0b92.firebaseapp.com'
        '%2F__%2Fauth%2Fcallback%3FauthType%3DverifyApp%26recaptchaToken%3Dabc',
      );
      expect(isExternalFirebaseAuthCallbackUri(uri), isTrue);
    });

    test('detects candidate iOS encoded app ID firebaseauth/link URL', () {
      final uri = Uri.parse(
        'app-1-615421954739-ios-47f7993c182200b3627ec6://firebaseauth/link'
        '?deep_link_id=https%3A%2F%2Ftalent-bay-d0b92.firebaseapp.com%2F__%2Fauth%2Fcallback',
      );
      expect(isExternalFirebaseAuthCallbackUri(uri), isTrue);
    });

    test('detects reversed client ID and Firebase auth handler URLs', () {
      expect(
        isExternalFirebaseAuthCallbackUri(
          Uri.parse(
            'com.googleusercontent.apps.615421954739-2nb304vuibcbtghg1pilrs6r1ot23me9://firebaseauth/link?authType=verifyApp',
          ),
        ),
        isTrue,
      );
      expect(
        isExternalFirebaseAuthCallbackUri(
          Uri.parse('https://talent-bay-d0b92.firebaseapp.com/__/auth/callback?recaptchaToken=xyz'),
        ),
        isTrue,
      );
      expect(
        isExternalFirebaseAuthCallbackUri(
          Uri.parse('/link?deep_link_id=https%3A%2F%2Ftalent-bay-d0b92.firebaseapp.com'),
        ),
        isTrue,
      );
    });

    test('does not match normal app routes', () {
      for (final path in const [
        '/home',
        '/login',
        '/register',
        '/terms-and-conditions',
        '/otp-verification',
        '/profile',
        '/profile/edit-basic',
        '/settings',
        '/job/abc123',
        '/mentorship',
        '/mentorship/chat/chat_1',
      ]) {
        expect(
          isExternalFirebaseAuthCallbackUri(Uri.parse(path)),
          isFalse,
          reason: '$path should remain a normal GoRouter route',
        );
      }
    });
  });

  group('GoRouter external Firebase Auth callback protection', () {
    testWidgets(
      'redirects Firebase Auth callback URI back to last valid route even when navigation hold is active',
      (tester) async {
        String? lastValidLocation;
        var hold = false;
        final router = GoRouter(
          initialLocation: '/profile/edit-basic',
          redirect: (context, state) {
            if (isExternalFirebaseAuthCallbackUri(state.uri)) {
              return lastValidLocation ?? '/home';
            }
            if (state.uri.scheme.isEmpty && state.uri.path.isNotEmpty) {
              lastValidLocation = state.uri.toString();
            }
            if (hold) {
              return null;
            }
            return null;
          },
          routes: [
            GoRoute(
              path: '/home',
              builder: (_, _) => const Scaffold(body: Text('HOME_SCREEN')),
            ),
            GoRoute(
              path: '/profile/edit-basic',
              builder: (_, _) => const Scaffold(body: Text('EDIT_BASIC_SCREEN')),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.pumpAndSettle();
        expect(find.text('EDIT_BASIC_SCREEN'), findsOneWidget);

        hold = true;
        await router.routeInformationProvider.didPushRouteInformation(
          RouteInformation(
            uri: Uri.parse(
              'app-1-615421954739-ios-c7ef87513c6ff6a1627ec6://firebaseauth/link'
              '?deep_link_id=https%3A%2F%2Ftalent-bay-d0b92.firebaseapp.com'
              '%2F__%2Fauth%2Fcallback%3FauthType%3DverifyApp%26recaptchaToken%3Dtok123',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Page Not Found'), findsNothing);
        expect(find.text('EDIT_BASIC_SCREEN'), findsOneWidget);
      },
    );
  });

  group('iOS native callback configuration checks', () {
    test('Info.plist includes Candidate iOS URL scheme and AppDelegate handles Auth URLs', () {
      final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(
        infoPlist,
        contains('app-1-615421954739-ios-47f7993c182200b3627ec6'),
      );
      expect(
        infoPlist,
        contains('com.googleusercontent.apps.615421954739-2nb304vuibcbtghg1pilrs6r1ot23me9'),
      );
      expect(
        infoPlist,
        contains('com.googleusercontent.apps.615421954739-8edclet0b52bcuitlghhjptd8uqt49sr'),
      );

      final appDelegate = File('ios/Runner/AppDelegate.swift').readAsStringSync();
      expect(appDelegate, contains('import FirebaseCore'));
      expect(appDelegate, contains('import FirebaseAuth'));
      expect(appDelegate, contains('Auth.auth().canHandle(url)'));
      expect(appDelegate, contains('FirebaseApp.app() != nil'));
    });
  });
}
