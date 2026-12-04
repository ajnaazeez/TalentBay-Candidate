import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:talentbay_candidate/core/theme/theme_provider.dart';
import 'package:talentbay_candidate/features/auth/models/candidate_model.dart';
import 'package:talentbay_candidate/features/auth/repositories/auth_repository.dart';
import 'package:talentbay_candidate/features/candidate/controllers/candidate_controller.dart';
import 'package:talentbay_candidate/features/settings/views/settings_screen.dart';

class _TestThemeModeNotifier extends Notifier<ThemeMode>
    with Fake
    implements ThemeModeNotifier {
  @override
  ThemeMode build() => ThemeMode.light;
}

class _TestCandidateController extends CandidateController {
  @override
  Stream<CandidateModel?> build() {
    return Stream.value(
      CandidateModel(
        uid: 'cand_del_1',
        email: 'cand@talentbay.test',
        firstName: 'Test',
        lastName: 'User',
        createdAt: DateTime(2026, 11, 1),
        lastUpdated: DateTime(2026, 12, 1),
        isPremium: false,
        subscriptionStatus: 'none',
        hasUsedTrial: false,
      ),
    );
  }
}

class _FakeAuthRepository extends Fake implements AuthRepository {
  final Future<void> Function() onDelete;
  int deleteCalls = 0;

  _FakeAuthRepository(this.onDelete);

