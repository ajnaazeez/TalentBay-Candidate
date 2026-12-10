import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talentbay_candidate/features/assessment/models/assessment_model.dart';
import 'package:talentbay_candidate/features/assessment/repositories/assessment_repository.dart';
import 'package:talentbay_candidate/features/auth/models/candidate_model.dart';
import 'package:talentbay_candidate/features/candidate/controllers/candidate_controller.dart';
import 'package:talentbay_candidate/features/candidate/repositories/candidate_repository.dart';
import 'package:talentbay_candidate/features/chat/repositories/chat_repository.dart';
import 'package:talentbay_candidate/features/home/views/tabs/activity_tab.dart';
import 'package:talentbay_candidate/features/home/views/widgets/job_card.dart';
import 'package:talentbay_candidate/features/jobs/models/job_application_model.dart';
import 'package:talentbay_candidate/features/jobs/models/job_model.dart';
import 'package:talentbay_candidate/features/jobs/repositories/job_repository.dart';
import 'package:talentbay_candidate/features/jobs/views/job_details_screen.dart';

class _FakeCandidateController extends CandidateController {
  final CandidateModel _candidate;
  _FakeCandidateController(this._candidate);

  @override
  Stream<CandidateModel?> build() => Stream.value(_candidate);
}

class _FakeChatRepository implements ChatRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Stream<int> getTotalUnreadCount(String userId) => Stream.value(0);
}

class _FakeAssessmentRepository implements AssessmentRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Stream<List<AssessmentResult>> getCandidateAssessments(String candidateId) =>
      Stream.value(const []);
}

class _FakeJobRepository implements JobRepository {
  final Map<String, JobModel> jobsById;
  final List<JobApplicationModel> applications;

  _FakeJobRepository({
    required this.jobsById,
    required this.applications,
  });

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Stream<List<JobApplicationModel>> getCandidateApplications(
    String candidateId,
  ) =>
      Stream.value(applications);

  @override
  Future<JobModel?> getJob(String jobId) async => jobsById[jobId];

  @override
  Stream<List<JobModel>> getSavedJobs(List<String> jobIds) => Stream.value(
        jobIds
            .map((id) => jobsById[id])
            .whereType<JobModel>()
            .toList(),
      );

  @override
  Stream<JobApplicationModel?> getApplicationStatus(
    String jobId,
    String candidateId,
  ) {
    JobApplicationModel? found;
    for (final a in applications) {
      if (a.jobId == jobId && a.candidateId == candidateId) {
        found = a;
        break;
      }
    }
    return Stream.value(found);
  }

  @override
  Stream<List<JobModel>> getJobsStream() =>
      Stream.value(jobsById.values.toList());
}

JobModel _buildJob({
  required String id,
  required String role,
  required String company,
}) {
  return JobModel(
    jobId: id,
    companyId: 'comp_$id',
    recruiterId: 'rec_$id',
    roleId: 'role_$id',
    roleName: role,
    designationId: 'des_$id',
    designationName: role,
    experienceLevel: 'Mid-Level',
    employmentType: 'Full-Time',
    workMode: 'Remote',
    jobLocation: JobLocation(city: 'Bengaluru', state: 'KA', country: 'India'),
    vacancies: 2,
    experienceRequired: JobExperienceRequired(minYears: 2, maxYears: 5),
    salary: JobSalary(min: 1000000, max: 1800000, currency: 'INR', type: 'CTC'),
    skillsRequired: const ['Flutter', 'Dart'],
    mustHaveSkills: const ['Flutter'],
    niceToHaveSkills: const ['Firebase'],
    jobDescription: 'Role description for $role at $company.',
    responsibilities: const ['Build features'],
    requirements: const ['3+ yrs experience'],
    interviewProcess: const ['Tech Round'],
    status: 'active',
    visibility: 'public',
    postedAt: DateTime(2026, 12, 1),
    expiresAt: DateTime(2026, 12, 31),
    companyName: company,
  );
}

