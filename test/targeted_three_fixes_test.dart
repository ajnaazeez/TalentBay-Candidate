import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talentbay_candidate/features/assessment/models/assessment_model.dart';
import 'package:talentbay_candidate/features/assessment/repositories/assessment_repository.dart';
import 'package:talentbay_candidate/features/assessment/views/career_readiness_screen.dart';
import 'package:talentbay_candidate/features/auth/models/candidate_model.dart';
import 'package:talentbay_candidate/features/candidate/controllers/candidate_controller.dart';
import 'package:talentbay_candidate/features/candidate/models/ai_cv_model.dart';
import 'package:talentbay_candidate/features/candidate/views/ai_cv/ai_cv_preview_screen.dart';

class _FakeCandidateController extends CandidateController {
  final CandidateModel candidate;
  _FakeCandidateController(this.candidate);

  @override
  Stream<CandidateModel?> build() => Stream.value(candidate);
}

class _ErrorAssessmentRepo extends Fake implements AssessmentRepository {
  @override
  Stream<List<AssessmentResult>> getCandidateAssessments(String candidateId) {
    return Stream.error(Exception('Simulated Firestore error'));
  }
}

class _EmptyAssessmentRepo extends Fake implements AssessmentRepository {
  @override
  Stream<List<AssessmentResult>> getCandidateAssessments(String candidateId) {
    return Stream.value(const <AssessmentResult>[]);
  }
}

CandidateModel _paidCandidate() {
  return CandidateModel(
    uid: 'cand_test_001',
    email: 'cand@talentbay.test',
    phoneNumber: '+919876543210',
    firstName: 'Asha',
    lastName: 'Rao',
    createdAt: DateTime(2026, 10, 1),
    lastUpdated: DateTime(2026, 12, 1),
    isPremium: true,
    subscriptionPlanId: 'monthly_399',
    subscriptionStatus: 'active',
    subscriptionExpiryDate: DateTime.now().add(const Duration(days: 30)),
  );
}

