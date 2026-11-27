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

    test('1. Candidate with trial fields: isTrialActive is false and trial quota is exhausted (trial discontinued)', () {
      final cand = buildCandidate(trialAiUsageCount: 0);

      expect(cand.isTrialActive, isFalse);
      expect(cand.hasActivePaidPremium, isFalse);
      expect(cand.trialAiUsageCount, equals(0));
      expect(cand.hasExhaustedTrialAiQuota, isTrue);
    });

    test('2. First use recorded: isTrialActive is false and quota is exhausted', () {
      final cand = buildCandidate(trialAiUsageCount: 1);

      expect(cand.isTrialActive, isFalse);
      expect(cand.hasExhaustedTrialAiQuota, isTrue);
    });

    test('3. Second use recorded: isTrialActive is false and quota is exhausted', () {
      final cand = buildCandidate(trialAiUsageCount: 2);

      expect(cand.isTrialActive, isFalse);
      expect(cand.hasExhaustedTrialAiQuota, isTrue);
    });

    test('4. Third use recorded: isTrialActive is false and quota exhausted', () {
      final cand = buildCandidate(trialAiUsageCount: 3);

      expect(cand.isTrialActive, isFalse);
      expect(cand.remainingTrialAiAttempts, equals(0));
      expect(cand.hasExhaustedTrialAiQuota, isTrue);
    });

    test('5. Attempt beyond limit: 4 uses, remaining clamped to 0, quota exhausted', () {
      final cand = buildCandidate(trialAiUsageCount: 4);

      expect(cand.isTrialActive, isFalse);
      expect(cand.remainingTrialAiAttempts, equals(0));
      expect(cand.hasExhaustedTrialAiQuota, isTrue);
    });

    test('6. Inactive trial counter: non-premium candidates always evaluate as exhausted', () {
      var cand = buildCandidate(trialAiUsageCount: 0);
      expect(cand.hasExhaustedTrialAiQuota, isTrue);

      cand = cand.copyWith(trialAiUsageCount: 1);
      expect(cand.hasExhaustedTrialAiQuota, isTrue);

      cand = cand.copyWith(trialAiUsageCount: 3);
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
      expect(restored.hasExhaustedTrialAiQuota, isTrue);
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

