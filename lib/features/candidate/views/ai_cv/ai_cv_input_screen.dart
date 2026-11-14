import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../auth/models/candidate_model.dart';
import '../../controllers/candidate_controller.dart';
import '../../models/profile_sections.dart';
import '../../models/ai_cv_model.dart';
import '../../controllers/ai_cv_controller.dart';
import 'package:talentbay_candidate/features/payment/views/subscription_prompt_dialog.dart';
import '../../services/ai_cv_subscription_guard.dart';
import 'ai_cv_preview_screen.dart';
import 'widgets/ai_cv_edit_dialogs.dart';

class AiCvInputScreen extends ConsumerStatefulWidget {
  const AiCvInputScreen({super.key});

  @override
  ConsumerState<AiCvInputScreen> createState() => _AiCvInputScreenState();
}

class _AiCvInputScreenState extends ConsumerState<AiCvInputScreen> {
  late TextEditingController _targetRoleController;
  late TextEditingController _targetIndustryController;

  // Local working copies of profile data to allow customizing before generation
  String? _customSummary;
  List<Skill> _skills = [];
  List<WorkExperience> _workExperiences = [];
  List<WorkExperience> _internships = [];
  List<Project> _projects = [];
  List<Education> _education = [];
  List<Certification> _certifications = [];
  List<String> _achievements = [];
  Map<String, String> _languages = {};

  bool _initializedFromCandidate = false;