  @override
  Future<void> deleteAccount() async {
    deleteCalls++;
    await onDelete();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SettingsScreen Account Deletion & Compliance Link Tests', () {
    test('Account deletion and privacy policy URLs are configured', () {
      expect(
        SettingsScreen.accountDeletionUrl,
        equals('https://www.waqtixllp.com/account-deletion'),
      );
      expect(
        SettingsScreen.privacyPolicyUrl,
        equals('https://www.waqtixllp.com/privacy-and-policy'),
      );
    });

    testWidgets(
      'Tapping Account Deletion Info launches https://www.waqtixllp.com/account-deletion externally without opening an in-app screen',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        PackageInfo.setMockInitialValues(
          appName: 'TalentBay',
          packageName: 'com.waqtix.talentbay_candidate',
          version: '1.0.40',
          buildNumber: '47',
          buildSignature: '',
        );

        final launchedUrls = <String>[];
        finalMessengerHandler(MethodCall call) async {
          if (call.method == 'canLaunch' || call.method == 'canLaunchUrl') {
            return true;
          }
          if (call.method == 'launch' || call.method == 'launchUrl') {
            final args = call.arguments;
            if (args is Map && args['url'] is String) {
              launchedUrls.add(args['url'] as String);
            }
            return true;
          }
          return null;
        }

        const channels = [
          MethodChannel('plugins.flutter.io/url_launcher'),
          MethodChannel('plugins.flutter.io/url_launcher_windows'),
          MethodChannel('plugins.flutter.io/url_launcher_android'),
          MethodChannel('plugins.flutter.io/url_launcher_ios'),
        ];
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        for (final ch in channels) {
          messenger.setMockMethodCallHandler(ch, finalMessengerHandler);
        }
        addTearDown(() {
          for (final ch in channels) {
            messenger.setMockMethodCallHandler(ch, null);
          }
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              themeModeProvider.overrideWith(() => _TestThemeModeNotifier()),
              candidateControllerProvider.overrideWith(
                () => _TestCandidateController(),
              ),
            ],
            child: const MaterialApp(home: SettingsScreen()),
          ),
        );

        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Account Deletion Info'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await Scrollable.ensureVisible(
          tester.element(find.text('Account Deletion Info')),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Account Deletion Info'));
        await tester.pumpAndSettle();

        expect(
          launchedUrls,
          contains('https://www.waqtixllp.com/account-deletion'),
        );
        // Remains on SettingsScreen (no separate in-app info screen pushed)
        expect(find.text('Account Deletion Info'), findsOneWidget);
        expect(find.text('Delete Account'), findsOneWidget);
      },
    );

    testWidgets(
      'SettingsScreen preserves Delete Account and Account Deletion Info while omitting separate Data Deletion Request tile',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        PackageInfo.setMockInitialValues(
          appName: 'TalentBay',
          packageName: 'com.waqtix.talentbay_candidate',
          version: '1.0.40',
          buildNumber: '47',
          buildSignature: '',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              themeModeProvider.overrideWith(() => _TestThemeModeNotifier()),
              candidateControllerProvider.overrideWith(
                () => _TestCandidateController(),
              ),
            ],
            child: const MaterialApp(home: SettingsScreen()),
          ),
        );

        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Delete Account'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await Scrollable.ensureVisible(
          tester.element(find.text('Delete Account')),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        expect(find.text('Delete Account'), findsOneWidget);

        // Tap Delete Account to confirm dialog opens.
        await tester.tap(find.text('Delete Account'));
        await tester.pumpAndSettle();
        expect(find.text('DELETE ACCOUNT'), findsOneWidget);
        expect(find.text('This action cannot be undone!'), findsOneWidget);
        await tester.tap(find.text('CANCEL'));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Account Deletion Info'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Privacy Policy'), findsOneWidget);
        expect(find.text('Account Deletion Info'), findsOneWidget);
        expect(find.text('Data Deletion Request'), findsNothing);
      },
    );

    testWidgets(
      'Delete Account dialog shows loading state, prevents duplicate taps, shows success SnackBar and navigates to /login',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        PackageInfo.setMockInitialValues(
          appName: 'TalentBay',
          packageName: 'com.waqtix.talentbay_candidate',
          version: '1.0.40',
          buildNumber: '47',
          buildSignature: '',
        );

        final completer = Completer<void>();
        final fakeAuthRepo = _FakeAuthRepository(() => completer.future);
        final router = GoRouter(
          initialLocation: '/settings',
          routes: [
            GoRoute(
              path: '/settings',
              builder: (_, _) => const SettingsScreen(),
            ),
            GoRoute(
              path: '/login',
              builder: (_, _) => const Scaffold(body: Text('LOGIN SCREEN')),
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              themeModeProvider.overrideWith(() => _TestThemeModeNotifier()),
              candidateControllerProvider.overrideWith(
                () => _TestCandidateController(),
              ),
              authRepositoryProvider.overrideWithValue(fakeAuthRepo),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );

        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Delete Account'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Delete Account'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('DELETE'));
        await tester.pump();

        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(fakeAuthRepo.deleteCalls, equals(1));

        // Tapping the disabled confirm button while loading must not re-trigger deletion
        await tester.tap(find.byType(ElevatedButton).last);
        await tester.pump();
        expect(fakeAuthRepo.deleteCalls, equals(1));

        completer.complete();
        await tester.pumpAndSettle();

        expect(find.text('LOGIN SCREEN'), findsOneWidget);
        expect(find.text('Account deleted successfully'), findsOneWidget);
      },
    );

    testWidgets(
      'Delete Account dialog closes and displays error SnackBar without navigating when deletion fails',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        PackageInfo.setMockInitialValues(
          appName: 'TalentBay',
          packageName: 'com.waqtix.talentbay_candidate',
          version: '1.0.40',
          buildNumber: '47',
          buildSignature: '',
        );

        final fakeAuthRepo = _FakeAuthRepository(
          () async => throw Exception('Delete failed'),
        );
        final router = GoRouter(
          initialLocation: '/settings',
          routes: [
            GoRoute(
              path: '/settings',
              builder: (_, _) => const SettingsScreen(),
            ),
            GoRoute(
              path: '/login',
              builder: (_, _) => const Scaffold(body: Text('LOGIN SCREEN')),
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              themeModeProvider.overrideWith(() => _TestThemeModeNotifier()),
              candidateControllerProvider.overrideWith(
                () => _TestCandidateController(),
              ),
              authRepositoryProvider.overrideWithValue(fakeAuthRepo),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );

        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Delete Account'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Delete Account'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('DELETE'));
        await tester.pumpAndSettle();

        expect(find.text('LOGIN SCREEN'), findsNothing);
        expect(find.text('DELETE ACCOUNT'), findsNothing);
        expect(
          find.textContaining('Error deleting account: Exception: Delete failed'),
          findsOneWidget,
        );
      },
    );
  });
}
