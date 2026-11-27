import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talentbay_candidate/features/home/views/widgets/premium_video_banner.dart';
import 'package:talentbay_candidate/features/auth/models/candidate_model.dart';

void main() {
  group('PremiumVideoBanner Widget Tests', () {
    testWidgets('renders all required promotional text and triggers callback',
        (WidgetTester tester) async {
      bool tapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PremiumVideoBanner(
              onWatchVideo: () {
                tapped = true;
              },
            ),
          ),
        ),
      );

      // Verify branding and texts
      expect(find.text('TalentBay Premium'), findsOneWidget);
      expect(find.text('Unlock Your Career Potential!'), findsOneWidget);
      expect(
        find.text('Discover all the exclusive benefits of TalentBay Premium.'),
        findsOneWidget,
      );
      expect(find.text('Watch Video'), findsOneWidget);
      expect(find.text('PREVIEW'), findsOneWidget);

      // Tap Watch Video button
      await tester.tap(find.text('Watch Video'));
      await tester.pump();

      expect(tapped, isTrue);
    });

    test('Candidate model subscription visibility logic for promotional banner', () {
      final now = DateTime.now();

      // 1. Free user (no subscription)
      final freeCandidate = CandidateModel(
        uid: 'user_free_1',
        email: 'free@talentbay.test',
        createdAt: now,
        lastUpdated: now,
        isPremium: false,
        subscriptionStatus: 'none',
      );
      // Free user should be shown the promotional banner
      expect(freeCandidate.hasActivePaidPremium, isFalse);

      // 2. Paid Premium user (active subscription with genuine plan ID)
      final premiumCandidate = CandidateModel(
        uid: 'user_paid_1',
        email: 'pro@talentbay.test',
        createdAt: now,
        lastUpdated: now,
        isPremium: true,
        subscriptionPlanId: 'platform_fee_monthly',
        subscriptionStatus: 'active',
        subscriptionExpiryDate: now.add(const Duration(days: 30)),
      );
      // Paid user must NOT be shown the promotional banner
      expect(premiumCandidate.hasActivePaidPremium, isTrue);

      // 3. Expired subscription user
      final expiredCandidate = CandidateModel(
        uid: 'user_expired_1',
        email: 'expired@talentbay.test',
        createdAt: now,
        lastUpdated: now,
        isPremium: true,
        subscriptionPlanId: 'platform_fee_monthly',
        subscriptionStatus: 'expired',
        subscriptionExpiryDate: now.subtract(const Duration(days: 2)),
      );
      // Expired user is non-paid, so banner should be visible
      expect(expiredCandidate.hasActivePaidPremium, isFalse);
    });
  });
}
