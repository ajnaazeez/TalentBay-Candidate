import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:talentbay_candidate/features/auth/models/candidate_model.dart';
import 'package:talentbay_candidate/features/candidate/controllers/candidate_controller.dart';
import 'package:talentbay_candidate/features/companies/models/company_model.dart';
import 'package:talentbay_candidate/features/companies/repositories/company_repository.dart';
import 'package:talentbay_candidate/features/home/views/tabs/home_tab.dart';
import 'package:talentbay_candidate/features/home/views/widgets/premium_video_banner.dart';
import 'package:talentbay_candidate/features/jobs/models/job_application_model.dart';
import 'package:talentbay_candidate/features/jobs/models/job_model.dart';
import 'package:talentbay_candidate/features/jobs/repositories/job_repository.dart';
import 'package:talentbay_candidate/notification/models/notification_model.dart';
import 'package:talentbay_candidate/notification/providers/notification_provider.dart';

class _FakeUser extends Fake implements User {
  @override
  String get uid => 'test_uid';

  @override
  String? get displayName => 'Test Candidate';

  @override
  String? get email => 'candidate@talentbay.test';
}

class _FakeFirebaseAuth extends Fake implements FirebaseAuth {
  final User? _user;
  _FakeFirebaseAuth([this._user]);

  @override
  User? get currentUser => _user;
}

class _FakeCompanyRepository extends Fake implements CompanyRepository {
  @override
  Stream<List<CompanyModel>> getCompanies() => Stream.value(const []);
}

class _FakeJobRepository extends Fake implements JobRepository {
  @override
  Stream<List<JobModel>> getJobsStream({int? limit}) => Stream.value(const []);

  @override
  Stream<List<JobApplicationModel>> getCandidateApplications(String candidateId) =>
      Stream.value(const []);

  @override
  Stream<List<JobApplicationModel>> getInvites(String candidateId) =>
      Stream.value(const []);
}

class _StreamCandidateController extends CandidateController {
  final Stream<CandidateModel?> _stream;
  _StreamCandidateController(this._stream);

  @override
  Stream<CandidateModel?> build() => _stream;
}

CandidateModel _nonPremiumCandidate(DateTime now) => CandidateModel(
      uid: 'user_free_1',
      email: 'free@talentbay.test',
      firstName: 'Free',
      lastName: 'User',
      createdAt: now,
      lastUpdated: now,
      isPremium: false,
      subscriptionStatus: 'none',
    );

CandidateModel _paidPremiumCandidate(DateTime now) => CandidateModel(
      uid: 'user_paid_1',
      email: 'pro@talentbay.test',
      firstName: 'Premium',
      lastName: 'User',
      createdAt: now,
      lastUpdated: now,
      isPremium: true,
      subscriptionPlanId: '1_month',
      subscriptionStatus: 'active',
      subscriptionExpiryDate: now.add(const Duration(days: 30)),
    );

Widget _buildHomeTabHarness({
  required Stream<CandidateModel?> candidateStream,
  FirebaseAuth? auth,
}) {
  return ProviderScope(
    overrides: [
      candidateControllerProvider.overrideWith(
        () => _StreamCandidateController(candidateStream),
      ),
      companyRepositoryProvider.overrideWithValue(_FakeCompanyRepository()),
      jobRepositoryProvider.overrideWithValue(_FakeJobRepository()),
      userNotificationsProvider.overrideWith(
        (ref) => Stream.value(const <NotificationModel>[]),
      ),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: HomeTab(auth: auth ?? _FakeFirebaseAuth(_FakeUser())),
      ),
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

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

      expect(find.text('TalentBay Premium'), findsOneWidget);
      expect(find.text('Unlock Your Career Potential!'), findsOneWidget);
      expect(
        find.text('Discover all the exclusive benefits of TalentBay Premium.'),
        findsOneWidget,
      );
      expect(find.text('Watch Video'), findsOneWidget);
      expect(find.text('PREVIEW'), findsOneWidget);

      await tester.tap(find.text('Watch Video'));
      await tester.pump();

      expect(tapped, isTrue);
    });

    test('Subscription status does not alter banner visibility expectation while keeping paid access checks intact', () {
      final now = DateTime.now();

      final freeCandidate = _nonPremiumCandidate(now);
      expect(freeCandidate.hasActivePaidPremium, isFalse);

      final premiumCandidate = _paidPremiumCandidate(now);
      expect(premiumCandidate.hasActivePaidPremium, isTrue);

      final expiredCandidate = CandidateModel(
        uid: 'user_expired_1',
        email: 'expired@talentbay.test',
        createdAt: now,
        lastUpdated: now,
        isPremium: true,
        subscriptionPlanId: '1_month',
        subscriptionStatus: 'expired',
        subscriptionExpiryDate: now.subtract(const Duration(days: 2)),
      );
      expect(expiredCandidate.hasActivePaidPremium, isFalse);
    });
  });

  group('HomeTab Premium Demo Video Panel Visibility Tests', () {
    testWidgets('is visible for Non-Premium candidate account', (tester) async {
      final now = DateTime.now();
      await tester.pumpWidget(
        _buildHomeTabHarness(
          candidateStream: Stream.value(_nonPremiumCandidate(now)),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(PremiumVideoBanner), findsOneWidget);
      expect(find.text('Unlock Your Career Potential!'), findsOneWidget);
      expect(find.text('Watch Video'), findsOneWidget);
    });

    testWidgets('remains visible for active Paid Premium candidate account', (tester) async {
      final now = DateTime.now();
      await tester.pumpWidget(
        _buildHomeTabHarness(
          candidateStream: Stream.value(_paidPremiumCandidate(now)),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(PremiumVideoBanner), findsOneWidget);
      expect(find.text('Unlock Your Career Potential!'), findsOneWidget);
      expect(find.text('Watch Video'), findsOneWidget);
    });

    testWidgets('stays visible when account transitions from Non-Premium to Premium',
        (tester) async {
      final now = DateTime.now();
      final controller = StreamController<CandidateModel?>();
      addTearDown(controller.close);

      await tester.pumpWidget(
        _buildHomeTabHarness(candidateStream: controller.stream),
      );

      // Emit Non-Premium state
      controller.add(_nonPremiumCandidate(now));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(PremiumVideoBanner), findsOneWidget);

      // Simulate purchasing / activating Premium subscription
      controller.add(_paidPremiumCandidate(now));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(PremiumVideoBanner), findsOneWidget);
      expect(find.text('Watch Video'), findsOneWidget);
    });
  });
}
