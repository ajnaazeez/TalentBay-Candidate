import 'package:flutter_test/flutter_test.dart';
import 'package:talentbay_candidate/features/auth/models/candidate_model.dart';
import 'package:talentbay_candidate/features/candidate/models/ai_cv_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AiCv Persistence Resilience Tests', () {
    test('CandidateModel correctly serializes and deserializes latestGeneratedCv', () {
      final now = DateTime.now();
      final sampleCv = AiCvModel(
        id: 'cv_resilience_001',
        candidateId: 'cand_test_001',
        fullName: 'Ajna Aju',
        email: 'fathimaajna33@gmail.com',
        phone: '+917306420827',
        location: 'Calicut, Kerala',
        targetJobRole: 'Senior Flutter Developer',
        targetIndustry: 'Information Technology',
        summary: 'Experienced Flutter engineer.',
        skillCategories: const [
          AiCvSkillCategory(category: 'Mobile', skills: ['Flutter', 'Dart']),
        ],
        workExperience: const [],
        projects: const [],
        education: const [],
        createdAt: now,
        updatedAt: now,
        isSaved: true,
      );

      final candidate = CandidateModel(
        uid: 'cand_test_001',
        email: 'fathimaajna33@gmail.com',
        createdAt: now,
        lastUpdated: now,
        latestGeneratedCv: sampleCv.toMap(),
      );

      final map = candidate.toMap();
      expect(map.containsKey('latestGeneratedCv'), isTrue);
      expect(map['latestGeneratedCv']['targetJobRole'], 'Senior Flutter Developer');
      expect(map['latestGeneratedCv']['fullName'], 'Ajna Aju');

      final reconstructed = CandidateModel.fromMap(map, uid: 'cand_test_001');
      expect(reconstructed.latestGeneratedCv, isNotNull);
      expect(reconstructed.latestGeneratedCv!['targetJobRole'], 'Senior Flutter Developer');

      final reconstructedCv = AiCvModel.fromMap(reconstructed.latestGeneratedCv!);
      expect(reconstructedCv.id, 'cv_resilience_001');
      expect(reconstructedCv.fullName, 'Ajna Aju');
      expect(reconstructedCv.targetJobRole, 'Senior Flutter Developer');
      expect(reconstructedCv.isSaved, isTrue);
    });

    test('CandidateModel handles null latestGeneratedCv gracefully', () {
      final now = DateTime.now();
      final candidate = CandidateModel(
        uid: 'cand_test_002',
        email: 'test@talentbay.test',
        createdAt: now,
        lastUpdated: now,
      );

      final map = candidate.toMap();
      expect(map.containsKey('latestGeneratedCv'), isFalse);

      final reconstructed = CandidateModel.fromMap(map, uid: 'cand_test_002');
      expect(reconstructed.latestGeneratedCv, isNull);
    });

    test('CandidateModel copyWith updates latestGeneratedCv without losing other fields', () {
      final now = DateTime.now();
      final candidate = CandidateModel(
        uid: 'cand_test_003',
        email: 'test@talentbay.test',
        firstName: 'Ajna',
        lastName: 'Aju',
        createdAt: now,
        lastUpdated: now,
      );

      final updated = candidate.copyWith(
        latestGeneratedCv: {'targetJobRole': 'Staff Engineer'},
      );

      expect(updated.firstName, 'Ajna');
      expect(updated.lastName, 'Aju');
      expect(updated.latestGeneratedCv?['targetJobRole'], 'Staff Engineer');
    });
  });
}

