import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talentbay_candidate/features/auth/models/candidate_model.dart';
import 'package:talentbay_candidate/features/candidate/controllers/candidate_controller.dart';
import 'package:talentbay_candidate/features/chat/repositories/chat_repository.dart';
import 'package:talentbay_candidate/features/home/views/tabs/activity_tab.dart';
import 'package:talentbay_candidate/features/jobs/models/job_application_model.dart';
import 'package:talentbay_candidate/features/jobs/models/job_model.dart';
import 'package:talentbay_candidate/features/jobs/repositories/job_repository.dart';
import 'package:talentbay_candidate/features/jobs/views/job_details_screen.dart';

class _FakeFirebaseFirestore extends Fake implements FirebaseFirestore {}

class _FakeHttpsCallableResult extends Fake
    implements HttpsCallableResult<dynamic> {
  @override
  final dynamic data;
  _FakeHttpsCallableResult(this.data);
}

class _FakeHttpsCallable extends Fake implements HttpsCallable {
  final Future<HttpsCallableResult<dynamic>> Function(dynamic parameters) onCall;
  _FakeHttpsCallable(this.onCall);

  @override
  Future<HttpsCallableResult<T>> call<T>([dynamic parameters]) async {
    final res = await onCall(parameters);
    return res as HttpsCallableResult<T>;
  }
}

class _FakeFirebaseFunctions extends Fake implements FirebaseFunctions {
  final List<String> calledNames = [];
  FirebaseFunctionsException? errorToThrow;

  @override
  HttpsCallable httpsCallable(
    String name, {
    HttpsCallableOptions? options,
  }) {
    calledNames.add(name);
    return _FakeHttpsCallable((_) async {
      if (errorToThrow != null) {
        throw errorToThrow!;
      }
      return _FakeHttpsCallableResult({'success': true});
    });
  }
}

class _TestCandidateController extends CandidateController {
  final CandidateModel _candidate;
  _TestCandidateController(this._candidate);

  @override
  Stream<CandidateModel?> build() => Stream.value(_candidate);
}

class _FakeChatRepository extends Fake implements ChatRepository {
  @override
  Stream<int> getTotalUnreadCount(String userId) => Stream.value(0);
}

class _WidgetTestJobRepository extends Fake implements JobRepository {
  final Future<void> Function(JobApplicationModel application) onApply;
  final StreamController<JobApplicationModel?> statusController =
      StreamController<JobApplicationModel?>.broadcast();
  JobApplicationModel? currentStatus;
  int applyCalls = 0;

  _WidgetTestJobRepository({required this.onApply});

  @override
  Stream<List<JobModel>> getJobsStream() => Stream.value(const <JobModel>[]);

  @override
  Stream<List<JobApplicationModel>> getCandidateApplications(
    String candidateId,
  ) =>
      Stream.value(const <JobApplicationModel>[]);

  @override
  Stream<JobApplicationModel?> getApplicationStatus(
    String jobId,
    String candidateId,
  ) async* {
    yield currentStatus;
    yield* statusController.stream;
  }

  void emitStatus(JobApplicationModel? status) {
    currentStatus = status;
    statusController.add(status);
  }

  @override
  Future<void> applyToJob(JobApplicationModel application) async {
    applyCalls++;
    await onApply(application);
  }
}

