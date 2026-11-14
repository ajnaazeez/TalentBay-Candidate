import 'package:flutter_test/flutter_test.dart';
import 'package:talentbay_candidate/features/auth/models/candidate_model.dart';

void main() {
  group('Combined AI Assessment & Career Readiness Trial Quota Unit Tests', () {
    final now = DateTime.now();
    final futureDate = now.add(const Duration(days: 6));
    final pastDate = now.subtract(const Duration(days: 2));

    CandidateModel buildCandidate({
      bool isPremium = false,
      String? subscriptionStatus = 'trial',
      String? subscriptionPlanId = 'free_trial_7d',
      DateTime? trialStartDate,
      DateTime? trialExpiryDate,
      DateTime? subscriptionExpiryDate,
      int trialAiUsageCount = 0,
      bool hasUsedTrial = false,
    }) {
      return CandidateModel(
        uid: 'test_cand_1',
        email: 'cand@talentbay.test',
        createdAt: now.subtract(const Duration(days: 1)),
        lastUpdated: now,
        isPremium: isPremium,
        subscriptionStatus: subscriptionStatus,
        subscriptionPlanId: subscriptionPlanId,
        trialStartDate: trialStartDate ?? now.subtract(const Duration(days: 1)),
        trialExpiryDate: trialExpiryDate ?? futureDate,
        subscriptionExpiryDate: subscriptionExpiryDate,
        trialAiUsageCount: trialAiUsageCount,
        hasUsedTrial: hasUsedTrial,
      );
    }

    test('1. New eligible trial user: 0 uses consumed, 3 remaining, not exhausted', () {
      final cand = buildCandidate(trialAiUsageCount: 0);

      expect(cand.isTrialActive, isTrue);
      expect(cand.hasActivePaidPremium, isFalse);
      expect(cand.trialAiUsageCount, equals(0));
      expect(cand.remainingTrialAiAttempts, equals(3));
      expect(cand.hasExhaustedTrialAiQuota, isFalse);
    });

    test('2. First successful use: 1 use consumed, 2 remaining, not exhausted', () {
      final cand = buildCandidate(trialAiUsageCount: 1);

      expect(cand.isTrialActive, isTrue);
      expect(cand.remainingTrialAiAttempts, equals(2));
      expect(cand.hasExhaustedTrialAiQuota, isFalse);
    });

    test('3. Second successful use: 2 uses consumed, 1 remaining, not exhausted', () {
      final cand = buildCandidate(trialAiUsageCount: 2);

      expect(cand.isTrialActive, isTrue);
      expect(cand.remainingTrialAiAttempts, equals(1));
      expect(cand.hasExhaustedTrialAiQuota, isFalse);
    });

    test('4. Third successful use: 3 uses consumed, 0 remaining, quota exhausted', () {
      final cand = buildCandidate(trialAiUsageCount: 3);

      expect(cand.isTrialActive, isTrue);
      expect(cand.remainingTrialAiAttempts, equals(0));
      expect(cand.hasExhaustedTrialAiQuota, isTrue);
    });

    test('5. Attempt beyond limit: 4 uses, remaining clamped to 0, quota exhausted', () {
      final cand = buildCandidate(trialAiUsageCount: 4);

      expect(cand.isTrialActive, isTrue);
      expect(cand.remainingTrialAiAttempts, equals(0));
      expect(cand.hasExhaustedTrialAiQuota, isTrue);
    });

    test('6. Shared counter invariant: 2 Assessments + 1 Career Readiness = 3 total', () {
      // Step 1: Start trial
      var cand = buildCandidate(trialAiUsageCount: 0);
      expect(cand.remainingTrialAiAttempts, equals(3));

      // Step 2: Assessment 1 completed
      cand = cand.copyWith(trialAiUsageCount: 1);
      expect(cand.remainingTrialAiAttempts, equals(2));

      // Step 3: Assessment 2 completed
      cand = cand.copyWith(trialAiUsageCount: 2);
      expect(cand.remainingTrialAiAttempts, equals(1));

      // Step 4: Career Readiness completed
      cand = cand.copyWith(trialAiUsageCount: 3);
      expect(cand.remainingTrialAiAttempts, equals(0));
      expect(cand.hasExhaustedTrialAiQuota, isTrue);
    });

    test('7. Subscription purchase during active trial: unlocks immediately, bypasses 3-limit', () {
      // Candidate had 3/3 attempts used during trial
      final trialCand = buildCandidate(trialAiUsageCount: 3);
      expect(trialCand.hasExhaustedTrialAiQuota, isTrue);

      // Now candidate purchases 1-month subscription while trial is still within valid date range
      final upgradedCand = trialCand.copyWith(
        isPremium: true,
        subscriptionStatus: 'active',
        subscriptionPlanId: '1_month',
        subscriptionExpiryDate: now.add(const Duration(days: 30)),
      );

      // Paid premium precedence asserts
      expect(upgradedCand.hasActivePaidPremium, isTrue);
      expect(upgradedCand.isTrialActive, isFalse);
      expect(upgradedCand.hasExhaustedTrialAiQuota, isFalse,
          reason: 'Paid subscribers must never be blocked by trial quota');
      expect(upgradedCand.remainingTrialAiAttempts, equals(999),
          reason: 'Paid subscribers have unlimited attempts');
    });

    test('8. Paid subscriber with old count of 3 never blocked by quota', () {
      final paidCand = CandidateModel(
        uid: 'paid_user',
        email: 'paid@talentbay.test',
        createdAt: now.subtract(const Duration(days: 30)),
        lastUpdated: now,
        isPremium: true,
        subscriptionStatus: 'active',
        subscriptionPlanId: '3_months',
        subscriptionExpiryDate: now.add(const Duration(days: 60)),
        trialAiUsageCount: 3, // Prior trial usage
        hasUsedTrial: true,
      );

      expect(paidCand.hasActivePaidPremium, isTrue);
      expect(paidCand.hasExhaustedTrialAiQuota, isFalse);
      expect(paidCand.remainingTrialAiAttempts, equals(999));
    });

    test('9. Expired trial without subscription: quota exhausted, trial inactive', () {
      final expiredCand = buildCandidate(
        trialExpiryDate: pastDate,
        trialAiUsageCount: 1,
      );

      expect(expiredCand.isTrialActive, isFalse);
      expect(expiredCand.hasActivePaidPremium, isFalse);
      expect(expiredCand.hasExhaustedTrialAiQuota, isTrue);
    });

    test('10. Serialization & Deserialization preserves trialAiUsageCount', () {
      final cand = buildCandidate(trialAiUsageCount: 2);
      final map = cand.toMap();

      expect(map['trialAiUsageCount'], equals(2));

      final restored = CandidateModel.fromMap(map, uid: cand.uid);
      expect(restored.trialAiUsageCount, equals(2));
      expect(restored.remainingTrialAiAttempts, equals(1));
      expect(restored.hasExhaustedTrialAiQuota, isFalse);
    });

    test('11. Deserialization defaults missing trialAiUsageCount to 0', () {
      final cand = buildCandidate();
      final map = cand.toMap();
      map.remove('trialAiUsageCount');

      final restored = CandidateModel.fromMap(map, uid: cand.uid);
      expect(restored.trialAiUsageCount, equals(0));
      expect(restored.remainingTrialAiAttempts, equals(3));
    });
  });
}

