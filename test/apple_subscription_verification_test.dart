import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:talentbay_candidate/features/auth/models/candidate_model.dart';
import 'package:talentbay_candidate/features/candidate/controllers/candidate_controller.dart';
import 'package:talentbay_candidate/features/payment/controllers/subscription_controller.dart';

class _TestSubscriptionController extends SubscriptionController {
  @override
  bool build() => false;
}

class _FakeCandidateController extends CandidateController {
  final CandidateModel _candidate;
  _FakeCandidateController(this._candidate);

  @override
  Stream<CandidateModel?> build() => Stream.value(_candidate);
}

void main() {
  group('Apple IAP Backend Verification & Entitlement Synchronization', () {
    testWidgets(
        'verifyAndSyncApplePurchase sends quarterly productId and verificationData to backend and allows completion on active response',
        (tester) async {
      late Map<String, dynamic> capturedPayload;
      late _TestSubscriptionController ctrl;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            subscriptionControllerProvider.overrideWith(
              () {
                ctrl = _TestSubscriptionController();
                return ctrl;
              },
            ),
            candidateControllerProvider.overrideWith(
              () => _FakeCandidateController(
                CandidateModel(
                  uid: 'cand_ios_599',
                  email: 'ios@example.com',
                  createdAt: DateTime(2026, 1, 1),
                  lastUpdated: DateTime(2026, 12, 1),
                ),
              ),
            ),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                ref.watch(subscriptionControllerProvider);
                return const Scaffold(body: SizedBox.shrink());
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final purchase = PurchaseDetails(
        productID: 'com.talentbay.candidate.subscription.quarterly',
        purchaseID: '2000001001',
        verificationData: PurchaseVerificationData(
          localVerificationData: '{}',
          serverVerificationData: 'header.payload.signature',
          source: 'app_store',
        ),
        transactionDate: '1797417000000',
        status: PurchaseStatus.purchased,
      );

      final container = ProviderScope.containerOf(
        tester.element(find.byType(Scaffold)),
      );
      // Bind controller instance safely via container
      ctrl = container.read(subscriptionControllerProvider.notifier)
          as _TestSubscriptionController;

      final ok = await ctrl.verifyAndSyncApplePurchase(
        purchase,
        candidateUidOverride: 'cand_ios_599',
        verifierOverride: (payload) async {
          capturedPayload = payload;
          return {
            'success': true,
            'verified': true,
            'subscriptionActive': true,
            'outcome': 'subscribed',
            'planId': '3_months',
            'expiryDate': '2027-03-16T10:30:00.000Z',
          };
        },
      );

      expect(ok, isTrue);
      expect(
        capturedPayload['productId'],
        equals('com.talentbay.candidate.subscription.quarterly'),
      );
      expect(capturedPayload['transactionId'], equals('2000001001'));
      expect(
        capturedPayload['verificationData'],
        equals('header.payload.signature'),
      );
    });

    testWidgets(
        'verifyAndSyncApplePurchase returns false on backend failure or empty verificationData so StoreKit transaction stays uncompleted',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            subscriptionControllerProvider.overrideWith(
              () => _TestSubscriptionController(),
            ),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                ref.watch(subscriptionControllerProvider);
                return const Scaffold(body: SizedBox.shrink());
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(Scaffold)),
      );
      final ctrl = container.read(subscriptionControllerProvider.notifier)
          as _TestSubscriptionController;

      final emptyTokenPurchase = PurchaseDetails(
        productID: 'com.talentbay.candidate.subscription.quarterly',
        purchaseID: '2000001002',
        verificationData: PurchaseVerificationData(
          localVerificationData: '',
          serverVerificationData: '',
          source: 'app_store',
        ),
        transactionDate: null,
        status: PurchaseStatus.restored,
      );
      final emptyOk = await ctrl.verifyAndSyncApplePurchase(
        emptyTokenPurchase,
        candidateUidOverride: 'cand_ios_599',
        verifierOverride: (_) async => {'verified': true, 'subscriptionActive': true},
      );
      expect(emptyOk, isFalse);

      final validPurchase = PurchaseDetails(
        productID: 'com.talentbay.candidate.subscription.quarterly',
        purchaseID: '2000001003',
        verificationData: PurchaseVerificationData(
          localVerificationData: '{}',
          serverVerificationData: 'header.payload.sig',
          source: 'app_store',
        ),
        transactionDate: '1797417000000',
        status: PurchaseStatus.purchased,
      );
      final errOk = await ctrl.verifyAndSyncApplePurchase(
        validPurchase,
        candidateUidOverride: 'cand_ios_599',
        verifierOverride: (_) async {
          throw FirebaseFunctionsException(
            code: 'already-exists',
            message: 'This Apple subscription is already linked to another TalentBay account.',
          );
        },
      );
      expect(errOk, isFalse);

      // Unauthenticated user returns false without calling backend
      bool calledVerifier = false;
      final unauthOk = await ctrl.verifyAndSyncApplePurchase(
        validPurchase,
        candidateUidOverride: '',
        verifierOverride: (_) async {
          calledVerifier = true;
          return {'verified': true, 'subscriptionActive': true};
        },
      );
      expect(unauthOk, isFalse);
      expect(calledVerifier, isFalse);

      // Verified but expired Apple subscription completes StoreKit transaction cleanly without activating Premium
      final expiredOk = await ctrl.verifyAndSyncApplePurchase(
        validPurchase,
        candidateUidOverride: 'cand_ios_599',
        verifierOverride: (_) async => {
          'success': true,
          'verified': true,
          'subscriptionActive': false,
          'outcome': 'expired',
        },
      );
      expect(expiredOk, isTrue);
    });

    test(
        'CandidateModel recognizes backend-synced Apple 3_months entitlement even with historical expired 7-day trial fields',
        () {
      final candidate = CandidateModel.fromMap({
        'uid': 'cand_ios_599',
        'email': 'ios@example.com',
        'createdAt': '2026-01-01T00:00:00.000Z',
        'lastUpdated': '2026-12-16T10:30:00.000Z',
        'isPremium': true,
        'subscriptionStatus': 'active',
        'subscriptionPlanId': '3_months',
        'subscriptionExpiryDate':
            DateTime.now().add(const Duration(days: 90)).toIso8601String(),
        'appleSubscriptionId': 'com.talentbay.candidate.subscription.quarterly',
        'hasUsedTrial': true,
        'trialStartDate': '2026-01-01T00:00:00.000Z',
        'trialExpiryDate': '2026-01-08T00:00:00.000Z',
      });

      expect(candidate.hasActivePaidPremium, isTrue);
      expect(candidate.hasAssessmentAndCareerReadinessAccess, isTrue);
      expect(candidate.hasMentorshipAccess, isTrue);
      expect(candidate.isTrialActive, isFalse);
    });
  });
}