void main() {
  group('CandidateModel - Unlimited Job Applications Tests', () {
    test('Fresh candidate defaults to 0 used, no cap (null remaining), canApply = true', () {
      final candidate = CandidateModel(
        uid: 'test_candidate_1',
        email: 'test@example.com',
        createdAt: DateTime.now(),
        lastUpdated: DateTime.now(),
      );

      expect(candidate.weeklyApplicationsCount, 0);
      expect(candidate.effectiveWeeklyApplicationsCount, 0);
      expect(candidate.remainingWeeklyApplications, isNull);
      expect(candidate.canApplyForWeeklyJob, true);
    });

    test('Candidate with active window and 6 applications can still apply without cap', () {
      final now = DateTime.now();
      final resetAt = now.add(const Duration(days: 3));

      final candidate = CandidateModel(
        uid: 'test_candidate_2',
        email: 'test2@example.com',
        createdAt: now,
        lastUpdated: now,
        weeklyApplicationsCount: 6,
        weeklyApplicationsWindowStart: now.subtract(const Duration(days: 4)),
        weeklyApplicationsResetAt: resetAt,
      );

      expect(candidate.isWeeklyApplicationWindowExpired, false);
      expect(candidate.effectiveWeeklyApplicationsCount, 6);
      expect(candidate.remainingWeeklyApplications, isNull);
      expect(candidate.canApplyForWeeklyJob, true);
    });

    test('Candidate with 10 or more applications in active window is NOT blocked (canApply = true)', () {
      final now = DateTime.now();
      final resetAt = now.add(const Duration(days: 2));

      final candidate = CandidateModel(
        uid: 'test_candidate_3',
        email: 'test3@example.com',
        createdAt: now,
        lastUpdated: now,
        weeklyApplicationsCount: 15,
        weeklyApplicationsWindowStart: now.subtract(const Duration(days: 5)),
        weeklyApplicationsResetAt: resetAt,
      );

      expect(candidate.isWeeklyApplicationWindowExpired, false);
      expect(candidate.effectiveWeeklyApplicationsCount, 15);
      expect(candidate.remainingWeeklyApplications, isNull);
      expect(candidate.canApplyForWeeklyJob, true);
    });

    test('Candidate with expired tracking window resets effective analytics count to 0', () {
      final now = DateTime.now();
      final pastResetAt = now.subtract(const Duration(hours: 1)); // expired 1 hour ago

      final candidate = CandidateModel(
        uid: 'test_candidate_4',
        email: 'test4@example.com',
        createdAt: now,
        lastUpdated: now,
        weeklyApplicationsCount: 10,
        weeklyApplicationsWindowStart: now.subtract(const Duration(days: 8)),
        weeklyApplicationsResetAt: pastResetAt,
      );

      expect(candidate.isWeeklyApplicationWindowExpired, true);
      expect(candidate.effectiveWeeklyApplicationsCount, 0);
      expect(candidate.remainingWeeklyApplications, isNull);
      expect(candidate.canApplyForWeeklyJob, true);
    });

    test('toMap and fromMap preserve weekly application analytics fields', () {
      final now = DateTime.now();
      final windowStart = now.subtract(const Duration(days: 1));
      final resetAt = now.add(const Duration(days: 6));

      final original = CandidateModel(
        uid: 'test_serialize_1',
        email: 'serialize@example.com',
        createdAt: now,
        lastUpdated: now,
        weeklyApplicationsCount: 12,
        weeklyApplicationsWindowStart: windowStart,
        weeklyApplicationsResetAt: resetAt,
        lastApplicationAt: now,
      );

      final map = original.toMap();
      final deserialized = CandidateModel.fromMap(map);

      expect(deserialized.weeklyApplicationsCount, 12);
      expect(deserialized.remainingWeeklyApplications, isNull);
      expect(deserialized.canApplyForWeeklyJob, true);
      expect(deserialized.weeklyApplicationsResetAt?.year, resetAt.year);
      expect(deserialized.weeklyApplicationsResetAt?.month, resetAt.month);
      expect(deserialized.weeklyApplicationsResetAt?.day, resetAt.day);
    });
  });

  group('JobRepository & UI - Unlimited Job Applications Verification', () {
    test('JobRepository.applyToJob calls applyForJob for 11th+ and 20th applications', () async {
      final functions = _FakeFirebaseFunctions();
      final repo = JobRepository(_FakeFirebaseFirestore(), functions: functions);

      for (int i = 1; i <= 20; i++) {
        await repo.applyToJob(
          JobApplicationModel(
            applicationId: 'job_${i}_cand_1',
            jobId: 'job_$i',
            companyId: 'comp_1',
            candidateId: 'cand_1',
            resumeUrl: 'https://talentbay.app/cv.pdf',
            coverLetter: '',
            applicationStatus: 'applied',
            appliedAt: DateTime(2026, 12, 3),
            source: 'app',
          ),
        );
      }

      expect(functions.calledNames.length, equals(20));
      expect(functions.calledNames.every((n) => n == 'applyForJob'), isTrue);
    });

    test('JobRepository.applyToJob propagates duplicate and unavailable-job errors', () async {
      final dupFunctions = _FakeFirebaseFunctions()
        ..errorToThrow = FirebaseFunctionsException(
          message: 'You have already applied to this job.',
          code: 'already-exists',
        );
      final dupRepo = JobRepository(
        _FakeFirebaseFirestore(),
        functions: dupFunctions,
      );

      await expectLater(
        dupRepo.applyToJob(
          JobApplicationModel(
            applicationId: 'job_1_cand_1',
            jobId: 'job_1',
            companyId: 'comp_1',
            candidateId: 'cand_1',
            resumeUrl: '',
            coverLetter: '',
            applicationStatus: 'applied',
            appliedAt: DateTime(2026, 12, 3),
            source: 'app',
          ),
        ),
        throwsA(
          predicate((e) => e.toString().contains('already applied')),
        ),
      );

      final closedFunctions = _FakeFirebaseFunctions()
        ..errorToThrow = FirebaseFunctionsException(
          message: 'This job is no longer accepting applications.',
          code: 'failed-precondition',
        );
      final closedRepo = JobRepository(
        _FakeFirebaseFirestore(),
        functions: closedFunctions,
      );

      await expectLater(
        closedRepo.applyToJob(
          JobApplicationModel(
            applicationId: 'job_2_cand_1',
            jobId: 'job_2',
            companyId: 'comp_1',
            candidateId: 'cand_1',
            resumeUrl: '',
            coverLetter: '',
            applicationStatus: 'applied',
            appliedAt: DateTime(2026, 12, 3),
            source: 'app',
          ),
        ),
        throwsA(
          predicate((e) => e.toString().contains('no longer accepting')),
        ),
      );
    });

    testWidgets(
      'ActivityTab renders without weekly limit banner when candidate has 10+ applications',
      (tester) async {
        final now = DateTime.now();
        final candidateAtLimit = CandidateModel(
          uid: 'cand_unlimited_1',
          email: 'cand@talentbay.test',
          createdAt: now,
          lastUpdated: now,
          weeklyApplicationsCount: 10,
          weeklyApplicationsWindowStart: now.subtract(const Duration(days: 1)),
          weeklyApplicationsResetAt: now.add(const Duration(days: 6)),
        );
        final jobRepo = _WidgetTestJobRepository(onApply: (_) async {});

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              candidateControllerProvider.overrideWith(
                () => _TestCandidateController(candidateAtLimit),
              ),
              jobRepositoryProvider.overrideWithValue(jobRepo),
              chatRepositoryProvider.overrideWithValue(_FakeChatRepository()),
            ],
            child: const MaterialApp(home: ActivityTab()),
          ),
        );

        await tester.pumpAndSettle();

        expect(find.text('MY ACTIVITY'), findsOneWidget);
        expect(find.textContaining('Weekly limit reached'), findsNothing);
        expect(find.textContaining('10 of 10'), findsNothing);
        expect(find.textContaining('0 remaining'), findsNothing);
        expect(find.textContaining('Resets'), findsNothing);
      },
    );

    testWidgets(
      'JobDetailsScreen keeps APPLY NOW enabled at 10+ applications, submits with loading state, and shows duplicate APPLIED state',
      (tester) async {
        final now = DateTime.now();
        final candidateAtLimit = CandidateModel(
          uid: 'cand_unlimited_2',
          email: 'cand2@talentbay.test',
          resumeUrl: 'https://talentbay.app/resume.pdf',
          createdAt: now,
          lastUpdated: now,
          weeklyApplicationsCount: 20,
          weeklyApplicationsWindowStart: now.subtract(const Duration(days: 2)),
          weeklyApplicationsResetAt: now.add(const Duration(days: 5)),
        );

        final completer = Completer<void>();
        final jobRepo = _WidgetTestJobRepository(
          onApply: (_) => completer.future,
        );
        addTearDown(jobRepo.statusController.close);
        final job = JobModel.fromMap({
          'jobId': 'job_11',
          'companyId': 'comp_1',
          'recruiterId': 'rec_1',
          'roleName': 'Counter Sales Representative',
          'companyName': 'Waqtix Internal',
          'workMode': 'Onsite',
          'employmentType': 'Full-Time',
          'experienceLevel': 'Fresher',
          'vacancies': 10,
          'status': 'active',
        }, documentId: 'job_11');

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              candidateControllerProvider.overrideWith(
                () => _TestCandidateController(candidateAtLimit),
              ),
              jobRepositoryProvider.overrideWithValue(jobRepo),
            ],
            child: MaterialApp(
              home: JobDetailsScreen(jobId: job.jobId, job: job),
            ),
          ),
        );

        await tester.pumpAndSettle();

        expect(find.textContaining('Weekly limit reached'), findsNothing);
        expect(find.textContaining('10 of 10'), findsNothing);
        expect(find.text('LIMIT REACHED (10/10)'), findsNothing);
        expect(find.text('APPLY NOW'), findsOneWidget);

        await tester.tap(find.text('APPLY NOW'));
        await tester.pump();

        expect(jobRepo.applyCalls, equals(1));
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        completer.complete();
        jobRepo.emitStatus(
          JobApplicationModel(
            applicationId: '${job.jobId}_${candidateAtLimit.uid}',
            jobId: job.jobId,
            companyId: job.companyId,
            candidateId: candidateAtLimit.uid,
            resumeUrl: candidateAtLimit.resumeUrl ?? '',
            coverLetter: '',
            applicationStatus: 'applied',
            appliedAt: DateTime.now(),
            source: 'app',
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Successfully applied to job!'), findsOneWidget);
        expect(find.text('APPLIED'), findsOneWidget);
        final appliedBtn = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, 'APPLIED'),
        );
        expect(appliedBtn.onPressed, isNull);
      },
    );

    testWidgets(
      'JobDetailsScreen displays error feedback if application submission fails',
      (tester) async {
        final now = DateTime.now();
        final candidateAtLimit = CandidateModel(
          uid: 'cand_unlimited_3',
          email: 'cand3@talentbay.test',
          createdAt: now,
          lastUpdated: now,
          weeklyApplicationsCount: 10,
          weeklyApplicationsResetAt: now.add(const Duration(days: 5)),
        );

        final jobRepo = _WidgetTestJobRepository(
          onApply: (_) async => throw Exception('You have already applied to this job.'),
        );
        addTearDown(jobRepo.statusController.close);
        final job = JobModel.fromMap({
          'jobId': 'job_12',
          'companyId': 'comp_1',
          'recruiterId': 'rec_1',
          'roleName': 'Software Engineer',
          'companyName': 'Waqtix',
          'status': 'active',
        }, documentId: 'job_12');

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              candidateControllerProvider.overrideWith(
                () => _TestCandidateController(candidateAtLimit),
              ),
              jobRepositoryProvider.overrideWithValue(jobRepo),
            ],
            child: MaterialApp(
              home: JobDetailsScreen(jobId: job.jobId, job: job),
            ),
          ),
        );

        await tester.pumpAndSettle();

        await tester.tap(find.text('APPLY NOW'));
        await tester.pumpAndSettle();

        expect(
          find.text('You have already applied to this job.'),
          findsOneWidget,
        );
        expect(find.text('APPLY NOW'), findsOneWidget);
      },
    );
  });
}