void main() {
  group('Fix 1: AI CV preserves all nested Cloud Functions profile sections', () {
    test('AiCvModel.fromMap parses nested Map<Object?, Object?> items from Cloud Functions', () {
      // Simulate StandardMessageCodec Maps returned by cloud_functions on iOS/Android
      final rawFromPlatformChannel = <String, dynamic>{
        'fullName': 'Asha Rao',
        'email': 'cand@talentbay.test',
        'phone': '+919876543210',
        'location': 'Bengaluru, Karnataka, India',
        'targetJobRole': 'Senior Flutter Developer',
        'summary': 'Experienced mobile engineer building cross-platform apps.',
        'skillCategories': <Object?>[
          <Object?, Object?>{
            'category': 'Mobile & Frameworks',
            'skills': <Object?>['Flutter', 'Dart', 'Firebase'],
          },
        ],
        'workExperience': <Object?>[
          <Object?, Object?>{
            'id': 'exp_1',
            'jobTitle': 'Software Engineer',
            'companyName': 'Acme Tech',
            'employmentType': 'Full-time',
            'startDate': 'Jan 2023',
            'endDate': 'Present',
            'isCurrent': true,
            'bulletPoints': <Object?>['Engineered core mobile features.'],
          },
        ],
        'internships': <Object?>[
          <Object?, Object?>{
            'id': 'int_1',
            'jobTitle': 'Flutter Intern',
            'companyName': 'StartLabs',
            'startDate': 'Jun 2022',
            'endDate': 'Dec 2022',
            'isCurrent': false,
            'bulletPoints': <Object?>['Built responsive UI flows.'],
          },
        ],
        'projects': <Object?>[
          <Object?, Object?>{
            'id': 'proj_1',
            'title': 'TalentBay App',
            'role': 'Lead Developer',
            'technologies': <Object?>['Flutter', 'Riverpod'],
            'link': 'https://example.com',
            'bulletPoints': <Object?>['Delivered end-to-end hiring platform.'],
          },
        ],
        'education': <Object?>[
          <Object?, Object?>{
            'id': 'edu_1',
            'degree': 'B.Tech',
            'institution': 'NIT Bengaluru',
            'fieldOfStudy': 'Computer Science',
            'startYear': 2018,
            'endYear': 2022,
            'grade': '8.9 CGPA',
          },
        ],
        'certifications': <Object?>[
          <Object?, Object?>{
            'name': 'Associate Cloud Engineer',
            'organization': 'Google Cloud',
            'issueDate': 'May 2024',
            'credentialUrl': '',
          },
        ],
        'achievements': <Object?>['Winner, National App Hackathon 2023'],
        'languages': <Object?, Object?>{
          'English': 'Fluent',
          'Hindi': 'Native',
        },
      };

      final model = AiCvModel.fromMap(rawFromPlatformChannel, id: 'cv_1');

      expect(model.fullName, 'Asha Rao');
      expect(model.email, 'cand@talentbay.test');
      expect(model.phone, '+919876543210');
      expect(model.location, 'Bengaluru, Karnataka, India');
      expect(model.skillCategories, hasLength(1));
      expect(model.skillCategories.first.skills, ['Flutter', 'Dart', 'Firebase']);
      expect(model.workExperience, hasLength(1));
      expect(model.workExperience.first.companyName, 'Acme Tech');
      expect(model.internships, hasLength(1));
      expect(model.internships.first.jobTitle, 'Flutter Intern');
      expect(model.projects, hasLength(1));
      expect(model.projects.first.title, 'TalentBay App');
      expect(model.education, hasLength(1));
      expect(model.education.first.institution, 'NIT Bengaluru');
      expect(model.certifications, hasLength(1));
      expect(model.certifications.first.name, 'Associate Cloud Engineer');
      expect(model.achievements, ['Winner, National App Hackathon 2023']);
      expect(model.languages, hasLength(2));
    });

    testWidgets('AiCvPreviewScreen Interactive Editor renders all parsed sections immediately', (tester) async {
      final cv = AiCvModel.fromMap(<String, dynamic>{
        'fullName': 'Asha Rao',
        'email': 'cand@talentbay.test',
        'phone': '+919876543210',
        'location': 'Bengaluru',
        'targetJobRole': 'Flutter Developer',
        'summary': 'Experienced mobile engineer.',
        'skillCategories': <Object?>[
          <Object?, Object?>{
            'category': 'Languages',
            'skills': <Object?>['Dart', 'Flutter'],
          },
        ],
        'workExperience': <Object?>[
          <Object?, Object?>{
            'id': 'exp_1',
            'jobTitle': 'Software Engineer',
            'companyName': 'Acme Tech',
            'startDate': 'Jan 2023',
            'endDate': 'Present',
            'isCurrent': true,
            'bulletPoints': <Object?>['Built scalable apps.'],
          },
        ],
        'projects': <Object?>[
          <Object?, Object?>{
            'id': 'proj_1',
            'title': 'TalentBay App',
            'role': 'Developer',
            'technologies': <Object?>['Flutter'],
            'bulletPoints': <Object?>['Implemented core workflows.'],
          },
        ],
        'education': <Object?>[
          <Object?, Object?>{
            'id': 'edu_1',
            'degree': 'B.Tech',
            'institution': 'NIT',
            'fieldOfStudy': 'CS',
            'startYear': 2018,
            'endYear': 2022,
          },
        ],
        'certifications': <Object?>[
          <Object?, Object?>{
            'name': 'Cloud Cert',
            'organization': 'Google',
            'issueDate': '2024',
          },
        ],
        'achievements': <Object?>['Top Performer'],
        'languages': <Object?>[
          <Object?, Object?>{'name': 'English', 'proficiency': 'Fluent'},
        ],
      }, id: 'cv_ui_1');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(
              () => _FakeCandidateController(_paidCandidate()),
            ),
          ],
          child: MaterialApp(home: AiCvPreviewScreen(cv: cv)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ASHA RAO'), findsOneWidget);
      expect(find.text('TECHNICAL SKILLS'), findsOneWidget);
      expect(find.text('WORK EXPERIENCE'), findsOneWidget);
      expect(find.text('PROJECTS'), findsOneWidget);
      expect(find.text('EDUCATION'), findsOneWidget);
      expect(find.text('CERTIFICATIONS'), findsOneWidget);
      expect(find.text('HONORS & ACHIEVEMENTS'), findsOneWidget);
      expect(find.text('LANGUAGES'), findsOneWidget);
    });
  });

  group('Fix 3: Career Readiness handles empty/error assessment states cleanly', () {
    testWidgets('shows guidance prompt for entitled user with no completed assessments', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            assessmentRepositoryProvider.overrideWithValue(_EmptyAssessmentRepo()),
            candidateControllerProvider.overrideWith(
              () => _FakeCandidateController(_paidCandidate()),
            ),
          ],
          child: const MaterialApp(
            home: CareerReadinessScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Complete at least one skill assessment to generate your personalized AI career roadmap.',
        ),
        findsOneWidget,
      );
      expect(find.text('Go to Assessments'), findsOneWidget);
    });

    testWidgets('shows Retry error UI when assessment stream errors', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            assessmentRepositoryProvider.overrideWithValue(_ErrorAssessmentRepo()),
            candidateControllerProvider.overrideWith(
              () => _FakeCandidateController(_paidCandidate()),
            ),
          ],
          child: const MaterialApp(
            home: CareerReadinessScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Could not load your assessment history. Please try again.'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
    });
  });
}
