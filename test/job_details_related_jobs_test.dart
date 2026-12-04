import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talentbay_candidate/features/assessment/models/assessment_model.dart';
import 'package:talentbay_candidate/features/assessment/repositories/assessment_repository.dart';
import 'package:talentbay_candidate/features/auth/models/candidate_model.dart';
import 'package:talentbay_candidate/features/candidate/controllers/candidate_controller.dart';
import 'package:talentbay_candidate/features/jobs/models/job_application_model.dart';
import 'package:talentbay_candidate/features/jobs/models/job_model.dart';
import 'package:talentbay_candidate/features/jobs/repositories/job_repository.dart';
import 'package:talentbay_candidate/features/jobs/views/job_details_screen.dart';

class _TrackingJobRepository extends Fake implements JobRepository {
  int getJobsStreamCallCount = 0;
  int getCandidateApplicationsCallCount = 0;
  int getApplicationStatusCallCount = 0;
  int getJobCallCount = 0;

  final List<JobModel> jobs;
  final List<JobApplicationModel> applications;

  _TrackingJobRepository({
    required this.jobs,
    required this.applications,
  });

  @override
  Stream<List<JobModel>> getJobsStream() {
    getJobsStreamCallCount++;
    return Stream.value(jobs);
  }

  @override
  Stream<List<JobApplicationModel>> getCandidateApplications(
    String candidateId,
  ) {
    getCandidateApplicationsCallCount++;
    return Stream.value(applications);
  }

  @override
  Stream<JobApplicationModel?> getApplicationStatus(
    String jobId,
    String candidateId,
  ) {
    getApplicationStatusCallCount++;
    return Stream.value(null);
  }

  @override
  Future<JobModel?> getJob(String jobId) async {
    getJobCallCount++;
    return jobs.firstWhere((j) => j.jobId == jobId);
  }
}

class _TrackingAssessmentRepository extends Fake
    implements AssessmentRepository {
  int getCandidateAssessmentsCallCount = 0;
  final List<AssessmentResult> results;

  _TrackingAssessmentRepository({required this.results});

  @override
  Stream<List<AssessmentResult>> getCandidateAssessments(String candidateId) {
    getCandidateAssessmentsCallCount++;
    return Stream.value(results);
  }
}

class _TestCandidateController extends CandidateController {
  final Stream<CandidateModel?> _stream;

  _TestCandidateController(this._stream);

  @override
  Stream<CandidateModel?> build() => _stream;
}

