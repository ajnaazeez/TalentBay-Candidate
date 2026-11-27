import 'package:flutter_test/flutter_test.dart';
import 'package:talentbay_candidate/features/auth/models/candidate_model.dart';

void main() {
  group('Premium-Only AI Assessment & Career Readiness Access Tests', () {
    final now = DateTime.now();
    final futureDate = now.add(const Duration(days: 6));
    final pastDate = now.subtract(const Duration(days: 2));

    test('1. Free unsubscribed candidate is blocked from AI Assessment & Career Readiness', () {
      final freeCand = CandidateModel(
        uid: 'cand_free_1',
        email: 'free@candidate.test',
        createdAt: now.subtract(const Duration(days: 10)),
        lastUpdated: now,
        isPremium: false,
        subscriptionStatus: 'free',
        weeklyApplicationsCount: 3,
        weeklyApplicationsWindowStart: now.subtract(const Duration(days: 1)),
        weeklyApplicationsResetAt: now.add(const Duration(days: 6)),
      );

      expect(freeCand.isTrialActive, isFalse);
      expect(freeCand.hasActivePaidPremium, isFalse);
      expect(freeCand.hasAssessmentAndCareerReadinessAccess, isFalse,
          reason: 'Free candidates must not have access to AI Assessment and Career Readiness');
      expect(freeCand.canApplyForWeeklyJob, isTrue,
          reason: 'Free candidates can apply up to 10 jobs per week');
      expect(freeCand.remainingWeeklyApplications, equals(7));
    });

    test('2. 7-day free trial candidate is strictly blocked from AI Assessment & Career Readiness', () {
      final trialCand = CandidateModel(
        uid: 'cand_trial_1',
        email: 'trial@candidate.test',
        createdAt: now.subtract(const Duration(days: 2)),
        lastUpdated: now,
        isPremium: false,
        subscriptionStatus: 'trial',
        subscriptionPlanId: 'free_trial_7d',
        trialStartDate: now.subtract(const Duration(days: 2)),
        trialExpiryDate: futureDate,
        weeklyApplicationsCount: 5,
        weeklyApplicationsWindowStart: now.subtract(const Duration(days: 1)),
        weeklyApplicationsResetAt: now.add(const Duration(days: 6)),
      );

      expect(trialCand.isTrialActive, isFalse,
          reason: '7-day trial is discontinued across the ecosystem');
      expect(trialCand.hasActivePaidPremium, isFalse);
      expect(trialCand.hasAssessmentAndCareerReadinessAccess, isFalse,
          reason: 'Trial candidates must NOT have access to AI Skill Assessment or Career Readiness');
      expect(trialCand.canApplyForWeeklyJob, isTrue,
          reason: 'Job applications follow weekly 10 allowance, not 7-day trial');
      expect(trialCand.remainingWeeklyApplications, equals(5));
    });

    test('3. Paid active subscriber has full access to AI Assessment & Career Readiness', () {
      final paidCand = CandidateModel(
        uid: 'cand_paid_1',
        email: 'paid@candidate.test',
        createdAt: now.subtract(const Duration(days: 20)),
        lastUpdated: now,
        isPremium: true,
        subscriptionStatus: 'active',
        subscriptionPlanId: '1_month',
        subscriptionExpiryDate: now.add(const Duration(days: 25)),
      );

      expect(paidCand.hasActivePaidPremium, isTrue);
      expect(paidCand.hasAssessmentAndCareerReadinessAccess, isTrue,
          reason: 'Paid subscribers must have full access to AI Assessment & Career Readiness');
      expect(paidCand.canApplyForWeeklyJob, isTrue,
          reason: 'Paid subscribers can apply for jobs');
    });

    test('4. Expired paid subscriber is blocked from AI Assessment & Career Readiness', () {
      final expiredCand = CandidateModel(
        uid: 'cand_expired_1',
        email: 'expired@candidate.test',
        createdAt: now.subtract(const Duration(days: 40)),
        lastUpdated: now,
        isPremium: false,
        subscriptionStatus: 'expired',
        subscriptionExpiryDate: pastDate,
      );

      expect(expiredCand.hasActivePaidPremium, isFalse);
      expect(expiredCand.hasAssessmentAndCareerReadinessAccess, isFalse,
          reason: 'Expired subscribers must not have access to AI Assessment & Career Readiness');
      expect(expiredCand.canApplyForWeeklyJob, isTrue,
          reason: 'Free weekly 10 application limit still applies');
    });

    test('5. Cancelled paid subscription retains access until already-paid expiry date', () {
      final cancelledCand = CandidateModel(
        uid: 'cand_cancelled_1',
        email: 'cancelled@candidate.test',
        createdAt: now.subtract(const Duration(days: 15)),
        lastUpdated: now,
        isPremium: true,
        subscriptionStatus: 'cancelled',
        subscriptionPlanId: '1_month',
        subscriptionExpiryDate: now.add(const Duration(days: 15)),
      );

      expect(cancelledCand.hasActivePaidPremium, isTrue,
          reason: 'Cancelled subscriptions retain access until their unexpired paid date');
      expect(cancelledCand.hasAssessmentAndCareerReadinessAccess, isTrue);
    });

    test('6. Cancelled paid subscription after expiry is blocked', () {
      final cancelledExpiredCand = CandidateModel(
        uid: 'cand_cancelled_exp_1',
        email: 'cancelled_exp@candidate.test',
        createdAt: now.subtract(const Duration(days: 45)),
        lastUpdated: now,
        isPremium: false,
        subscriptionStatus: 'cancelled',
        subscriptionPlanId: '1_month',
        subscriptionExpiryDate: pastDate,
      );

      expect(cancelledExpiredCand.hasActivePaidPremium, isFalse);
      expect(cancelledExpiredCand.hasAssessmentAndCareerReadinessAccess, isFalse);
    });

    test('7. Legacy candidate with isPremium=true but no expiry date has NO premium access', () {
      final legacyCand = CandidateModel(
        uid: 'cand_legacy_1',
        email: 'legacy@candidate.test',
        createdAt: now.subtract(const Duration(days: 100)),
        lastUpdated: now,
        isPremium: true,
        subscriptionPlanId: null,
        subscriptionExpiryDate: null,
      );

      expect(legacyCand.hasActivePaidPremium, isFalse,
          reason: 'Must have unexpired subscriptionExpiryDate and valid paid plan');
      expect(legacyCand.hasAssessmentAndCareerReadinessAccess, isFalse);
    });

    test('8. Candidate with 7_days_trial planId and future expiry has NO premium access', () {
      final trialPlanCand = CandidateModel(
        uid: 'cand_trial_plan_1',
        email: 'trial_plan@candidate.test',
        createdAt: now.subtract(const Duration(days: 2)),
        lastUpdated: now,
        isPremium: true,
        subscriptionPlanId: '7_days_trial',
        subscriptionExpiryDate: futureDate,
      );

      expect(trialPlanCand.hasActivePaidPremium, isFalse,
          reason: 'Trial plans must never be treated as active paid Premium');
      expect(trialPlanCand.hasAssessmentAndCareerReadinessAccess, isFalse);
    });

    test('9. Developer Mock Premium is permanently disabled across the ecosystem', () {
      final testerCand = CandidateModel(
        uid: 'cand_tester_1',
        email: 'tester@waqtixllp.com',
        createdAt: now.subtract(const Duration(days: 5)),
        lastUpdated: now,
        isPremium: false,
        subscriptionStatus: 'free',
        mockPremiumEnabled: true,
        isAuthorizedTester: true,
      );

      expect(testerCand.hasActivePaidPremium, isFalse);
      expect(testerCand.isMockPremiumActive, isFalse,
          reason: 'Mock premium is completely removed and always returns false');
      expect(testerCand.hasAssessmentAndCareerReadinessAccess, isFalse,
          reason: 'Only genuine paid active subscriptions unlock access');
    });
  });
}