void main() {
  testWidgets(
      'Tapping jobs in Applied, Saved, and Accepted sections navigates to exact JobDetailsScreen',
      (tester) async {
    final appliedJob = _buildJob(
      id: 'job_applied_1',
      role: 'Flutter Engineer',
      company: 'Alpha Tech',
    );
    final savedJob = _buildJob(
      id: 'job_saved_2',
      role: 'Mobile Architect',
      company: 'Beta Labs',
    );
    final acceptedJob = _buildJob(
      id: 'job_accepted_3',
      role: 'Lead App Developer',
      company: 'Gamma Cloud',
    );

    final candidate = CandidateModel(
      uid: 'cand_1',
      email: 'cand@example.com',
      firstName: 'Asha',
      lastName: 'Verma',
      createdAt: DateTime(2026, 1, 1),
      lastUpdated: DateTime(2026, 12, 1),
      savedJobIds: const ['job_saved_2'],
    );

    final jobRepo = _FakeJobRepository(
      jobsById: {
        appliedJob.jobId: appliedJob,
        savedJob.jobId: savedJob,
        acceptedJob.jobId: acceptedJob,
      },
      applications: [
        JobApplicationModel(
          applicationId: 'app_1',
          jobId: appliedJob.jobId,
          companyId: appliedJob.companyId,
          candidateId: 'cand_1',
          resumeUrl: '',
          coverLetter: '',
          applicationStatus: 'applied',
          appliedAt: DateTime(2026, 12, 5),
          source: 'app',
        ),
        JobApplicationModel(
          applicationId: 'app_3',
          jobId: acceptedJob.jobId,
          companyId: acceptedJob.companyId,
          candidateId: 'cand_1',
          resumeUrl: '',
          coverLetter: '',
          applicationStatus: 'accepted',
          appliedAt: DateTime(2026, 12, 2),
          source: 'app',
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          candidateControllerProvider.overrideWith(
            () => _FakeCandidateController(candidate),
          ),
          jobRepositoryProvider.overrideWithValue(jobRepo),
          chatRepositoryProvider.overrideWithValue(_FakeChatRepository()),
          assessmentRepositoryProvider.overrideWithValue(
            _FakeAssessmentRepository(),
          ),
        ],
        child: const MaterialApp(home: ActivityTab()),
      ),
    );
    await tester.pumpAndSettle();

    // 1. APPLIED tab -> tap applied job -> opens exact JobDetailsScreen
    expect(find.text('FLUTTER ENGINEER'), findsOneWidget);
    await tester.tap(find.text('FLUTTER ENGINEER'));
    await tester.pumpAndSettle();
    final appliedScreen =
        tester.widget<JobDetailsScreen>(find.byType(JobDetailsScreen));
    expect(appliedScreen.jobId, 'job_applied_1');
    expect(find.text('Role description for Flutter Engineer at Alpha Tech.'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    // 2. SAVED tab -> tap saved job -> opens exact JobDetailsScreen
    await tester.tap(find.text('SAVED'));
    await tester.pumpAndSettle();
    expect(find.text('MOBILE ARCHITECT'), findsOneWidget);
    await tester.tap(find.text('MOBILE ARCHITECT'));
    await tester.pumpAndSettle();
    final savedScreen =
        tester.widget<JobDetailsScreen>(find.byType(JobDetailsScreen));
    expect(savedScreen.jobId, 'job_saved_2');
    expect(find.text('Role description for Mobile Architect at Beta Labs.'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    // 3. ACCEPTED tab -> tap accepted job -> opens exact JobDetailsScreen
    await tester.tap(find.text('ACCEPTED'));
    await tester.pumpAndSettle();
    expect(find.text('LEAD APP DEVELOPER'), findsOneWidget);
    await tester.tap(find.text('LEAD APP DEVELOPER'));
    await tester.pumpAndSettle();
    final acceptedScreen =
        tester.widget<JobDetailsScreen>(find.byType(JobDetailsScreen));
    expect(acceptedScreen.jobId, 'job_accepted_3');
    expect(find.text('Role description for Lead App Developer at Gamma Cloud.'), findsOneWidget);
  });

  testWidgets(
    'JobCard toggles bookmark optimistically with 0ms UI lag, debounces rapid taps, and rolls back on error',
    (tester) async {
      final candidate = CandidateModel(
        uid: 'cand_opt_1',
        email: 'opt@example.com',
        firstName: 'Opt',
        lastName: 'User',
        createdAt: DateTime(2026, 1, 1),
        lastUpdated: DateTime(2026, 12, 1),
        savedJobIds: const [],
      );
      final job = _buildJob(
        id: 'job_opt_1',
        role: 'Backend Engineer',
        company: 'Fast Labs',
      );
      final fakeCandidateRepo = _DeferredCandidateRepository();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(
              () => _FakeCandidateController(candidate),
            ),
            candidateRepositoryProvider.overrideWithValue(fakeCandidateRepo),
            assessmentRepositoryProvider.overrideWithValue(
              _FakeAssessmentRepository(),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(body: JobCard(job: job)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.bookmark_border), findsOneWidget);
      expect(find.byIcon(Icons.bookmark), findsNothing);

      // Tap Save while Firestore write stays pending
      await tester.tap(find.byIcon(Icons.bookmark_border));
      await tester.pump();
      expect(find.byIcon(Icons.bookmark), findsOneWidget);
      expect(fakeCandidateRepo.addCalls, 1);

      // Rapid duplicate tap while write is still in-flight is ignored
      await tester.tap(find.byIcon(Icons.bookmark));
      await tester.pump();
      expect(fakeCandidateRepo.addCalls, 1);
      expect(fakeCandidateRepo.removeCalls, 0);

      // Simulate write failure -> reverts optimistically
      fakeCandidateRepo.completer!.completeError(Exception('Network timeout'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.bookmark_border), findsOneWidget);
      expect(find.textContaining('Error:'), findsOneWidget);
    },
  );
}

class _DeferredCandidateRepository implements CandidateRepository {
  Completer<void>? completer;
  int addCalls = 0;
  int removeCalls = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<void> addSavedJob(String uid, String jobId) {
    addCalls++;
    completer = Completer<void>();
    return completer!.future;
  }

  @override
  Future<void> removeSavedJob(String uid, String jobId) {
    removeCalls++;
    completer = Completer<void>();
    return completer!.future;
  }
}