  @override
  void initState() {
    super.initState();
    _targetRoleController = TextEditingController();
    _targetIndustryController = TextEditingController();

    // Check if there is an existing saved CV in Firestore
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(aiCvControllerProvider.notifier).clearError();
      final candidate = ref.read(candidateControllerProvider).value;
      if (candidate != null) {
        if (candidate.latestGeneratedCv != null) {
          try {
            final cv = AiCvModel.fromMap(candidate.latestGeneratedCv!);
            ref.read(aiCvControllerProvider.notifier).setCurrentCv(cv);
          } catch (_) {}
        }
        ref.read(aiCvControllerProvider.notifier).loadLatestCv(candidate.uid);
      }
    });
  }

  @override
  void dispose() {
    _targetRoleController.dispose();
    _targetIndustryController.dispose();
    super.dispose();
  }

  void _syncFromCandidate(CandidateModel candidate) {
    if (_initializedFromCandidate) return;
    _initializedFromCandidate = true;

    _targetRoleController.text = (candidate.designation?.trim().isNotEmpty == true)
        ? candidate.designation!.trim()
        : (candidate.jobPreference?.role.trim().isNotEmpty == true)
            ? candidate.jobPreference!.role.trim()
            : '';

    _targetIndustryController.text = (candidate.jobPreference?.preferredIndustry.trim().isNotEmpty == true)
        ? candidate.jobPreference!.preferredIndustry.trim()
        : '';

    _customSummary = candidate.aboutMe;
    _skills = List.from(candidate.skills);
    _projects = List.from(candidate.projects);
    _education = List.from(candidate.education);
    _certifications = List.from(candidate.certifications);
    _languages = Map.from(candidate.languages);

    if (candidate.achievements != null && candidate.achievements!.trim().isNotEmpty) {
      _achievements = [candidate.achievements!.trim()];
    }

    _workExperiences = candidate.workExperience
        .where((e) => !e.employmentType.toLowerCase().contains('intern') && !e.jobTitle.toLowerCase().contains('intern'))
        .toList();

    _internships = candidate.workExperience
        .where((e) => e.employmentType.toLowerCase().contains('intern') || e.jobTitle.toLowerCase().contains('intern'))
        .toList();
  }

  Future<void> _generateCv(CandidateModel candidate) async {
    // 0. Access Verification (Paid or Active Trial permitted)
    if (!AiCvSubscriptionGuard.hasAccess(candidate)) {
      SubscriptionPromptDialog.show(
        context,
        customTitle: 'AI CV CREATION (PREMIUM)',
        customMessage:
            'AI CV Creation is an exclusive Premium feature. Upgrade to Premium to generate ATS-optimized resumes.',
      );
      return;
    }

    // Basic validation
    if (_skills.isEmpty && _workExperiences.isEmpty && _projects.isEmpty && _education.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please add at least your education, skills, or experience before generating a CV.'),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    final combinedExperiences = [..._workExperiences, ..._internships];

    final cv = await ref.read(aiCvControllerProvider.notifier).generateCv(
      candidate: candidate,
      targetJobRole: _targetRoleController.text.trim(),
      targetIndustry: _targetIndustryController.text.trim(),
      customExperiences: combinedExperiences,
      customProjects: _projects,
      customSkills: _skills,
      customEducation: _education,
      customCertifications: _certifications,
      customAchievements: _achievements,
      customLanguages: _languages,
      customSummary: _customSummary,
    );

    if (cv != null && mounted) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => AiCvPreviewScreen(cv: cv),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final candidateAsync = ref.watch(candidateControllerProvider);
    final aiCvState = ref.watch(aiCvControllerProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return candidateAsync.when(
      loading: () => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (err, stack) => Scaffold(
        appBar: AppBar(title: const Text('AI CV Creation')),
        body: Center(child: Text('Error loading profile: $err')),
      ),
      data: (candidate) {
        if (candidate == null) {
          return const Scaffold(
            body: Center(child: Text('Candidate profile not found')),
          );
        }

        _syncFromCandidate(candidate);

        final fullName = [candidate.firstName ?? '', candidate.lastName ?? '']
            .where((s) => s.trim().isNotEmpty)
            .join(' ')
            .trim();

        return Scaffold(
          resizeToAvoidBottomInset: true,
          backgroundColor: isDark ? AppColors.backgroundDark : AppColors.surfaceLight,
          appBar: AppBar(
            elevation: 0,
            title: const Text(
              'AI CV Creation',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            backgroundColor: isDark ? AppColors.surfaceDark : Colors.white,
            foregroundColor: isDark ? Colors.white : Colors.black,
            actions: [
              if (aiCvState.latestSavedCv != null)
                IconButton(
                  tooltip: 'View Saved CV',
                  icon: const Icon(Icons.history_edu),
                  onPressed: () {
                    ref.read(aiCvControllerProvider.notifier).setCurrentCv(aiCvState.latestSavedCv!);
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => AiCvPreviewScreen(cv: aiCvState.latestSavedCv!),
                      ),
                    );
                  },
                ),
            ],
          ),
          body: SafeArea(
            child: Stack(
              children: [
                SingleChildScrollView(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header Banner
                    _buildHeroBanner(isDark),
                    const SizedBox(height: 16),

                    // Subscription/Trial Status Banner
                    if (!candidate.hasActivePaidPremium) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: candidate.isTrialActive
                              ? AppColors.primaryLight.withValues(alpha: 0.1)
                              : AppColors.orangeAccent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: candidate.isTrialActive
                                ? AppColors.primaryLight.withValues(alpha: 0.4)
                                : AppColors.orangeAccent.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              candidate.isTrialActive
                                  ? Icons.auto_awesome
                                  : Icons.workspace_premium,
                              color: candidate.isTrialActive
                                  ? (isDark ? AppColors.primaryDark : AppColors.primaryLight)
                                  : AppColors.orangeAccent,
                              size: 24,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    candidate.isTrialActive
                                        ? '7-Day Free Trial Active'
                                        : 'Subscription Required',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                      color: candidate.isTrialActive
                                          ? (isDark ? AppColors.primaryDark : AppColors.primaryLight)
                                          : AppColors.orangeAccent,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    candidate.isTrialActive
                                        ? 'You can generate and preview your ATS resume with a watermark. Upgrade to Premium for unwatermarked export & download.'
                                        : 'AI CV Creation requires an active subscription or free trial. Upgrade to generate your ATS resume.',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            TextButton(
                              onPressed: () {
                                SubscriptionPromptDialog.show(
                                  context,
                                  customTitle: 'AI CV CREATION (PREMIUM)',
                                  customMessage: candidate.isTrialActive
                                      ? 'Remove the watermark and unlock your AI-generated CV. Upgrade to Premium to download and save your CV without the TalentBay Preview watermark.'
                                      : 'AI CV Creation is an exclusive Premium feature. Upgrade to Premium to generate ATS-optimized resumes.',
                                );
                              },
                              child: Text(candidate.isTrialActive ? 'Upgrade' : 'Unlock'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],

                    // Saved CV Shortcut (if any)
                    if (aiCvState.latestSavedCv != null) ...[
                      _buildSavedCvBanner(aiCvState.latestSavedCv!, isDark),
                      const SizedBox(height: 16),
                    ],

                    // Step 1: Target Career Objective
                    _buildSectionContainer(
                      title: '1. Target Job Role & Industry',
                      icon: Icons.work_outline,
                      isDark: isDark,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Tailor your ATS resume to a specific job title for higher recruiter relevance:',
                            style: TextStyle(
                              fontSize: 13,
                              color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _targetRoleController,
                            style: TextStyle(color: isDark ? Colors.white : Colors.black),
                            decoration: InputDecoration(
                              labelText: 'Target Job Role *',
                              hintText: 'e.g. Senior Flutter Developer, Data Analyst',
                              prefixIcon: const Icon(Icons.badge_outlined),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _targetIndustryController,
                            style: TextStyle(color: isDark ? Colors.white : Colors.black),
                            decoration: InputDecoration(
                              labelText: 'Target Industry (Optional)',
                              hintText: 'e.g. FinTech, SaaS, Healthcare',
                              prefixIcon: const Icon(Icons.domain_outlined),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Step 2: Contact Details (Read-only / Pre-filled)
                    _buildSectionContainer(
                      title: '2. Contact Information',
                      icon: Icons.person_outline,
                      isDark: isDark,
                      child: Column(
                        children: [
                          _buildDetailRow(Icons.account_circle, 'Name', fullName.isNotEmpty ? fullName : 'Candidate', isDark),
                          _buildDetailRow(Icons.email_outlined, 'Email', candidate.email, isDark),
                          _buildDetailRow(Icons.phone_outlined, 'Phone', candidate.phoneNumber ?? 'Not provided', isDark),
                          _buildDetailRow(
                            Icons.location_on_outlined,
                            'Location',
                            [
                              candidate.currentLocation?.city ?? '',
                              candidate.currentLocation?.state ?? '',
                              candidate.currentLocation?.country ?? '',
                            ].where((s) => s.trim().isNotEmpty).join(', ').isNotEmpty
                                ? [
                                    candidate.currentLocation?.city ?? '',
                                    candidate.currentLocation?.state ?? '',
                                    candidate.currentLocation?.country ?? '',
                                  ].where((s) => s.trim().isNotEmpty).join(', ')
                                : 'Not provided',
                            isDark,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Step 3: Professional Summary
                    _buildSectionContainer(
                      title: '3. Professional Summary',
                      icon: Icons.article_outlined,
                      isDark: isDark,
                      headerAction: TextButton.icon(
                        icon: const Icon(Icons.edit, size: 16),
                        label: Text(_customSummary != null && _customSummary!.isNotEmpty ? 'Edit' : 'Add'),
                        onPressed: () async {
                          final updated = await AiCvEditDialogs.editSummary(
                            context,
                            currentSummary: _customSummary ?? '',
                          );
                          if (updated != null) {
                            setState(() => _customSummary = updated);
                          }
                        },
                      ),
                      child: (_customSummary != null && _customSummary!.trim().isNotEmpty)
                          ? Text(
                              _customSummary!.trim(),
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.4,
                                color: isDark ? AppColors.textMainDark : AppColors.textMainLight,
                              ),
                            )
                          : _buildMissingBadge(
                              'No summary in profile yet. Click "Add" or let AI generate an ATS-tailored summary automatically.',
                              isDark,
                            ),
                    ),
                    const SizedBox(height: 16),

                    // Step 4: Technical Skills
                    _buildSectionContainer(
                      title: '4. Technical Skills (${_skills.length})',
                      icon: Icons.code,
                      isDark: isDark,
                      headerAction: TextButton.icon(
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Add Skill'),
                        onPressed: () async {
                          final newSkill = await AiCvEditDialogs.addMissingSkill(context);
                          if (newSkill != null) {
                            setState(() => _skills.add(newSkill));
                          }
                        },
                      ),
                      child: _skills.isNotEmpty
                          ? Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: _skills.map((skill) {
                                return Chip(
                                  label: Text(skill.name),
                                  backgroundColor: isDark ? AppColors.cardDark : AppColors.hoverLight,
                                  labelStyle: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: isDark ? AppColors.primaryDark : AppColors.primaryLight,
                                  ),
                                  deleteIcon: const Icon(Icons.close, size: 14),
                                  onDeleted: () {
                                    setState(() => _skills.remove(skill));
                                  },
                                );
                              }).toList(),
                            )
                          : _buildMissingBadge(
                              'No skills added. Click "Add Skill" above to add your primary technologies.',
                              isDark,
                            ),
                    ),
                    const SizedBox(height: 16),

                    // Step 5: Work Experience
                    _buildSectionContainer(
                      title: '5. Work Experience (${_workExperiences.length})',
                      icon: Icons.business_center_outlined,
                      isDark: isDark,
                      child: _workExperiences.isNotEmpty
                          ? Column(
                              children: _workExperiences.map((exp) {
                                return Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: isDark ? AppColors.cardDark : Colors.grey.shade50,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: isDark ? AppColors.borderDark : AppColors.borderLight,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              exp.jobTitle,
                                              style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                color: isDark ? Colors.white : Colors.black,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              exp.companyName,
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const Icon(Icons.check_circle_outline, color: AppColors.successLight, size: 18),
                                    ],
                                  ),
                                );
                              }).toList(),
                            )
                          : _buildMissingBadge(
                              'No full-time work experience listed. Freshers can generate an entry-level ATS CV based on projects and education.',
                              isDark,
                            ),
                    ),
                    const SizedBox(height: 16),

                    // Step 6: Internships
                    _buildSectionContainer(
                      title: '6. Internship Experience (${_internships.length})',
                      icon: Icons.school_outlined,
                      isDark: isDark,
                      child: _internships.isNotEmpty
                          ? Column(
                              children: _internships.map((intern) {
                                return Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: isDark ? AppColors.cardDark : Colors.grey.shade50,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: isDark ? AppColors.borderDark : AppColors.borderLight,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              intern.jobTitle,
                                              style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                color: isDark ? Colors.white : Colors.black,
                                              ),
                                            ),
                                            Text(
                                              intern.companyName,
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const Icon(Icons.check_circle_outline, color: AppColors.successLight, size: 18),
                                    ],
                                  ),
                                );
                              }).toList(),
                            )
                          : Text(
                              'None specified in profile (optional).',
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                              ),
                            ),
                    ),
                    const SizedBox(height: 16),

                    // Step 7: Projects
                    _buildSectionContainer(
                      title: '7. Projects (${_projects.length})',
                      icon: Icons.folder_special_outlined,
                      isDark: isDark,
                      child: _projects.isNotEmpty
                          ? Column(
                              children: _projects.map((proj) {
                                return Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: isDark ? AppColors.cardDark : Colors.grey.shade50,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: isDark ? AppColors.borderDark : AppColors.borderLight,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        proj.title,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: isDark ? Colors.white : Colors.black,
                                        ),
                                      ),
                                      if (proj.technologies.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          'Tech: ${proj.technologies.join(', ')}',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: isDark ? AppColors.primaryDark : AppColors.primaryLight,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                );
                              }).toList(),
                            )
                          : _buildMissingBadge(
                              'No projects listed. Adding projects significantly boosts ATS rankings for technical roles.',
                              isDark,
                            ),
                    ),
                    const SizedBox(height: 16),

                    // Step 8: Education
                    _buildSectionContainer(
                      title: '8. Education (${_education.length})',
                      icon: Icons.account_balance_outlined,
                      isDark: isDark,
                      child: _education.isNotEmpty
                          ? Column(
                              children: _education.map((edu) {
                                return ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    edu.degree + (edu.fieldOfStudy.isNotEmpty ? ' in ${edu.fieldOfStudy}' : ''),
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                      color: isDark ? Colors.white : Colors.black,
                                    ),
                                  ),
                                  subtitle: Text(
                                    '${edu.institution} (${edu.startYear} - ${edu.endYear})',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                                    ),
                                  ),
                                );
                              }).toList(),
                            )
                          : _buildMissingBadge('No education details found in profile.', isDark),
                    ),
                    const SizedBox(height: 24),

                    // Error Banner if any
                    if (aiCvState.errorMessage != null) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: AppColors.error.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.error),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.error_outline, color: AppColors.error, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                aiCvState.errorMessage!,
                                style: const TextStyle(color: AppColors.error, fontSize: 13),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.close, color: AppColors.error, size: 18),
                              onPressed: () => ref.read(aiCvControllerProvider.notifier).clearError(),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],

                    // Generate Button
                    ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: double.infinity,
                        minHeight: 52,
                      ),
                      child: ElevatedButton.icon(
                        icon: Icon(
                          AiCvSubscriptionGuard.hasAccess(candidate)
                              ? Icons.auto_awesome
                              : Icons.lock_open_rounded,
                          size: 20,
                        ),
                        label: Text(
                          candidate.hasActivePaidPremium
                              ? 'Generate ATS Resume with AI'
                              : (candidate.isTrialActive
                                  ? 'Generate ATS Resume (Trial Preview)'
                                  : 'Unlock to Generate AI Resume'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            height: 1.25,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isDark ? AppColors.primaryDark : AppColors.primaryLight,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          elevation: 2,
                        ),
                        onPressed: aiCvState.isGenerating ? null : () => _generateCv(candidate),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Center(
                      child: Text(
                        '100% Machine-Readable • Single-Column ATS Format • Honest Data Only',
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                        ),
                      ),
                    ),
                    const SizedBox(height: 32),
                  ],
                ),
              ),

              // Animated Loading Overlay during Generation
              if (aiCvState.isGenerating)
                _buildLoadingOverlay(isDark),
            ],
          ),
        ),
      );
      },
    );
  }

  Widget _buildHeroBanner(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark
              ? [const Color(0xFF0A66C2), const Color(0xFF004182)]
              : [const Color(0xFF0A66C2), const Color(0xFF378FE9)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.18),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.auto_awesome, color: Colors.white, size: 28),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Automated ATS CV Creation',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Generate a certified ATS-friendly resume from your profile with industry action verbs and clean typography.',
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSavedCvBanner(AiCvModel savedCv, bool isDark) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? AppColors.cardDark : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.successLight.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          const Icon(Icons.verified, color: AppColors.successLight, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Saved ATS CV Available',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                Text(
                  'Role: ${savedCv.targetJobRole}',
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                  ),
                ),
              ],
            ),
          ),
          OutlinedButton(
            onPressed: () {
              ref.read(aiCvControllerProvider.notifier).setCurrentCv(savedCv);
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (context) => AiCvPreviewScreen(cv: savedCv),
                ),
              );
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.successLight,
              side: const BorderSide(color: AppColors.successLight),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: const Text('Open'),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionContainer({
    required String title,
    required IconData icon,
    required bool isDark,
    required Widget child,
    Widget? headerAction,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.surfaceDark : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? AppColors.borderDark : AppColors.borderLight,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: isDark ? AppColors.primaryDark : AppColors.primaryLight),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: isDark ? AppColors.textMainDark : AppColors.textMainLight,
                  ),
                ),
              ),
              if (headerAction != null) headerAction,
            ],
          ),
          const Divider(height: 20),
          child,
        ],
      ),
    );
  }

  Widget _buildDetailRow(IconData icon, String label, String value, bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 16, color: isDark ? AppColors.textSubDark : AppColors.textSubLight),
          const SizedBox(width: 8),
          Text(
            '$label: ',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13,
                color: isDark ? AppColors.textMainDark : AppColors.textMainLight,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMissingBadge(String text, bool isDark) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, color: AppColors.warning, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                color: isDark ? Colors.amber.shade200 : Colors.amber.shade900,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoadingOverlay(bool isDark) {
    return Container(
      color: Colors.black.withValues(alpha: 0.65),
      child: Center(
        child: Card(
          color: isDark ? AppColors.surfaceDark : Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          margin: const EdgeInsets.all(32),
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 50,
                  height: 50,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
                const SizedBox(height: 20),
                Text(
                  'Generating ATS Resume...',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : Colors.black,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Applying ATS action verbs, categorizing technical skills, and optimizing for recruiter parsing...',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