JobModel _makeJob({
  required String id,
  required String roleName,
  required String companyId,
  required String companyName,
  List<String> skills = const ['Flutter', 'Dart'],
}) {
  return JobModel.fromMap({
    'jobId': id,
    'companyId': companyId,
    'recruiterId': 'rec_1',
    'roleName': roleName,
    'companyName': companyName,
    'workMode': 'Remote',
    'employmentType': 'Full-Time',
    'experienceLevel': 'Mid-Level',
    'location': 'Bengaluru, India',
    'jobDescription': List.filled(18, 'Detailed role description line.').join('\n'),
    'skillsRequired': skills,
    'status': 'active',
    'postedAt': DateTime(2026, 12, 1).toIso8601String(),
  }, documentId: id);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Related Jobs does not re-subscribe streams or flash spinner on scroll or candidate updates',
    (tester) async {
      final currentJob = _makeJob(
        id: 'job_current',
        roleName: 'Flutter Engineer',
        companyId: 'comp_1',
        companyName: 'Acme Tech',
      );
      final relJob1 = _makeJob(
        id: 'job_rel_1',
        roleName: 'Flutter Engineer',
        companyId: 'comp_1',
        companyName: 'Acme Tech',
      );
      final relJob2 = _makeJob(
        id: 'job_rel_2',
        roleName: 'Mobile Developer',
        companyId: 'comp_2',
        companyName: 'Beta Labs',
      );
      final relJob3 = _makeJob(
        id: 'job_rel_3',
        roleName: 'Dart Engineer',
        companyId: 'comp_3',
        companyName: 'Gamma Apps',
      );

      final fakeJobRepo = _TrackingJobRepository(
        jobs: [currentJob, relJob1, relJob2, relJob3],
        applications: [
          JobApplicationModel(
            applicationId: 'job_rel_2_cand_1',
            jobId: 'job_rel_2',
            companyId: 'comp_2',
            candidateId: 'cand_1',
            resumeUrl: '',
            coverLetter: '',
            applicationStatus: 'applied',
            appliedAt: DateTime(2026, 12, 1),
            source: 'app',
          ),
        ],
      );

      final fakeAssessmentRepo = _TrackingAssessmentRepository(
        results: [
          AssessmentResult(
            id: 'res_1',
            candidateId: 'cand_1',
            skill: 'Flutter',
            questions: [],
            userAnswers: [],
            score: 9,
            totalQuestions: 10,
            completedAt: DateTime(2026, 12, 1),
            proficiencyLevel: 'Expert',
            difficulty: 'Medium',
          ),
        ],
      );

      final candidateController = StreamController<CandidateModel?>.broadcast();
      addTearDown(candidateController.close);

      final baseCandidate = CandidateModel(
        uid: 'cand_1',
        email: 'cand@talentbay.test',
        firstName: 'Ashiq',
        lastName: 'K',
        createdAt: DateTime(2026, 11, 1),
        lastUpdated: DateTime(2026, 12, 1),
        isPremium: false,
        subscriptionStatus: 'none',
        hasUsedTrial: false,
        savedJobIds: const [],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            jobRepositoryProvider.overrideWithValue(fakeJobRepo),
            assessmentRepositoryProvider.overrideWithValue(fakeAssessmentRepo),
            candidateControllerProvider.overrideWith(
              () => _TestCandidateController(candidateController.stream),
            ),
          ],
          child: MaterialApp(
            home: JobDetailsScreen(jobId: currentJob.jobId, job: currentJob),
          ),
        ),
      );

      candidateController.add(baseCandidate);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(fakeJobRepo.getJobsStreamCallCount, equals(1));
      expect(fakeJobRepo.getCandidateApplicationsCallCount, equals(1));
      expect(fakeAssessmentRepo.getCandidateAssessmentsCallCount, equals(1));

      // Scroll down toward the Related Jobs section at the bottom.
      final scrollable = find.byType(SingleChildScrollView);
      expect(scrollable, findsOneWidget);

      await tester.drag(scrollable, const Offset(0, -400));
      await tester.pump();
      await tester.drag(scrollable, const Offset(0, -400));
      await tester.pump();

      expect(find.text('RELATED JOBS'), findsOneWidget);
      expect(find.text('Beta Labs'), findsOneWidget);
      expect(find.text('Gamma Apps'), findsOneWidget);
      expect(find.text('APPLIED'), findsOneWidget);

      // Emit a candidate update (e.g., saving a job) while scrolled to Related Jobs.
      candidateController.add(
        baseCandidate.copyWith(savedJobIds: const ['job_rel_1']),
      );
      await tester.pump();

      // Stream subscriptions must not reset or re-subscribe, and no waiting spinner should appear.
      expect(fakeJobRepo.getJobsStreamCallCount, equals(1));
      expect(fakeJobRepo.getCandidateApplicationsCallCount, equals(1));
      expect(fakeAssessmentRepo.getCandidateAssessmentsCallCount, equals(1));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Beta Labs'), findsOneWidget);
    },
  );

  testWidgets(
    'JobDetailsScreen caches getJob Future when opened by jobId without job object',
    (tester) async {
      final job = _makeJob(
        id: 'job_deep_1',
        roleName: 'Backend Engineer',
        companyId: 'comp_9',
        companyName: 'Delta Corp',
      );
      final fakeJobRepo = _TrackingJobRepository(jobs: [job], applications: []);
      final fakeAssessmentRepo = _TrackingAssessmentRepository(results: []);
      final candidateController = StreamController<CandidateModel?>.broadcast();
      addTearDown(candidateController.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            jobRepositoryProvider.overrideWithValue(fakeJobRepo),
            assessmentRepositoryProvider.overrideWithValue(fakeAssessmentRepo),
            candidateControllerProvider.overrideWith(
              () => _TestCandidateController(candidateController.stream),
            ),
          ],
          child: MaterialApp(
            home: JobDetailsScreen(jobId: job.jobId),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      candidateController.add(
        CandidateModel(
          uid: 'cand_2',
          email: 'cand2@talentbay.test',
          firstName: 'Rose',
          lastName: 'B',
          createdAt: DateTime(2026, 11, 1),
          lastUpdated: DateTime(2026, 12, 1),
          isPremium: false,
          subscriptionStatus: 'none',
          hasUsedTrial: false,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(fakeJobRepo.getJobCallCount, equals(1));
      expect(fakeJobRepo.getJobsStreamCallCount, equals(1));
      expect(find.text('No related jobs currently available.'), findsOneWidget);
    },
  );
}
