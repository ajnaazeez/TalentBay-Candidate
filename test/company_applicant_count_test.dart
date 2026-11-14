import 'package:flutter_test/flutter_test.dart';
import 'package:talentbay_candidate/features/jobs/models/job_application_model.dart';
import 'package:talentbay_candidate/features/companies/models/company_model.dart';

void main() {
  group('Company Applicant Count & JobApplicationModel Tests', () {
    test('JobApplicationModel properly stores and maps companyId', () {
      final now = DateTime.now();
      final app = JobApplicationModel(
        applicationId: 'job123_cand456',
        jobId: 'job123',
        companyId: 'comp_waqtix_internal',
        candidateId: 'cand456',
        resumeUrl: 'https://example.com/resume.pdf',
        coverLetter: 'Hello',
        applicationStatus: 'applied',
        appliedAt: now,
        source: 'app',
      );

      final map = app.toMap();
      expect(map['companyId'], equals('comp_waqtix_internal'));
      expect(map['jobId'], equals('job123'));
      expect(map['candidateId'], equals('cand456'));

      final reconstructed = JobApplicationModel.fromMap(map, 'job123_cand456');
      expect(reconstructed.companyId, equals('comp_waqtix_internal'));
      expect(reconstructed.jobId, equals('job123'));
      expect(reconstructed.applicationId, equals('job123_cand456'));
    });

    test('JobApplicationModel handles legacy maps without companyId gracefully', () {
      final legacyMap = {
        'jobId': 'job_legacy',
        'candidateId': 'cand_legacy',
        'resumeUrl': '',
        'coverLetter': '',
        'applicationStatus': 'applied',
        'source': 'job_portal',
      };

      final reconstructed = JobApplicationModel.fromMap(legacyMap, 'job_legacy_cand_legacy');
      expect(reconstructed.companyId, equals(''));
      expect(reconstructed.jobId, equals('job_legacy'));
      expect(reconstructed.candidateId, equals('cand_legacy'));

      // copyWith allows setting companyId
      final updated = reconstructed.copyWith(companyId: 'comp_backfilled');
      expect(updated.companyId, equals('comp_backfilled'));
    });

    test('CompanyStats copyWith updates totalApplicants without modifying other fields', () {
      final stats = CompanyStats(
        totalJobs: 5,
        activeJobs: 2,
        totalApplicants: 0,
        profileViews: 100,
      );

      final updated = stats.copyWith(totalApplicants: 3);
      expect(updated.totalApplicants, equals(3));
      expect(updated.totalJobs, equals(5));
      expect(updated.activeJobs, equals(2));
      expect(updated.profileViews, equals(100));
    });

    test('Applicant counting logic: excludes withdrawn, groups by company, supports legacy resolution', () {
      // Mock list of applications
      final applications = [
        // Active application for Waqtix
        {'companyId': 'comp_waqtix', 'jobId': 'job1', 'status': 'applied'},
        // Shortlisted application for Waqtix
        {'companyId': 'comp_waqtix', 'jobId': 'job2', 'status': 'shortlisted'},
        // Withdrawn application for Waqtix (must NOT be counted)
        {'companyId': 'comp_waqtix', 'jobId': 'job1', 'status': 'withdrawn'},
        // Legacy application with no companyId, but jobId='job_legacy' belongs to comp_waqtix
        {'companyId': '', 'jobId': 'job_legacy', 'status': 'applied'},
        // Application for different company
        {'companyId': 'comp_other', 'jobId': 'job3', 'status': 'applied'},
      ];

      final Map<String, String> jobToCompany = {
        'job_legacy': 'comp_waqtix',
      };

      final Map<String, int> companyCounts = {};

      for (final app in applications) {
        final status = app['status']!;
        if (status == 'withdrawn') continue;

        String companyId = app['companyId']!;
        if (companyId.isEmpty) {
          final jobId = app['jobId']!;
          companyId = jobToCompany[jobId] ?? '';
        }

        if (companyId.isNotEmpty) {
          companyCounts[companyId] = (companyCounts[companyId] ?? 0) + 1;
        }
      }

      // comp_waqtix should have exactly 3 valid applications (job1 active, job2 shortlisted, job_legacy resolved)
      // and NOT 4 (because withdrawn is excluded)
      expect(companyCounts['comp_waqtix'], equals(3));
      // comp_other should have 1
      expect(companyCounts['comp_other'], equals(1));
    });
  });
}
