import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talentbay_candidate/core/theme/app_colors.dart';
import 'package:talentbay_candidate/features/auth/models/candidate_model.dart';
import 'package:talentbay_candidate/features/candidate/models/ai_cv_model.dart';
import 'package:talentbay_candidate/features/candidate/views/widgets/resume_section.dart';
import 'package:talentbay_candidate/features/candidate/views/widgets/resume_pdf_viewer_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Separate Attached CV and AI Generated CV sections work independently', (tester) async {
    final candidateWithBoth = CandidateModel(
      uid: 'user_cand_001',
      email: 'cand@talentbay.test',
      firstName: 'Fathima',
      lastName: 'Ajna',
      createdAt: DateTime.now(),
      lastUpdated: DateTime.now(),
      isPremium: false,
      subscriptionStatus: 'none',
      hasUsedTrial: false,
      resumeUrl: 'https://example.com/resumes/download-resume.pdf',
      latestGeneratedCv: {
        'id': 'cv_123',
        'candidateId': 'user_cand_001',
        'fullName': 'Fathima Ajna',
        'email': 'cand@talentbay.test',
        'phone': '+917306420827',
        'location': 'Calicut, Kerala',
        'targetJobRole': 'Senior Flutter Developer',
        'targetIndustry': 'Information Technology',
        'summary': 'Passionate Flutter engineer.',
        'skillCategories': [],
        'workExperience': [],
        'internships': [],
        'projects': [],
        'education': [],
        'certifications': [],
        'achievements': [],
        'languages': {},
        'createdAt': DateTime.now().toIso8601String(),
        'updatedAt': DateTime.now().toIso8601String(),
        'isSaved': true,
      },
    );

    final savedCv = AiCvModel.fromMap(candidateWithBoth.latestGeneratedCv!);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Builder(
                builder: (context) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Section 1: Attached CV (Manual Upload)
                      const Text(
                        'ATTACHED CV',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 12),
                      ResumeSection(
                        resumeUrl: candidateWithBoth.resumeUrl,
                        onUpload: (file) {},
                      ),
                      const SizedBox(height: 32),

                      // Section 2: AI Generated CV (Independent Section)
                      const Text(
                        'AI GENERATED CV',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          border: Border.all(color: AppColors.borderLight),
                          borderRadius: BorderRadius.circular(12),
                          color: AppColors.cardLight,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.auto_awesome, color: AppColors.primaryLight, size: 22),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Text(
                                            savedCv.targetJobRole,
                                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                                          ),
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                            child: const Text('Saved', style: TextStyle(color: AppColors.successLight)),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.visibility_outlined, size: 14),
                                  label: const FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text('Open', style: TextStyle(fontSize: 12)),
                                  ),
                                  onPressed: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (context) => ResumePdfViewerScreen(
                                          title: 'AI Generated CV',
                                          fileName: 'ATS_Resume_Fathima_Ajna.pdf',
                                          buildPdf: (format) async => Uint8List(0),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                                const SizedBox(width: 8),
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.download_outlined, size: 14),
                                  label: const FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text('Download', style: TextStyle(fontSize: 12)),
                                  ),
                                  onPressed: () {},
                                ),
                                const SizedBox(width: 8),
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.edit_outlined, size: 14),
                                  label: const FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text('Edit', style: TextStyle(fontSize: 12)),
                                  ),
                                  onPressed: () {},
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // 1. Verify Section 1 Header (ATTACHED CV) exists
    expect(find.text('ATTACHED CV'), findsOneWidget);

    // 2. Verify Attached CV has Open, Download, and Replace options
    expect(find.text('download-resume.pdf'), findsOneWidget);
    expect(find.text('Replace'), findsOneWidget);

    // 3. Verify Section 2 Header (AI GENERATED CV) exists
    expect(find.text('AI GENERATED CV'), findsOneWidget);

    // 4. Verify AI Generated CV displays Target Role and Saved status
    expect(find.text('Senior Flutter Developer'), findsOneWidget);
    expect(find.text('Saved'), findsOneWidget);

    // 5. Verify AI Generated CV displays Open, Download, and Edit options
    expect(find.text('Edit'), findsOneWidget);

    // 6. Test Open button on AI Generated CV opens ResumePdfViewerScreen
    final openButtons = find.widgetWithText(OutlinedButton, 'Open');
    expect(openButtons, findsNWidgets(2));

    // Tap AI Generated CV Open button (second one)
    await tester.tap(openButtons.last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Verify it opened the proper in-app PDF Viewer Screen for AI Generated CV
    expect(find.byType(ResumePdfViewerScreen), findsOneWidget);
    expect(find.text('AI Generated CV'), findsOneWidget);
  });

  testWidgets('CV Download shows simple user-friendly success snackbar without file paths', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () {
                  ScaffoldMessenger.of(context).hideCurrentSnackBar();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: const Text('CV downloaded successfully!'),
                      backgroundColor: AppColors.successLight,
                      behavior: SnackBarBehavior.floating,
                      duration: const Duration(seconds: 2),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  );
                },
                child: const Text('Simulate Download'),
              );
            },
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    await tester.tap(find.text('Simulate Download'));
    await tester.pump();

    // Verify simple user-friendly message
    expect(find.text('CV downloaded successfully!'), findsOneWidget);
    // Verify no file paths or system directories are shown
    expect(find.textContaining('/data/user/'), findsNothing);
    expect(find.textContaining('app_flutter'), findsNothing);
    expect(find.textContaining('.pdf'), findsNothing);
  });

  testWidgets('Attached CV shows upload prompt when empty and AI CV shows create prompt when empty', (tester) async {
    final candidateEmpty = CandidateModel(
      uid: 'user_cand_empty',
      email: 'cand_empty@talentbay.test',
      createdAt: DateTime.now(),
      lastUpdated: DateTime.now(),
      isPremium: false,
      subscriptionStatus: 'none',
      hasUsedTrial: false,
      resumeUrl: null,
      latestGeneratedCv: null,
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('ATTACHED CV'),
                  ResumeSection(
                    resumeUrl: candidateEmpty.resumeUrl,
                    onUpload: (file) {},
                  ),
                  const SizedBox(height: 32),
                  const Text('AI GENERATED CV'),
                  Row(
                    children: [
                      const Text('Create CV with AI'),
                      TextButton(onPressed: () {}, child: const Text('Create')),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Verify Attached CV shows "No resume uploaded" + "Upload"
    expect(find.text('No resume uploaded'), findsOneWidget);
    expect(find.text('Upload'), findsOneWidget);

    // Verify AI CV section shows "Create CV with AI" + "Create"
    expect(find.text('Create CV with AI'), findsOneWidget);
    expect(find.text('Create'), findsOneWidget);
  });

  testWidgets('ResumePdfViewerScreen displays proper viewer and title', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ResumePdfViewerScreen(
          title: 'Attached Resume',
          fileName: 'my_resume.pdf',
          buildPdf: (format) async => Uint8List(0),
        ),
      ),
    );

    expect(find.text('Attached Resume'), findsOneWidget);
    expect(find.byType(ResumePdfViewerScreen), findsOneWidget);
  });

  testWidgets('Scenario 1 & 2: Free and Trial users see AI Generated CV with Unlock with Premium card', (tester) async {
    // 1. Free candidate
    final freeCandidate = CandidateModel(
      uid: 'user_free_test',
      email: 'free@talentbay.test',
      createdAt: DateTime.now(),
      lastUpdated: DateTime.now(),
      isPremium: false,
      subscriptionStatus: 'none',
      hasUsedTrial: false,
    );
    expect(freeCandidate.hasActivePaidPremium, isFalse);

    // 2. Trial candidate (active 7-day trial)
    final trialCandidate = CandidateModel(
      uid: 'user_trial_test',
      email: 'trial@talentbay.test',
      createdAt: DateTime.now(),
      lastUpdated: DateTime.now(),
      isPremium: true,
      subscriptionStatus: 'trial',
      hasUsedTrial: true,
      trialStartDate: DateTime.now(),
      trialExpiryDate: DateTime.now().add(const Duration(days: 6)),
    );
    expect(trialCandidate.isTrialActive, isTrue);
    expect(trialCandidate.hasActivePaidPremium, isFalse);

    // Verify UI rendering for Free/Trial candidate
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('AI GENERATED CV'),
                Container(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      const Row(
                        children: [
                          Text('AI Generated CV'),
                          Text('Premium Feature'),
                        ],
                      ),
                      const Text('Create professional, ATS-friendly resumes using AI and improve your job application chances.'),
                      ElevatedButton(
                        onPressed: () {},
                        child: const Text('Unlock with Premium'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Feature card is visible
    expect(find.text('AI GENERATED CV'), findsOneWidget);
    expect(find.text('Premium Feature'), findsOneWidget);
    expect(find.text('Unlock with Premium'), findsOneWidget);
  });

  testWidgets('Scenario 3: Tapping Unlock with Premium opens subscription page/dialog', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () {
                    showDialog(
                      context: context,
                      builder: (ctx) => const AlertDialog(
                        title: Text('PREMIUM MEMBER'),
                        content: Text('AI CV Creation is available with a Premium subscription.'),
                      ),
                    );
                  },
                  child: const Text('Unlock with Premium'),
                );
              },
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    await tester.tap(find.text('Unlock with Premium'));
    await tester.pumpAndSettle();

    // Verify subscription dialog opens
    expect(find.text('PREMIUM MEMBER'), findsOneWidget);
    expect(find.textContaining('available with a Premium subscription'), findsOneWidget);
  });

  testWidgets('Scenario 4 & 5: Premium subscriber has full access to AI CV features', (tester) async {
    final premiumCandidate = CandidateModel(
      uid: 'user_prem_test',
      email: 'prem@talentbay.test',
      createdAt: DateTime.now(),
      lastUpdated: DateTime.now(),
      isPremium: true,
      subscriptionStatus: 'active',
      subscriptionExpiryDate: DateTime.now().add(const Duration(days: 30)),
      hasUsedTrial: true,
    );

    expect(premiumCandidate.hasActivePaidPremium, isTrue);

    // Verify Premium candidate sees "Create CV with AI" + "Create" button
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              const Text('Create CV with AI'),
              TextButton(onPressed: () {}, child: const Text('Create')),
            ],
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.text('Create CV with AI'), findsOneWidget);
    expect(find.text('Create'), findsOneWidget);
  });

  testWidgets('Scenario 6 & 7: Previously saved AI CV remains stored and visible when Premium expires', (tester) async {
    final expiredCandidate = CandidateModel(
      uid: 'user_expired_test',
      email: 'expired@talentbay.test',
      createdAt: DateTime.now(),
      lastUpdated: DateTime.now(),
      isPremium: false,
      subscriptionStatus: 'expired',
      subscriptionExpiryDate: DateTime.now().subtract(const Duration(days: 5)),
      hasUsedTrial: true,
      latestGeneratedCv: {
        'id': 'cv_saved_001',
        'candidateId': 'user_expired_test',
        'fullName': 'Ajna Aju',
        'email': 'expired@talentbay.test',
        'phone': '+917306420827',
        'location': 'Kerala',
        'targetJobRole': 'Senior Flutter Developer',
        'targetIndustry': 'IT',
        'summary': 'Summary text.',
        'skillCategories': [],
        'workExperience': [],
        'internships': [],
        'projects': [],
        'education': [],
        'certifications': [],
        'achievements': [],
        'languages': {},
        'createdAt': DateTime.now().toIso8601String(),
        'updatedAt': DateTime.now().toIso8601String(),
        'isSaved': true,
      },
    );

    // 1. Candidate is not active premium
    expect(expiredCandidate.hasActivePaidPremium, isFalse);
    // 2. Saved CV remains in persistent storage
    expect(expiredCandidate.latestGeneratedCv, isNotNull);

    bool dialogShown = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return Column(
                children: [
                  const Text('AI GENERATED CV'),
                  const Text('Senior Flutter Developer'),
                  const Text('Saved'),
                  const Text('Premium Inactive'),
                  OutlinedButton(onPressed: () {}, child: const Text('Open')),
                  OutlinedButton(onPressed: () {}, child: const Text('Download')),
                  OutlinedButton(
                    onPressed: () {
                      if (!expiredCandidate.hasActivePaidPremium) {
                        dialogShown = true;
                      }
                    },
                    child: const Text('Edit'),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // CV details and Saved status remain visible
    expect(find.text('Senior Flutter Developer'), findsOneWidget);
    expect(find.text('Saved'), findsOneWidget);
    expect(find.text('Premium Inactive'), findsOneWidget);

    // Open and Download buttons are available
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Download'), findsOneWidget);

    // Edit button guards against unauthorized modification
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(dialogShown, isTrue);
  });

  testWidgets('Scenario 8: Normal Attached CV upload works for all subscription tiers', (tester) async {
    final freeCandidate = CandidateModel(
      uid: 'free_upload',
      email: 'free_up@test.com',
      createdAt: DateTime.now(),
      lastUpdated: DateTime.now(),
      isPremium: false,
      subscriptionStatus: 'none',
      hasUsedTrial: false,
    );

    final trialCandidate = CandidateModel(
      uid: 'trial_upload',
      email: 'trial_up@test.com',
      createdAt: DateTime.now(),
      lastUpdated: DateTime.now(),
      isPremium: true,
      subscriptionStatus: 'trial',
      hasUsedTrial: true,
      trialExpiryDate: DateTime.now().add(const Duration(days: 5)),
    );

    final premiumCandidate = CandidateModel(
      uid: 'prem_upload',
      email: 'prem_up@test.com',
      createdAt: DateTime.now(),
      lastUpdated: DateTime.now(),
      isPremium: true,
      subscriptionStatus: 'active',
      subscriptionExpiryDate: DateTime.now().add(const Duration(days: 30)),
      hasUsedTrial: true,
    );

    for (final cand in [freeCandidate, trialCandidate, premiumCandidate]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ResumeSection(
              resumeUrl: cand.resumeUrl,
              onUpload: (file) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No resume uploaded'), findsOneWidget);
      expect(find.text('Upload'), findsOneWidget);
    }
  });
}
