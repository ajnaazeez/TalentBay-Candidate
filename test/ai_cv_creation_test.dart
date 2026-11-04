import 'package:flutter_test/flutter_test.dart';
import 'package:talentbay_candidate/features/auth/models/candidate_model.dart';
import 'package:talentbay_candidate/features/candidate/models/ai_cv_model.dart';
import 'package:talentbay_candidate/features/candidate/models/profile_sections.dart';
import 'package:talentbay_candidate/features/candidate/services/ai_cv_service.dart';
import 'package:talentbay_candidate/features/candidate/services/ai_cv_subscription_guard.dart';
import 'package:talentbay_candidate/features/candidate/utils/ats_cv_pdf_generator.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AI CV Creation - Subscription Guard Configuration Tests', () {
    test('AI CV Creation is restricted strictly to active paid Premium subscribers', () {
      // 1. Guard global flag is enabled for production
      expect(
        AiCvSubscriptionGuard.isSubscriptionRequired,
        isTrue,
        reason: 'Production configuration requires isSubscriptionRequired == true',
      );

      // 2. Free candidate without subscription
      final freeCandidate = CandidateModel(
        uid: 'user_free_123',
        email: 'free@candidate.com',
        firstName: 'Jane',
        lastName: 'Developer',
        createdAt: DateTime.now(),
        lastUpdated: DateTime.now(),
        isPremium: false,
        subscriptionStatus: 'none',
        hasUsedTrial: false,
      );

      expect(
        AiCvSubscriptionGuard.hasAccess(freeCandidate),
        isFalse,
        reason: 'Free candidates must NOT have access to AI CV Creation',
      );
      expect(freeCandidate.hasActivePaidPremium, isFalse);

      // 3. Active 7-day trial candidate (Free trial must NOT unlock AI CV creation)
      final trialCandidate = CandidateModel(
        uid: 'user_trial_123',
        email: 'trial@candidate.com',
        createdAt: DateTime.now(),
        lastUpdated: DateTime.now(),
        isPremium: true,
        subscriptionStatus: 'trial',
        hasUsedTrial: true,
        trialStartDate: DateTime.now(),
        trialExpiryDate: DateTime.now().add(const Duration(days: 6)),
      );

      expect(
        trialCandidate.isTrialActive,
        isTrue,
        reason: 'Candidate has an active 7-day trial',
      );
      expect(
        trialCandidate.hasActivePaidPremium,
        isFalse,
        reason: 'Free trial must NOT be treated as active paid Premium',
      );
      expect(
        AiCvSubscriptionGuard.hasAccess(trialCandidate),
        isFalse,
        reason: 'Trial candidate must NOT have access to AI CV Creation',
      );

      // 4. Expired trial candidate
      final expiredTrialCandidate = CandidateModel(
        uid: 'user_expired_456',
        email: 'expired@candidate.com',
        createdAt: DateTime.now(),
        lastUpdated: DateTime.now(),
        isPremium: false,
        subscriptionStatus: 'expired',
        hasUsedTrial: true,
        trialExpiryDate: DateTime.now().subtract(const Duration(days: 2)),
      );

      expect(
        AiCvSubscriptionGuard.hasAccess(expiredTrialCandidate),
        isFalse,
        reason: 'Expired trial candidate must be restricted',
      );

      // 5. Active paid Premium subscriber
      final premiumCandidate = CandidateModel(
        uid: 'user_premium_789',
        email: 'premium@candidate.com',
        createdAt: DateTime.now(),
        lastUpdated: DateTime.now(),
        isPremium: true,
        subscriptionStatus: 'active',
        subscriptionExpiryDate: DateTime.now().add(const Duration(days: 30)),
        hasUsedTrial: true,
      );

      expect(
        premiumCandidate.hasActivePaidPremium,
        isTrue,
        reason: 'Active paid premium candidate holds verified entitlement',
      );
      expect(
        AiCvSubscriptionGuard.hasAccess(premiumCandidate),
        isTrue,
        reason: 'Active paid Premium subscriber must have full access',
      );

      // 6. Expired paid Premium subscriber
      final expiredPremiumCandidate = CandidateModel(
        uid: 'user_expired_prem',
        email: 'expiredprem@candidate.com',
        createdAt: DateTime.now(),
        lastUpdated: DateTime.now(),
        isPremium: false,
        subscriptionStatus: 'expired',
        subscriptionExpiryDate: DateTime.now().subtract(const Duration(days: 1)),
        hasUsedTrial: true,
      );

      expect(
        expiredPremiumCandidate.hasActivePaidPremium,
        isFalse,
        reason: 'Expired premium candidate must NOT hold entitlement',
      );
      expect(
        AiCvSubscriptionGuard.hasAccess(expiredPremiumCandidate),
        isFalse,
        reason: 'Expired premium subscriber must be restricted',
      );
    });
  });

  group('AiCvModel Serialization & Deserialization Tests', () {
    test('Correctly serializes and deserializes complete ATS CV model', () {
      final now = DateTime.now();
      final cv = AiCvModel(
        id: 'cv_test_001',
        candidateId: 'cand_123',
        fullName: 'Alex Morgan',
        email: 'alex@example.com',
        phone: '+91 9876543210',
        location: 'Bengaluru, Karnataka, India',
        targetJobRole: 'Senior Flutter Developer',
        targetIndustry: 'Financial Technology',
        summary: 'Experienced Senior Flutter Developer with 4+ years of expertise in architecting high-performance mobile applications.',
        skillCategories: const [
          AiCvSkillCategory(
            category: 'Programming Languages & Frameworks',
            skills: ['Dart', 'Flutter', 'TypeScript'],
          ),
          AiCvSkillCategory(
            category: 'Databases & Cloud',
            skills: ['Firebase', 'PostgreSQL', 'Google Cloud Platform'],
          ),
        ],
        workExperience: const [
          AiCvExperience(
            id: 'exp_1',
            jobTitle: 'Lead Mobile Developer',
            companyName: 'FinTech Corp',
            employmentType: 'Full-time',
            startDate: 'Jan 2022',
            endDate: 'Present',
            isCurrent: true,
            bulletPoints: [
              'Architected core payment gateway integration processing over 50,000 daily transactions.',
              'Optimized frame rendering speeds by 35% through custom state management.',
            ],
          ),
        ],
        internships: const [
          AiCvExperience(
            id: 'intern_1',
            jobTitle: 'Software Engineering Intern',
            companyName: 'Startup Lab',
            employmentType: 'Internship',
            startDate: 'Jun 2021',
            endDate: 'Dec 2021',
            isCurrent: false,
            bulletPoints: [
              'Engineered reusable UI widget library utilized across 4 internal applications.',
            ],
          ),
        ],
        projects: const [
          AiCvProject(
            id: 'proj_1',
            title: 'TalentBay Candidate App',
            role: 'Lead Mobile Engineer',
            technologies: ['Flutter', 'Riverpod', 'Firebase', 'Gemini AI'],
            link: 'https://talentbay.com',
            bulletPoints: [
              'Implemented real-time messaging with sub-100ms sync latency using Cloud Firestore.',
              'Engineered automated ATS CV generation and PDF rendering pipeline.',
            ],
          ),
        ],
        education: const [
          AiCvEducation(
            id: 'edu_1',
            degree: 'Bachelor of Technology',
            institution: 'National Institute of Technology',
            fieldOfStudy: 'Computer Science',
            startYear: 2017,
            endYear: 2021,
            grade: '8.8 CGPA',
          ),
        ],
        certifications: const [
          AiCvCertification(
            name: 'Google Cloud Certified Associate Cloud Engineer',
            organization: 'Google Cloud',
            issueDate: 'Aug 2023',
            credentialUrl: 'https://credential.net/12345',
          ),
        ],
        achievements: const [
          'First Place Winner in National Hackathon 2023 with 500+ competing teams.',
        ],
        languages: const [
          AiCvLanguage(name: 'English', proficiency: 'Fluent'),
          AiCvLanguage(name: 'Hindi', proficiency: 'Native'),
        ],
        createdAt: now,
        updatedAt: now,
        isSaved: true,
      );

      final map = cv.toMap();
      expect(map['fullName'], 'Alex Morgan');
      expect(map['targetJobRole'], 'Senior Flutter Developer');
      expect(map['isSaved'], isTrue);
      expect((map['skillCategories'] as List).length, 2);
      expect((map['workExperience'] as List).length, 1);
      expect((map['internships'] as List).length, 1);
      expect((map['projects'] as List).length, 1);
      expect((map['education'] as List).length, 1);
      expect((map['certifications'] as List).length, 1);
      expect((map['achievements'] as List).length, 1);
      expect((map['languages'] as List).length, 2);

      final parsed = AiCvModel.fromMap(map, id: 'cv_test_001');
      expect(parsed.fullName, cv.fullName);
      expect(parsed.targetJobRole, cv.targetJobRole);
      expect(parsed.summary, cv.summary);
      expect(parsed.skillCategories.first.category, 'Programming Languages & Frameworks');
      expect(parsed.skillCategories.first.skills, ['Dart', 'Flutter', 'TypeScript']);
      expect(parsed.workExperience.first.jobTitle, 'Lead Mobile Developer');
      expect(parsed.workExperience.first.bulletPoints.length, 2);
      expect(parsed.projects.first.technologies, contains('Flutter'));
      expect(parsed.education.first.degree, 'Bachelor of Technology');
      expect(parsed.isSaved, isTrue);
    });
  });

  group('AiCvService ATS Generation & Integrity Tests', () {
    test('Generates ATS CV without inventing facts, using candidates real profile data', () async {
      final candidate = CandidateModel(
        uid: 'candidate_test_999',
        email: 'candidate.ai@example.com',
        phoneNumber: '+919876500000',
        firstName: 'Sam',
        lastName: 'Vance',
        designation: 'Backend Engineer',
        aboutMe: 'Passionate developer building high scale APIs and microservices.',
        createdAt: DateTime.now(),
        lastUpdated: DateTime.now(),
        currentLocation: const Address(city: 'Pune', state: 'Maharashtra', country: 'India'),
        skills: const [
          Skill(name: 'Python', type: 'Primary', level: 'Expert'),
          Skill(name: 'Django', type: 'Primary', level: 'Expert'),
          Skill(name: 'PostgreSQL', type: 'Tool', level: 'Intermediate'),
          Skill(name: 'Docker', type: 'Tool', level: 'Intermediate'),
          Skill(name: 'Git', type: 'Tool', level: 'Expert'),
        ],
        workExperience: [
          WorkExperience(
            id: 'exp_01',
            jobTitle: 'Backend Developer',
            companyName: 'Cloud Solutions Inc',
            startDate: DateTime(2021, 3, 1),
            isCurrent: true,
            description: 'built REST APIs for internal payment orchestration and monitored latency with Prometheus.',
          ),
        ],
        education: const [
          Education(
            id: 'edu_01',
            degree: 'B.E. Information Technology',
            institution: 'Pune University',
            fieldOfStudy: 'Information Technology',
            startYear: 2017,
            endYear: 2021,
          ),
        ],
      );

      final service = AiCvService();
      final cv = await service.generateAiCv(
        candidate: candidate,
        targetJobRole: 'Senior Backend Engineer',
      );

      // Check Header
      expect(cv.fullName, 'Sam Vance');
      expect(cv.email, 'candidate.ai@example.com');
      expect(cv.phone, '+919876500000');
      expect(cv.location, contains('Pune'));
      expect(cv.targetJobRole, 'Senior Backend Engineer');

      // Check ATS Summary (tailored, includes target role and core strengths)
      expect(cv.summary, contains('Senior Backend Engineer'));

      // Check Skills Categorization
      expect(cv.skillCategories, isNotEmpty);
      final allGroupedSkills = cv.skillCategories.expand((c) => c.skills).toList();
      expect(allGroupedSkills, contains('Python'));
      expect(allGroupedSkills, contains('Django'));
      expect(allGroupedSkills, contains('PostgreSQL'));
      expect(allGroupedSkills, contains('Docker'));

      // Check Experience (action verbs applied, bullet points structured)
      expect(cv.workExperience, hasLength(1));
      final exp = cv.workExperience.first;
      expect(exp.companyName, 'Cloud Solutions Inc');
      expect(exp.jobTitle, 'Backend Developer');
      expect(exp.bulletPoints, isNotEmpty);
      for (final bullet in exp.bulletPoints) {
        expect(bullet.endsWith('.'), isTrue);
      }
    });
  });

  group('AtsCvPdfGenerator Verification Tests', () {
    test('Generates valid ATS PDF binary bytes matching standard PDF specifications', () async {
      final cv = AiCvModel(
        id: 'pdf_test_01',
        candidateId: 'uid_test',
        fullName: 'Robin Hood',
        email: 'robin@example.com',
        phone: '+1 555-0199',
        location: 'Seattle, WA, USA',
        targetJobRole: 'Full Stack Engineer',
        summary: 'Experienced Full Stack Engineer with proven success delivering scalable cloud architectures.',
        skillCategories: const [
          AiCvSkillCategory(
            category: 'Languages & Frameworks',
            skills: ['Dart', 'Flutter', 'Node.js', 'React'],
          ),
          AiCvSkillCategory(
            category: 'Databases & Tools',
            skills: ['Firebase', 'MongoDB', 'Docker', 'Git'],
          ),
        ],
        workExperience: const [
          AiCvExperience(
            id: 'exp_1',
            jobTitle: 'Software Engineer',
            companyName: 'Tech Innovations',
            startDate: 'Mar 2021',
            endDate: 'Present',
            isCurrent: true,
            bulletPoints: [
              'Engineered high-throughput REST APIs handling 1M+ weekly requests.',
              'Streamlined continuous integration and deployment pipelines using GitHub Actions.',
            ],
          ),
        ],
        education: const [
          AiCvEducation(
            id: 'edu_1',
            degree: 'B.S. in Computer Science',
            institution: 'University of Washington',
            fieldOfStudy: 'Computer Science',
            startYear: 2017,
            endYear: 2021,
          ),
        ],
        projects: const [
          AiCvProject(
            id: 'proj_1',
            title: 'ATS Resume Generator',
            role: 'Lead Architect',
            technologies: ['Flutter', 'PDF Engine', 'Gemini AI'],
            bulletPoints: [
              'Designed text-based ATS resume generator with 100% scanner compatibility.',
            ],
          ),
        ],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final pdfBytes = await AtsCvPdfGenerator.generatePdfBytes(cv);

      // Verify PDF header bytes
      expect(pdfBytes, isNotNull);
      expect(pdfBytes.length, greaterThan(1000));
      // Standard PDF magic byte sequence "%PDF-"
      final pdfMagic = String.fromCharCodes(pdfBytes.take(5));
      expect(pdfMagic, '%PDF-');
    });
  });
}

