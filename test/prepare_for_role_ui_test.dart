import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talentbay_candidate/core/theme/app_colors.dart';
import 'package:talentbay_candidate/core/theme/app_theme.dart';
import 'package:talentbay_candidate/features/assessment/models/assessment_model.dart';
import 'package:talentbay_candidate/features/assessment/repositories/assessment_repository.dart';
import 'package:talentbay_candidate/features/assessment/views/career_readiness_screen.dart';
import 'package:talentbay_candidate/features/auth/models/candidate_model.dart';
import 'package:talentbay_candidate/features/candidate/controllers/candidate_controller.dart';
import 'package:talentbay_candidate/features/jobs/models/job_model.dart';

class _FakeAssessmentRepository extends Fake implements AssessmentRepository {
  final List<AssessmentResult> results;

  _FakeAssessmentRepository(this.results);

  @override
  Stream<List<AssessmentResult>> getCandidateAssessments(String candidateId) {
    return Stream.value(results);
  }
}

class _FakeCandidateController extends CandidateController {
  final CandidateModel candidate;

  _FakeCandidateController(this.candidate);

  @override
  Stream<CandidateModel?> build() => Stream.value(candidate);
}

JobModel _sampleJob() {
  return JobModel.fromMap({
    'jobId': 'job_senior_exec',
    'companyId': 'comp_waqtix',
    'recruiterId': 'rec_1',
    'roleName': 'Senior Executive',
    'companyName': 'Waqtix internal',
    'skillsRequired': ['communication', 'talent development'],
    'status': 'active',
    'postedAt': DateTime(2026, 12, 1).toIso8601String(),
  }, documentId: 'job_senior_exec');
}

