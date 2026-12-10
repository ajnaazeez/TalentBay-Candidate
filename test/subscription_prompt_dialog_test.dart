import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:talentbay_candidate/features/auth/models/candidate_model.dart';
import 'package:talentbay_candidate/features/candidate/controllers/candidate_controller.dart';
import 'package:talentbay_candidate/features/payment/controllers/subscription_controller.dart';
import 'package:talentbay_candidate/features/payment/views/subscription_prompt_dialog.dart';

class _FakeCandidateController extends CandidateController {
  final CandidateModel _candidate;
  _FakeCandidateController(this._candidate);

  @override
  Stream<CandidateModel?> build() => Stream.value(_candidate);
}

class _FakeSubscriptionController extends SubscriptionController {
  @override
  bool build() => false;
}

CandidateModel _buildCandidate({
  required bool isPaidPremium,
  String? planId,
  String status = 'none',
  DateTime? expiry,
}) {
  return CandidateModel(
    uid: 'cand_1',
    email: 'cand@example.com',
    firstName: 'Asha',
    lastName: 'Verma',
    createdAt: DateTime(2026, 1, 1),
    lastUpdated: DateTime(2026, 12, 1),
    isPremium: isPaidPremium,
    subscriptionPlanId: planId,
    subscriptionStatus: status,
    subscriptionExpiryDate: expiry,
  );
}

void main() {
  testWidgets(
      'Non-Premium user sees Mentorship alongside existing benefits and no ACTIVE badge',
      (tester) async {
    final freeUser = _buildCandidate(isPaidPremium: false);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          candidateControllerProvider.overrideWith(
            () => _FakeCandidateController(freeUser),
          ),
          subscriptionControllerProvider.overrideWith(
            () => _FakeSubscriptionController(),
          ),
          appleProductsProvider.overrideWith((ref) async => <ProductDetails>[]),
        ],
        child: const MaterialApp(
          home: Scaffold(body: SubscriptionPromptDialog()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('78% Higher Chance of Getting Hired'), findsOneWidget);
    expect(find.text('Applying for the job'), findsOneWidget);
    expect(find.text('Chat with this recruiter'), findsOneWidget);
    expect(find.text('Score this assessment'), findsOneWidget);
    expect(find.text('1-on-1 Career Mentorship'), findsOneWidget);
    expect(find.text('ACTIVE'), findsNothing);
  });

  testWidgets(
      'Active Premium user sees Active status banner and ACTIVE badge on active plan',
      (tester) async {
    final activeUser = _buildCandidate(
      isPaidPremium: true,
      planId: '3_months',
      status: 'active',
      expiry: DateTime.now().add(const Duration(days: 60)),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          candidateControllerProvider.overrideWith(
            () => _FakeCandidateController(activeUser),
          ),
          subscriptionControllerProvider.overrideWith(
            () => _FakeSubscriptionController(),
          ),
          appleProductsProvider.overrideWith((ref) async => <ProductDetails>[]),
        ],
        child: const MaterialApp(
          home: Scaffold(body: SubscriptionPromptDialog()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Appears in both the active status banner and the matching 3 Months card
    expect(find.text('ACTIVE'), findsNWidgets(2));
    expect(find.text('1-on-1 Career Mentorship'), findsOneWidget);
    expect(find.text('3 Months'), findsNWidgets(2));
  });
}
