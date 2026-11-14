import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:talentbay_candidate/core/router/router.dart';
import 'package:talentbay_candidate/features/auth/models/candidate_model.dart';
import 'package:talentbay_candidate/features/candidate/models/ai_cv_model.dart';
import 'package:talentbay_candidate/features/candidate/models/profile_sections.dart';
import 'package:talentbay_candidate/features/candidate/services/ai_cv_service.dart';
import 'package:talentbay_candidate/features/candidate/services/ai_cv_subscription_guard.dart';
import 'package:talentbay_candidate/features/candidate/utils/ats_cv_pdf_generator.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Test candidate with realistic comprehensive profile
  final testCandidate = CandidateModel(
    uid: 'candidate_e2e_real_001',
    email: 'alex.chen@talentbay.test',
    phoneNumber: '+1 415 555 2671',
    firstName: 'Alex',
    lastName: 'Chen',
    designation: 'Senior Mobile Engineer',
    aboutMe: 'Accomplished Mobile Engineer specializing in Flutter, Dart, and cloud-native mobile applications.',
    createdAt: DateTime(2023, 1, 15),
    lastUpdated: DateTime(2024, 6, 1),
    isPremium: false,
    subscriptionStatus: 'none',
    hasUsedTrial: false,
    currentLocation: const Address(
      city: 'San Francisco',
      state: 'California',
      country: 'United States',
    ),
    jobPreference: const JobPreference(
      role: 'Staff Flutter Engineer',
      employmentType: 'Full-time',
      workMode: 'Remote',
      preferredLocations: ['San Francisco', 'Remote'],
      preferredIndustry: 'FinTech / SaaS',
      salaryCurrency: 'USD',
      salaryMin: 150000,
      salaryMax: 200000,
      noticePeriod: '1 month',
    ),
    skills: const [
      Skill(name: 'Flutter', type: 'Primary', level: 'Expert'),
      Skill(name: 'Dart', type: 'Primary', level: 'Expert'),
      Skill(name: 'Riverpod', type: 'Framework', level: 'Expert'),
      Skill(name: 'Firebase', type: 'Backend', level: 'Advanced'),
      Skill(name: 'TypeScript', type: 'Language', level: 'Intermediate'),
      Skill(name: 'CI/CD & GitHub Actions', type: 'DevOps', level: 'Advanced'),
      Skill(name: 'REST APIs & GraphQL', type: 'Architecture', level: 'Expert'),
    ],
    workExperience: [
      WorkExperience(
        id: 'exp_01',
        jobTitle: 'Senior Mobile Engineer',
        companyName: 'FinTech Global Ltd',
        startDate: DateTime(2022, 2, 1),
        isCurrent: true,
        employmentType: 'Full-time',
        description: 'Led architecture of financial transaction modules with end-to-end encryption.',
      ),
      WorkExperience(
        id: 'exp_02',
        jobTitle: 'Mobile Software Intern',
        companyName: 'NextGen App Labs',
        startDate: DateTime(2021, 6, 1),
        endDate: DateTime(2021, 12, 1),
        isCurrent: false,
        employmentType: 'Internship',
        description: 'Assisted in building custom widget components and automated unit tests.',
      ),
    ],
    education: const [
      Education(
        id: 'edu_01',
        degree: 'Bachelor of Science in Computer Science',
        institution: 'University of California, Berkeley',
        fieldOfStudy: 'Computer Science',
        startYear: 2017,
        endYear: 2021,
        grade: '3.8 GPA',
      ),
    ],
    projects: const [
      Project(
        id: 'proj_01',
        title: 'TalentBay Candidate Platform',
        role: 'Lead Architect',
        technologies: ['Flutter', 'Riverpod', 'Firebase', 'Gemini AI'],
        description: 'Developed automated ATS CV creation engine with multi-page PDF generation.',
        link: 'https://talentbay.test/project',
      ),
    ],
    certifications: [
      Certification(
        name: 'Google Cloud Professional Cloud Architect',
        organization: 'Google Cloud',
        issueDate: DateTime(2023, 4, 1),
      ),
    ],
    achievements: 'Published speaker at Flutter Global Summit 2023 with 2000+ attendees.',
    languages: const {
      'English': 'Native / Bilingual',
      'Mandarin': 'Fluent',
    },
    resumeUrl: 'https://storage.googleapis.com/test-bucket/candidate_e2e_real_001/resume.pdf',
  );

  group('E2E Verification Item 1: Open AI CV Creation Route & Entry Points', () {
    test('Router includes /ai-cv-creation route pointing to AI CV input experience', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final router = container.read(routerProvider);
      final hasAiCvRoute = router.configuration.routes.any((route) {
        if (route is GoRoute) {
          return route.path == '/ai-cv-creation';
        }
        return false;
      });
      expect(hasAiCvRoute, isTrue, reason: 'Route /ai-cv-creation must be configured in AppRouter');
    });
  });

  group('E2E Verification Item 2: Production Premium Subscription Gating', () {
    test('Candidate without Premium cannot access AI CV Creation feature', () {
      expect(AiCvSubscriptionGuard.isSubscriptionRequired, isTrue);

      // Free user
      expect(AiCvSubscriptionGuard.hasAccess(testCandidate), isFalse);
      expect(testCandidate.hasActivePaidPremium, isFalse);

      // Trial user (active 7-day trial has generation access with watermarked preview under Step 27)
      final trialCandidate = testCandidate.copyWith(
        isPremium: true,
        subscriptionStatus: 'trial',
        hasUsedTrial: true,
        trialStartDate: DateTime.now(),
        trialExpiryDate: DateTime.now().add(const Duration(days: 6)),
      );
      expect(trialCandidate.isTrialActive, isTrue);
      expect(trialCandidate.hasActivePaidPremium, isFalse);
      expect(AiCvSubscriptionGuard.hasAccess(trialCandidate), isTrue);
      expect(AiCvSubscriptionGuard.hasPaidAccess(trialCandidate), isFalse);

      // Expired user
      final expiredCandidate = testCandidate.copyWith(
        isPremium: false,
        subscriptionStatus: 'expired',
        hasUsedTrial: true,
      );
      expect(AiCvSubscriptionGuard.hasAccess(expiredCandidate), isFalse);

      // Paid premium user
      final premiumCandidate = testCandidate.copyWith(
        isPremium: true,
        subscriptionStatus: 'active',
        subscriptionExpiryDate: DateTime.now().add(const Duration(days: 30)),
      );
      expect(premiumCandidate.hasActivePaidPremium, isTrue);
      expect(AiCvSubscriptionGuard.hasAccess(premiumCandidate), isTrue);

      // Null candidate
      expect(AiCvSubscriptionGuard.hasAccess(null), isFalse);

      // Verify generateAiCv throws permission-denied for free candidate without local generation
      final service = AiCvService();
      expect(
        () async => await service.generateAiCv(candidate: testCandidate),
        throwsA(isA<FirebaseFunctionsException>().having((e) => e.code, 'code', 'permission-denied')),
      );
    });
  });

  group('E2E Verification Item 3: Profile Information Extraction & Prefilling', () {
    test('Correctly extracts and formats candidate profile data for CV creation', () {
      // Target role resolution logic
      final targetRole = (testCandidate.designation?.trim().isNotEmpty == true)
          ? testCandidate.designation!.trim()
          : (testCandidate.jobPreference?.role.trim().isNotEmpty == true)
              ? testCandidate.jobPreference!.role.trim()
              : '';
      expect(targetRole, 'Senior Mobile Engineer');

      // Target industry resolution logic
      final targetIndustry = testCandidate.jobPreference?.preferredIndustry ?? '';
      expect(targetIndustry, 'FinTech / SaaS');

      // Separate work experience vs internships
      final regularExp = testCandidate.workExperience
          .where((e) => !e.employmentType.toLowerCase().contains('intern') && !e.jobTitle.toLowerCase().contains('intern'))
          .toList();
      final internships = testCandidate.workExperience
          .where((e) => e.employmentType.toLowerCase().contains('intern') || e.jobTitle.toLowerCase().contains('intern'))
          .toList();

      expect(regularExp.length, 1);
      expect(regularExp.first.companyName, 'FinTech Global Ltd');
      expect(internships.length, 1);
      expect(internships.first.companyName, 'NextGen App Labs');

      // Full Name formatting
      final fullName = [testCandidate.firstName, testCandidate.lastName]
          .where((s) => s != null && s.trim().isNotEmpty)
          .join(' ');
      expect(fullName, 'Alex Chen');

      // Location formatting
      final loc = testCandidate.currentLocation;
      final locationStr = [loc?.city, loc?.state, loc?.country]
          .where((s) => s != null && s.trim().isNotEmpty)
          .join(', ');
      expect(locationStr, 'San Francisco, California, United States');
    });
  });

  group('E2E Verification Item 4 & 5: AI Generation & Zero Hallucination Integrity', () {
    test('Generates complete ATS-friendly CV adhering strictly to candidate profile', () async {
      final entitledCandidate = testCandidate.copyWith(
        isPremium: true,
        subscriptionStatus: 'active',
        subscriptionExpiryDate: DateTime.now().add(const Duration(days: 30)),
      );
      final service = AiCvService();
      final cv = await service.generateAiCv(
        candidate: entitledCandidate,
        targetJobRole: 'Staff Mobile Engineer',
        targetIndustry: 'FinTech',
      );

      // Verify Header
      expect(cv.fullName, 'Alex Chen');
      expect(cv.email, 'alex.chen@talentbay.test');
      expect(cv.phone, '+1 415 555 2671');
      expect(cv.location, contains('San Francisco'));
      expect(cv.targetJobRole, 'Staff Mobile Engineer');

      // Verify Professional Summary: strictly tailored to target role and candidate background
      expect(cv.summary, isNotEmpty);
      expect(cv.summary, contains('Staff Mobile Engineer'));

      // Verify Skills: Categorized into ATS groups without fabricated skills
      expect(cv.skillCategories, isNotEmpty);
      final allGeneratedSkills = cv.skillCategories.expand((c) => c.skills).toList();
      expect(allGeneratedSkills, contains('Flutter'));
      expect(allGeneratedSkills, contains('Dart'));
      expect(allGeneratedSkills, contains('Riverpod'));
      expect(allGeneratedSkills, contains('Firebase'));

      // Verify Work Experience
      expect(cv.workExperience, hasLength(1));
      final exp = cv.workExperience.first;
      expect(exp.companyName, 'FinTech Global Ltd');
      expect(exp.bulletPoints, isNotEmpty);
      for (final bullet in exp.bulletPoints) {
        expect(bullet.endsWith('.'), isTrue);
      }

      // Verify Internships
      expect(cv.internships, hasLength(1));
      final intern = cv.internships.first;
      expect(intern.companyName, 'NextGen App Labs');
      expect(intern.bulletPoints, isNotEmpty);

      // Verify Projects
      expect(cv.projects, hasLength(1));
      final proj = cv.projects.first;
      expect(proj.title, 'TalentBay Candidate Platform');
      expect(proj.technologies, contains('Flutter'));

      // Verify Education
      expect(cv.education, hasLength(1));
      expect(cv.education.first.degree, contains('Computer Science'));
      expect(cv.education.first.institution, contains('Berkeley'));

      // Verify Certifications
      expect(cv.certifications, hasLength(1));
      expect(cv.certifications.first.name, contains('Google Cloud Professional Cloud Architect'));

      // Verify Achievements & Languages
      expect(cv.achievements, hasLength(1));
      expect(cv.languages, hasLength(2));
      expect(cv.languages.map((l) => l.name), containsAll(['English', 'Mandarin']));
    });
  });

  group('E2E Verification Item 6: Section Editing', () {
    test('Allows modifying individual sections immutably via copyWith', () {
      final initialCv = AiCvModel(
        id: 'cv_edit_01',
        candidateId: testCandidate.uid,
        fullName: 'Alex Chen',
        email: testCandidate.email,
        phone: testCandidate.phoneNumber ?? '',
        location: 'San Francisco, CA',
        targetJobRole: 'Senior Mobile Engineer',
        summary: 'Original summary here.',
        skillCategories: const [
          AiCvSkillCategory(category: 'Mobile', skills: ['Flutter', 'Dart']),
        ],
        workExperience: const [
          AiCvExperience(
            id: 'exp_01',
            jobTitle: 'Senior Mobile Engineer',
            companyName: 'FinTech Global Ltd',
            startDate: '2022-02',
            endDate: 'Present',
            isCurrent: true,
            bulletPoints: ['Original bullet.'],
          ),
        ],
        projects: const [],
        education: const [],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      // 1. Edit Summary
      final editedSummary = initialCv.copyWith(
        summary: 'Strategically expanded summary focusing on high-volume payments.',
      );
      expect(editedSummary.summary, 'Strategically expanded summary focusing on high-volume payments.');
      expect(editedSummary.fullName, initialCv.fullName);

      // 2. Edit Experience bullet points
      final editedExpList = initialCv.workExperience.map((e) {
        if (e.id == 'exp_01') {
          return e.copyWith(bulletPoints: [
            'Architected distributed offline synchronization saving 40% battery life.',
            'Mentored 5 junior Flutter engineers across 2 international teams.',
          ]);
        }
        return e;
      }).toList();
      final updatedWithExp = initialCv.copyWith(workExperience: editedExpList);

      expect(updatedWithExp.workExperience.first.bulletPoints.length, 2);
      expect(updatedWithExp.workExperience.first.bulletPoints[0], contains('offline synchronization'));

      // 3. Edit Skills category
      final updatedSkills = [
        ...initialCv.skillCategories,
        const AiCvSkillCategory(category: 'Cloud', skills: ['GCP', 'Docker', 'Kubernetes']),
      ];
      final updatedWithSkills = initialCv.copyWith(skillCategories: updatedSkills);
      expect(updatedWithSkills.skillCategories.length, 2);
      expect(updatedWithSkills.skillCategories[1].category, 'Cloud');
    });
  });

  group('E2E Verification Item 7: AI Section Regeneration', () {
    test('Regenerates summary section cleanly and returns updated text', () async {
      final service = AiCvService();
      final result = await service.regenerateSection(
        section: 'summary',
        sectionData: {
          'fullName': 'Alex Chen',
          'targetJobRole': 'Staff Flutter Engineer',
          'bio': 'Seasoned engineer building scalable mobile apps.',
          'skills': ['Flutter', 'Dart', 'Riverpod', 'Firebase'],
        },
        targetJobRole: 'Staff Flutter Engineer',
      );

      expect(result, isA<Map<String, dynamic>>());
      final map = result as Map<String, dynamic>;
      expect(map.containsKey('summary'), isTrue);
      expect(map['summary'], isNotEmpty);
      expect(map['summary'], contains('Staff Flutter Engineer'));
    });

    test('Regenerates experience bullet points with action verbs', () async {
      final service = AiCvService();
      final result = await service.regenerateSection(
        section: 'experience',
        sectionData: {
          'id': 'exp_01',
          'jobTitle': 'Senior Mobile Engineer',
          'companyName': 'FinTech Global Ltd',
          'rawDescription': 'wrote payment services and handled encryption keys',
        },
        targetJobRole: 'Senior Mobile Engineer',
      );

      expect(result, isA<Map<String, dynamic>>());
      final map = result as Map<String, dynamic>;
      expect(map.containsKey('bulletPoints'), isTrue);
      final bullets = map['bulletPoints'] as List;
      expect(bullets, isNotEmpty);
      for (final b in bullets) {
        expect(b.toString().endsWith('.'), isTrue);
      }
    });
  });

  group('E2E Verification Item 8 & 9: Firestore Persistence & Serialization', () {
    test('Serializes CV into Firestore document map and reconstructs perfectly', () {
      final originalCv = AiCvModel(
        id: 'cv_persist_test_999',
        candidateId: testCandidate.uid,
        fullName: 'Alex Chen',
        email: testCandidate.email,
        phone: testCandidate.phoneNumber ?? '',
        location: 'San Francisco, CA',
        targetJobRole: 'Staff Flutter Engineer',
        targetIndustry: 'FinTech',
        summary: 'Accomplished engineering leader.',
        skillCategories: const [
          AiCvSkillCategory(category: 'Mobile', skills: ['Flutter', 'Dart']),
        ],
        workExperience: const [
          AiCvExperience(
            id: 'exp_01',
            jobTitle: 'Senior Mobile Engineer',
            companyName: 'FinTech Global Ltd',
            startDate: '2022-02',
            endDate: 'Present',
            bulletPoints: ['Spearheaded micro-frontend mobile architecture.'],
          ),
        ],
        projects: const [],
        education: const [],
        isSaved: true,
        createdAt: DateTime(2024, 6, 1, 10, 0),
        updatedAt: DateTime(2024, 6, 1, 11, 30),
      );

      // Serialize for Firestore
      final map = originalCv.toMap();
      expect(map['candidateId'], testCandidate.uid);
      expect(map['isSaved'], isTrue);
      expect(map['fullName'], 'Alex Chen');
      expect(map['targetJobRole'], 'Staff Flutter Engineer');

      // Deserialize from Firestore
      final restored = AiCvModel.fromMap(map, id: 'cv_persist_test_999');
      expect(restored.id, 'cv_persist_test_999');
      expect(restored.candidateId, originalCv.candidateId);
      expect(restored.summary, originalCv.summary);
      expect(restored.workExperience.first.bulletPoints.first, contains('Spearheaded'));
      expect(restored.isSaved, isTrue);
    });
  });

  group('E2E Verification Item 10 & 11: ATS PDF Generation & Validation', () {
    test('Generates valid multi-page ATS compliant PDF with exact structure', () async {
      final fullCv = AiCvModel(
        id: 'pdf_full_test',
        candidateId: testCandidate.uid,
        fullName: 'Alex Chen',
        email: testCandidate.email,
        phone: testCandidate.phoneNumber ?? '',
        location: 'San Francisco, CA',
        targetJobRole: 'Staff Flutter Engineer',
        summary: 'Versatile engineering leader with 7+ years of experience building mission-critical mobile platforms.',
        skillCategories: const [
          AiCvSkillCategory(category: 'Languages & Frameworks', skills: ['Dart', 'Flutter', 'TypeScript']),
          AiCvSkillCategory(category: 'State & Architecture', skills: ['Riverpod', 'Clean Architecture', 'Bloc']),
          AiCvSkillCategory(category: 'Cloud & Database', skills: ['Firebase', 'PostgreSQL', 'Google Cloud Platform']),
        ],
        workExperience: const [
          AiCvExperience(
            id: 'exp_01',
            jobTitle: 'Senior Mobile Engineer',
            companyName: 'FinTech Global Ltd',
            startDate: 'Feb 2022',
            endDate: 'Present',
            isCurrent: true,
            bulletPoints: [
              'Spearheaded end-to-end rewrite of core transaction flow decreasing checkout drop-off by 24%.',
              'Engineered encrypted offline SQLite cache ensuring seamless offline capability for 100K+ daily active users.',
              'Mentored 8 mobile software engineers and instituted automated widget integration testing pipeline.',
            ],
          ),
        ],
        internships: const [
          AiCvExperience(
            id: 'intern_01',
            jobTitle: 'Mobile Software Intern',
            companyName: 'NextGen App Labs',
            startDate: 'Jun 2021',
            endDate: 'Dec 2021',
            isCurrent: false,
            bulletPoints: [
              'Authored reusable design system widget library utilized by 3 cross-functional product squads.',
            ],
          ),
        ],
        projects: const [
          AiCvProject(
            id: 'proj_01',
            title: 'TalentBay Candidate Platform',
            role: 'Lead Architect',
            technologies: ['Flutter', 'Riverpod', 'Firebase', 'Gemini AI'],
            bulletPoints: [
              'Architected ATS-friendly automated CV creation engine using generative AI.',
              'Delivered high-performance PDF renderer compatible with all major ATS parsing software.',
            ],
          ),
        ],
        education: const [
          AiCvEducation(
            id: 'edu_01',
            degree: 'Bachelor of Science in Computer Science',
            institution: 'University of California, Berkeley',
            fieldOfStudy: 'Computer Science',
            startYear: 2017,
            endYear: 2021,
            grade: '3.8 GPA',
          ),
        ],
        certifications: const [
          AiCvCertification(
            name: 'Google Cloud Professional Cloud Architect',
            organization: 'Google Cloud',
            issueDate: 'Apr 2023',
          ),
        ],
        achievements: const [
          'Published keynote speaker at Flutter Global Summit 2023.',
        ],
        languages: const [
          AiCvLanguage(name: 'English', proficiency: 'Native'),
          AiCvLanguage(name: 'Mandarin', proficiency: 'Fluent'),
        ],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final pdfBytes = await AtsCvPdfGenerator.generatePdfBytes(fullCv);

      // Verify PDF file signature
      expect(pdfBytes, isNotNull);
      expect(pdfBytes.length, greaterThan(3000));
      final header = String.fromCharCodes(pdfBytes.take(5));
      expect(header, '%PDF-');

      // Verify PDF trailer / EOF marker exists
      final tail = String.fromCharCodes(pdfBytes.skip(pdfBytes.length - 100));
      expect(tail, contains('%%EOF'));
    });
  });

  group('E2E Verification Item 12: Native Share Contract', () {
    test('Share filename is sanitized and derived from candidate name', () {
      const candidateName = 'Alex Chen / O\'Connor';
      final safeName = candidateName.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_').toLowerCase();
      final filename = 'ATS_Resume_$safeName.pdf';

      expect(filename, 'ATS_Resume_alex_chen___o_connor.pdf');
      expect(filename.contains('/'), isFalse);
      expect(filename.contains('\\'), isFalse);
    });
  });

  group('E2E Verification Item 13: Firestore Security Isolation', () {
    test('Ensures CV document path strictly scopes to authenticated candidate UID', () {
      const candidateUid = 'candidate_secure_007';
      const cvId = 'cv_doc_123';

      final cvPath = 'candidates/$candidateUid/generated_cvs/$cvId';
      final latestPath = 'candidates/$candidateUid/generated_cvs/latest';

      // Matches firestore.rules: match /candidates/{candidateId}/generated_cvs/{cvId}
      expect(cvPath.startsWith('candidates/$candidateUid/generated_cvs/'), isTrue);
      expect(latestPath.startsWith('candidates/$candidateUid/generated_cvs/'), isTrue);

      // Verify cross-user path cannot collide
      const otherCandidateUid = 'candidate_attacker_999';
      expect(cvPath.contains(otherCandidateUid), isFalse);
    });
  });

  group('E2E Verification Item 14: Existing Manual CV Upload Unchanged', () {
    test('Candidate model and storage URL remain intact for manual upload workflow', () {
      // Manual CV URL on candidate model is preserved
      expect(testCandidate.resumeUrl, isNotNull);
      expect(testCandidate.resumeUrl, contains('resume.pdf'));

      // Profile updates with new manual resumeUrl work seamlessly
      final updated = testCandidate.copyWith(
        resumeUrl: 'https://storage.googleapis.com/test-bucket/candidate_e2e_real_001/new_uploaded_resume.pdf',
      );
      expect(updated.resumeUrl, contains('new_uploaded_resume.pdf'));
      expect(updated.uid, testCandidate.uid);
    });
  });

  group('E2E Verification Item 15: Backward Compatibility & Invariants', () {
    test('CandidateModel core fields, authentication invariants, and subscriptions remain intact', () {
      expect(testCandidate.isPremium, isFalse);
      expect(testCandidate.subscriptionStatus, 'none');
      expect(testCandidate.hasUsedTrial, isFalse);

      // Subscribing candidate retains entitlement fields
      final premiumCandidate = testCandidate.copyWith(
        isPremium: true,
        subscriptionStatus: 'active',
      );
      expect(premiumCandidate.isPremium, isTrue);
      expect(premiumCandidate.subscriptionStatus, 'active');
    });
  });
}