CandidateModel _sampleCandidate() {
  return CandidateModel(
    uid: 'cand_ui_test',
    email: 'ui@talentbay.test',
    firstName: 'Test',
    lastName: 'Candidate',
    createdAt: DateTime(2026, 11, 1),
    lastUpdated: DateTime(2026, 12, 1),
    isPremium: false,
    subscriptionStatus: 'none',
    hasUsedTrial: false,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Prepare for Role UI & Theme Tests', () {
    testWidgets(
      'View Plan precedes Start Learning Plan with equal dimensions in a row and matches dark theme tokens',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final fakeRepo = _FakeAssessmentRepository([]);
        final fakeCandidate = _sampleCandidate();
        final job = _sampleJob();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              assessmentRepositoryProvider.overrideWithValue(fakeRepo),
              candidateControllerProvider.overrideWith(
                () => _FakeCandidateController(fakeCandidate),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: ThemeMode.dark,
              home: CareerReadinessScreen(
                jobId: job.jobId,
                initialTargetJob: job,
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();

        expect(find.text('Prepare for Role'), findsOneWidget);
        expect(find.text('Recommended First Focus'), findsOneWidget);

        final viewPlanFinder =
            find.byKey(const Key('recommended_view_plan_button'));
        final startPlanFinder =
            find.byKey(const Key('recommended_start_learning_plan_button'));

        expect(viewPlanFinder, findsOneWidget);
        expect(startPlanFinder, findsOneWidget);

        // 1. Order: View Plan is to the left of Start Learning Plan on standard mobile width.
        final viewRect = tester.getRect(viewPlanFinder);
        final startRect = tester.getRect(startPlanFinder);
        expect(
          viewRect.left,
          lessThan(startRect.left),
          reason: 'View Plan must appear before Start Learning Plan',
        );
        expect(
          viewRect.top,
          equals(startRect.top),
          reason: 'Both buttons must stay aligned on the same row',
        );

        // 2. Equal dimensions: exact same width and height.
        expect(
          viewRect.size.width,
          closeTo(startRect.size.width, 0.5),
          reason: 'Buttons must have equal width',
        );
        expect(
          viewRect.size.height,
          equals(startRect.size.height),
          reason: 'Buttons must have equal height',
        );
        expect(viewRect.size.height, equals(44.0));

        // 3. Theme consistency: page & appBar use AppTheme dark background; no teal gradient card.
        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
        final appBar = tester.widget<AppBar>(find.byType(AppBar).first);
        expect(scaffold.backgroundColor, equals(AppColors.backgroundDark));
        expect(appBar.backgroundColor, equals(AppColors.backgroundDark));

        // Ensure Recommended First Focus card uses neutral AppColors.cardDark, not a LinearGradient.
        final containerWidgets = tester.widgetList<Container>(find.byType(Container));
        for (final container in containerWidgets) {
          final dec = container.decoration;
          if (dec is BoxDecoration) {
            expect(
              dec.gradient,
              isNull,
              reason: 'Prepare for Role cards should match Candidate App neutral surfaces without teal gradients',
            );
          }
        }

        // Verify "Not assessed yet" status badges share identical styling across cards.
        final statusBadges = find.text('Not assessed yet');
        expect(statusBadges, findsNWidgets(3));
        final firstBadgeText = tester.widget<Text>(statusBadges.first);
        final priorityBadgeText = tester.widget<Text>(statusBadges.at(1));
        expect(
          firstBadgeText.style?.color,
          equals(priorityBadgeText.style?.color),
        );
      },
    );

    testWidgets(
      'Stacks cleanly on narrow screens while preserving View Plan first and equal dimensions',
      (tester) async {
        tester.view.physicalSize = const Size(290, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final fakeRepo = _FakeAssessmentRepository([]);
        final fakeCandidate = _sampleCandidate();
        final job = _sampleJob();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              assessmentRepositoryProvider.overrideWithValue(fakeRepo),
              candidateControllerProvider.overrideWith(
                () => _FakeCandidateController(fakeCandidate),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: ThemeMode.light,
              home: CareerReadinessScreen(
                jobId: job.jobId,
                initialTargetJob: job,
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();

        final viewPlanFinder =
            find.byKey(const Key('recommended_view_plan_button'));
        final startPlanFinder =
            find.byKey(const Key('recommended_start_learning_plan_button'));

        final viewRect = tester.getRect(viewPlanFinder);
        final startRect = tester.getRect(startPlanFinder);

        expect(
          viewRect.top,
          lessThan(startRect.top),
          reason: 'Stacked View Plan must stay above Start Learning Plan',
        );
        expect(viewRect.size.width, equals(startRect.size.width));
        expect(viewRect.size.height, equals(startRect.size.height));
      },
    );

    testWidgets(
      'Personal Preparation Plan wraps long roadmap card headings without horizontal overflow across mobile screen sizes',
      (tester) async {
        const longSkillHeading =
            'C#, .NET Core, Python, React.js, TypeScript & Cloud Architecture';
        final fakeRepo = _FakeAssessmentRepository([]);
        final fakeCandidate = _sampleCandidate();
        final aiGuidance = <String, dynamic>{
          'overallSummary':
              'You demonstrate exceptional strengths in core leadership skills.',
          'skillsToStrengthen': [
            {
              'skill': longSkillHeading,
              'guidance':
                  'Enhance your full-stack and cloud development proficiency to build robust modern applications.',
              'roadmapSteps': [
                {
                  'stepNumber': 1,
                  'title':
                      'Build the basics across multi-language full-stack ecosystems',
                  'description':
                      'Review core syntax and foundational architectural patterns.',
                  'actionHeader': 'LEARN',
                  'actionItems': [
                    'Review object-oriented principles in C# and Python',
                  ],
                },
                {
                  'stepNumber': 2,
                  'title': 'Practice',
                  'description':
                      'Apply your knowledge through hands-on coding projects.',
                  'actionHeader': 'DO',
                  'actionItems': ['Build a full-stack microservice demo'],
                },
              ],
            },
          ],
        };

        final screenConfigs = <({Size size, double textScale})>[
          (size: const Size(290, 800), textScale: 1.0),
          (size: const Size(320, 640), textScale: 1.0),
          (size: const Size(360, 780), textScale: 1.0),
          (size: const Size(412, 915), textScale: 1.3),
        ];

        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        for (final cfg in screenConfigs) {
          tester.view.physicalSize = cfg.size;
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                assessmentRepositoryProvider.overrideWithValue(fakeRepo),
                candidateControllerProvider.overrideWith(
                  () => _FakeCandidateController(fakeCandidate),
                ),
              ],
              child: MaterialApp(
                theme: AppTheme.lightTheme,
                darkTheme: AppTheme.darkTheme,
                themeMode: ThemeMode.dark,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(cfg.textScale),
                  ),
                  child: child!,
                ),
                home: CareerReadinessScreen(
                  initialAiGuidance: aiGuidance,
                ),
              ),
            ),
          );

          await tester.pumpAndSettle();

          // Any RenderFlex overflow triggers a Flutter error captured by tester.takeException().
          expect(tester.takeException(), isNull);
          expect(find.text('Personal Preparation Plan'), findsOneWidget);

          final headingFinder = find.text(longSkillHeading.toUpperCase());
          final badgeFinder = find.text('YOUR PLAN');
          expect(headingFinder, findsOneWidget);
          expect(badgeFinder, findsOneWidget);

          final headingRect = tester.getRect(headingFinder);
          final badgeRect = tester.getRect(badgeFinder);

          expect(
            headingRect.right,
            lessThanOrEqualTo(badgeRect.left),
            reason:
                'Roadmap heading should stay left of YOUR PLAN badge at ${cfg.size}',
          );
          expect(
            badgeRect.right,
            lessThanOrEqualTo(cfg.size.width),
            reason:
                'YOUR PLAN badge must stay inside viewport width ${cfg.size.width}',
          );
          // Long title should wrap onto multiple lines cleanly.
          expect(
            headingRect.height,
            greaterThan(22.0),
            reason: 'Long skill heading should wrap into multiple lines',
          );
        }
      },
    );
  });
}
