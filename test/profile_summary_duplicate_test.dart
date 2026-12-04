// ignore_for_file: subtype_of_sealed_class
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talentbay_candidate/features/assessment/models/assessment_model.dart';
import 'package:talentbay_candidate/features/assessment/repositories/assessment_repository.dart';
import 'package:talentbay_candidate/features/auth/models/candidate_model.dart';
import 'package:talentbay_candidate/features/candidate/controllers/candidate_controller.dart';
import 'package:talentbay_candidate/features/candidate/models/ai_cv_model.dart';
import 'package:talentbay_candidate/features/candidate/repositories/ai_cv_repository.dart';
import 'package:talentbay_candidate/features/candidate/repositories/candidate_repository.dart';
import 'package:talentbay_candidate/features/candidate/utils/profile_summary_display.dart';
import 'package:talentbay_candidate/features/candidate/views/profile_screen.dart';

class _TestCandidateController extends CandidateController {
  CandidateModel _candidate;
  final List<Map<String, dynamic>> savedPartialUpdates = [];

  _TestCandidateController(this._candidate);

  @override
  Stream<CandidateModel?> build() => Stream.value(_candidate);

  @override
  Future<void> updateProfileFields(
    String uid,
    Map<String, dynamic> fields, {
    CandidateModel? updatedCandidate,
  }) async {
    savedPartialUpdates.add(Map<String, dynamic>.from(fields));
    if (updatedCandidate != null) {
      _candidate = updatedCandidate;
      state = AsyncData(_candidate);
    }
  }
}

class _FakeCandidateRepository implements CandidateRepository {
  @override
  Future<void> updateCandidateFields(
    String uid,
    Map<String, dynamic> fields, {
    CandidateModel? updatedCandidate,
  }) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAssessmentRepository implements AssessmentRepository {
  @override
  Stream<List<AssessmentResult>> getCandidateAssessments(String candidateId) =>
      Stream.value(const []);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAiCvRepository implements AiCvRepository {
  @override
  Future<AiCvModel?> getLatestCv(String candidateUid) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

CandidateModel _makeCandidate({String? bio, String? aboutMe}) {
  final now = DateTime(2026, 12, 3);
  return CandidateModel(
    uid: 'cand_summary_1',
    email: 'rose@talentbay.in',
    firstName: 'Rose',
    lastName: 'Taniya',
    designation: 'HR Specialist',
    bio: bio,
    aboutMe: aboutMe,
    createdAt: now,
    lastUpdated: now,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ProfileSummaryDisplay unit resolution (all edge cases)', () {
    test('1. Identical bio and aboutMe (even with whitespace/casing differences) renders only once in intro', () {
      final result = ProfileSummaryDisplay.fromFields(
        bio: '  HR   Operations  ',
        aboutMe: 'hr operations\n',
      );
      expect(result.areIdentical, isTrue);
      expect(result.showSummaryInIntro, isTrue);
      expect(result.showHeadlineInSection, isFalse);
      expect(result.summary, equals('hr operations'));
    });

    test('2. Different bio and aboutMe preserves both in their separate designated sections', () {
      final result = ProfileSummaryDisplay.fromFields(
        bio: 'HR Operations',
        aboutMe: 'MSW graduate with Recruitment experience',
      );
      expect(result.areIdentical, isFalse);
      expect(result.showSummaryInIntro, isTrue);
      expect(result.showHeadlineInSection, isTrue);
      expect(result.headline, equals('HR Operations'));
      expect(result.summary, equals('MSW graduate with Recruitment experience'));
    });

    test('3. Only Professional Summary (aboutMe) exists', () {
      final result = ProfileSummaryDisplay.fromFields(
        bio: '   ',
        aboutMe: 'Experienced Flutter Developer.',
      );
      expect(result.areIdentical, isFalse);
      expect(result.showSummaryInIntro, isTrue);
      expect(result.showHeadlineInSection, isFalse);
      expect(result.hasAnyContent, isTrue);
    });

    test('4. Only CV Headline (bio) exists', () {
      final result = ProfileSummaryDisplay.fromFields(
        bio: 'Senior Mobile Engineer',
        aboutMe: null,
      );
      expect(result.areIdentical, isFalse);
      expect(result.showSummaryInIntro, isFalse);
      expect(result.showHeadlineInSection, isTrue);
      expect(result.hasAnyContent, isTrue);
    });

    test('5. Both fields null or whitespace-only produces no display content', () {
      final result = ProfileSummaryDisplay.fromFields(bio: null, aboutMe: '  \t ');
      expect(result.areIdentical, isFalse);
      expect(result.showSummaryInIntro, isFalse);
      expect(result.showHeadlineInSection, isFalse);
      expect(result.hasAnyContent, isFalse);
    });
  });

  group('ProfileScreen Widget Verification – No Duplicate Summary or CV Headline', () {
    Future<void> pumpProfile(
      WidgetTester tester, {
      required _TestCandidateController controller,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(() => controller),
            candidateRepositoryProvider
                .overrideWithValue(_FakeCandidateRepository()),
            assessmentRepositoryProvider
                .overrideWithValue(_FakeAssessmentRepository()),
            aiCvRepositoryProvider.overrideWithValue(_FakeAiCvRepository()),
          ],
          child: const MaterialApp(home: ProfileScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('Identical bio and aboutMe displays text exactly once across entire screen', (tester) async {
      final controller = _TestCandidateController(
        _makeCandidate(
          bio: 'HR Operations',
          aboutMe: '  HR Operations  ',
        ),
      );
      await pumpProfile(tester, controller: controller);

      expect(find.text('HR Operations'), findsOneWidget);
      expect(find.text('Add a professional description...'), findsNothing);
    });

    testWidgets('Different bio and aboutMe displays each exactly once in its designated section', (tester) async {
      final controller = _TestCandidateController(
        _makeCandidate(
          bio: 'HR Operations',
          aboutMe: 'MSW graduate with Recruitment experience',
        ),
      );
      await pumpProfile(tester, controller: controller);

      expect(find.text('HR Operations'), findsOneWidget);
      expect(find.text('MSW graduate with Recruitment experience'), findsOneWidget);
      expect(find.text('Add a professional description...'), findsNothing);
    });

    testWidgets('Only Professional Summary exists: shown once in intro, no duplicate in CV Headline section', (tester) async {
      final controller = _TestCandidateController(
        _makeCandidate(
          bio: null,
          aboutMe: 'MSW graduate with Recruitment experience',
        ),
      );
      await pumpProfile(tester, controller: controller);

      expect(find.text('MSW graduate with Recruitment experience'), findsOneWidget);
      expect(find.text('Add Headline'), findsOneWidget);
      expect(find.text('Add a professional description...'), findsNothing);
    });

    testWidgets('Only CV Headline exists: shown once in CV Headline section, no placeholder duplicate text', (tester) async {
      final controller = _TestCandidateController(
        _makeCandidate(
          bio: 'HR Operations',
          aboutMe: '',
        ),
      );
      await pumpProfile(tester, controller: controller);

      expect(find.text('HR Operations'), findsOneWidget);
      expect(find.text('Add a professional description...'), findsNothing);
    });

    testWidgets('Both fields empty: no placeholder duplicate text rendered', (tester) async {
      final controller = _TestCandidateController(
        _makeCandidate(bio: null, aboutMe: null),
      );
      await pumpProfile(tester, controller: controller);

      expect(find.text('Add a professional description...'), findsNothing);
      expect(find.text('Keep it updated for better job opportunities'), findsNothing);
      expect(find.text('Add Headline'), findsOneWidget);
    });

    testWidgets('Editing bio and aboutMe via EditSummaryDialog updates without creating duplicates', (tester) async {
      final controller = _TestCandidateController(
        _makeCandidate(
          bio: 'HR Operations',
          aboutMe: 'Initial Summary',
        ),
      );
      await pumpProfile(tester, controller: controller);

      // Scroll CV Headline edit icon into view and tap it
      final editButton = find.byIcon(Icons.edit_outlined).first;
      await tester.ensureVisible(editButton);
      await tester.pumpAndSettle();
      await tester.tap(editButton);
      await tester.pumpAndSettle();

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '  Lead People Partner  ');
      await tester.enterText(fields.at(1), '  10+ years in HR strategy.  ');
      await tester.tap(find.text('SAVE'));
      await tester.pumpAndSettle();

      expect(controller.savedPartialUpdates.last['bio'], equals('Lead People Partner'));
      expect(
        controller.savedPartialUpdates.last['aboutMe'],
        equals('10+ years in HR strategy.'),
      );
      expect(find.text('Lead People Partner'), findsOneWidget);
      expect(find.text('10+ years in HR strategy.'), findsOneWidget);

      // Update both to identical text and confirm deduplication still holds
      await tester.ensureVisible(find.byIcon(Icons.edit_outlined).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.edit_outlined).first);
      await tester.pumpAndSettle();

      final nextFields = find.byType(TextField);
      await tester.enterText(nextFields.at(0), 'HR Strategist');
      await tester.enterText(nextFields.at(1), 'HR Strategist');
      await tester.tap(find.text('SAVE'));
      await tester.pumpAndSettle();

      expect(find.text('HR Strategist'), findsOneWidget);
    });
  });
}
