import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../auth/models/candidate_model.dart';
import '../../controllers/candidate_controller.dart';
import '../../models/ai_cv_model.dart';
import '../../controllers/ai_cv_controller.dart';
import 'package:talentbay_candidate/features/payment/views/subscription_prompt_dialog.dart';
import '../../services/ai_cv_subscription_guard.dart';
import '../../utils/ats_cv_pdf_generator.dart';
import 'widgets/ai_cv_edit_dialogs.dart';

class AiCvPreviewScreen extends ConsumerStatefulWidget {
  final AiCvModel cv;

  const AiCvPreviewScreen({super.key, required this.cv});

  @override
  ConsumerState<AiCvPreviewScreen> createState() => _AiCvPreviewScreenState();
}

class _AiCvPreviewScreenState extends ConsumerState<AiCvPreviewScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late AiCvModel _cv;
  bool _isExporting = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _cv = widget.cv;
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _updateCv(AiCvModel updated) {
    setState(() {
      _cv = updated;
    });
    ref.read(aiCvControllerProvider.notifier).updateCv(updated);
  }

  Future<void> _downloadPdf() async {
    final candidate = ref.read(candidateControllerProvider).value;
    if (candidate == null || !candidate.hasActivePaidPremium) {
      SubscriptionPromptDialog.show(
        context,
        customTitle: 'AI CV CREATION (PREMIUM)',
        customMessage:
            'Remove the watermark and unlock your AI-generated CV. Upgrade to Premium to download and save your CV without the TalentBay Preview watermark.',
      );
      return;
    }

    setState(() => _isExporting = true);
    try {
      await AtsCvPdfGenerator.downloadAndOpenPdf(_cv, context);
      if (mounted) {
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
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Failed to download CV. Please try again.'),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _sharePdf() async {
    final candidate = ref.read(candidateControllerProvider).value;
    if (candidate == null || !candidate.hasActivePaidPremium) {
      SubscriptionPromptDialog.show(
        context,
        customTitle: 'AI CV CREATION (PREMIUM)',
        customMessage:
            'Remove the watermark and unlock your AI-generated CV. Upgrade to Premium to download and save your CV without the TalentBay Preview watermark.',
      );
      return;
    }

    try {
      await AtsCvPdfGenerator.sharePdf(_cv);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to share PDF: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  Future<void> _saveCv() async {
    final candidate = ref.read(candidateControllerProvider).value;
    if (candidate == null || !candidate.hasActivePaidPremium) {
      SubscriptionPromptDialog.show(
        context,
        customTitle: 'AI CV CREATION (PREMIUM)',
        customMessage:
            'Remove the watermark and unlock your AI-generated CV. Upgrade to Premium to download and save your CV without the TalentBay Preview watermark.',
      );
      return;
    }

    final success = await ref.read(aiCvControllerProvider.notifier).saveCurrentCv(_cv);
    if (mounted) {
      if (success) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('CV saved securely to your TalentBay profile!'),
            backgroundColor: AppColors.successLight,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save CV. Please try again.'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  Future<void> _applySummaryToProfile() async {
    final candidate = ref.read(candidateControllerProvider).value;
    if (candidate == null) return;

    try {
      final updated = candidate.copyWith(aboutMe: _cv.summary);
      await ref.read(candidateControllerProvider.notifier).updateProfileFields(
        candidate.uid,
        {'aboutMe': _cv.summary},
        updatedCandidate: updated,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Applied ATS Summary to your TalentBay profile!'),
            backgroundColor: AppColors.successLight,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to update profile: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final aiCvState = ref.watch(aiCvControllerProvider);
    final candidate = ref.watch(candidateControllerProvider).value;
    final hasAccess = AiCvSubscriptionGuard.hasAccess(candidate);

    if (!hasAccess) {
      return Scaffold(
        backgroundColor: isDark ? AppColors.backgroundDark : AppColors.surfaceLight,
        appBar: AppBar(
          title: const Text('ATS Resume Preview', style: TextStyle(fontWeight: FontWeight.bold)),
          backgroundColor: isDark ? AppColors.surfaceDark : Colors.white,
          foregroundColor: isDark ? Colors.white : Colors.black,
          elevation: 0,
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline, size: 64, color: AppColors.orangeAccent),
                const SizedBox(height: 16),
                Text(
                  'Platform Fee Required',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: isDark ? AppColors.textMainDark : AppColors.textMainLight,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'An active Premium subscription is required to preview AI CVs. Upgrade to Premium to view and manage your resumes.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                  ),
                ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  icon: const Icon(Icons.workspace_premium),
                  label: const Text('Upgrade to Premium'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isDark ? AppColors.primaryDark : AppColors.primaryLight,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () {
                    SubscriptionPromptDialog.show(
                      context,
                      customTitle: 'AI CV CREATION (PREMIUM)',
                      customMessage:
                          'AI CV Creation is an exclusive Premium feature. Upgrade to Premium to generate ATS-optimized resumes.',
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: isDark ? AppColors.backgroundDark : AppColors.surfaceLight,
      appBar: AppBar(
        title: const Text('ATS Resume Preview', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: isDark ? AppColors.surfaceDark : Colors.white,
        foregroundColor: isDark ? Colors.white : Colors.black,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Share PDF',
            icon: const Icon(Icons.share_outlined),
            onPressed: _sharePdf,
          ),
          IconButton(
            tooltip: 'Download PDF',
            icon: const Icon(Icons.download_outlined),
            onPressed: _downloadPdf,
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            onSelected: (val) {
              if (val == 'apply_summary') {
                _applySummaryToProfile();
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'apply_summary',
                child: Row(
                  children: [
                    Icon(Icons.sync, size: 18),
                    SizedBox(width: 8),
                    Text('Apply Summary to Profile'),
                  ],
                ),
              ),
            ],
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: isDark ? AppColors.primaryDark : AppColors.primaryLight,
          unselectedLabelColor: isDark ? AppColors.textSubDark : AppColors.textSubLight,
          indicatorColor: isDark ? AppColors.primaryDark : AppColors.primaryLight,
          tabs: const [
            Tab(icon: Icon(Icons.edit_note), text: 'Interactive Editor'),
            Tab(icon: Icon(Icons.picture_as_pdf), text: 'PDF Page Preview'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          // Tab 1: Interactive Editor with inline controls & regeneration
          _buildInteractiveView(isDark, aiCvState, candidate),

          // Tab 2: Native PDF Preview using PdfPreview
          _buildPdfPreviewWidget(candidate),
        ],
      ),
      bottomNavigationBar: _buildBottomActionBar(isDark, aiCvState),
    );
  }

  Widget _buildInteractiveView(bool isDark, AiCvState state, CandidateModel? candidate) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Watermark Notice Banner for Non-Paid Candidates
          if (candidate != null && !candidate.hasActivePaidPremium) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.orangeAccent.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.orangeAccent.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.water_drop_outlined, color: AppColors.orangeAccent, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'TalentBay watermark is active on PDF exports. Upgrade to Premium to export, download, or save clean PDFs.',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? AppColors.textMainDark : AppColors.textMainLight,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      SubscriptionPromptDialog.show(
                        context,
                        customTitle: 'AI CV CREATION (PREMIUM)',
                        customMessage:
                            'Remove the watermark and unlock your AI-generated CV. Upgrade to Premium to download and save your CV without the TalentBay Preview watermark.',
                      );
                    },
                    child: const Text('Upgrade'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // ATS Compatibility Status Indicator
          _buildAtsComplianceBadge(isDark),
          const SizedBox(height: 16),

          // Header Card
          _buildHeaderCard(isDark),
          const SizedBox(height: 16),

          // Summary Card
          _buildSummaryCard(isDark),
          const SizedBox(height: 16),

          // Skills Card
          _buildSkillsCard(isDark),
          const SizedBox(height: 16),

          // Work Experience Cards
          if (_cv.workExperience.isNotEmpty) ...[
            _buildExperienceSection(isDark),
            const SizedBox(height: 16),
          ],

          // Internships Cards (if any)
          if (_cv.internships.isNotEmpty) ...[
            _buildInternshipsSection(isDark),
            const SizedBox(height: 16),
          ],

          // Projects Cards
          if (_cv.projects.isNotEmpty) ...[
            _buildProjectsSection(isDark),
            const SizedBox(height: 16),
          ],

          // Education Card
          if (_cv.education.isNotEmpty) ...[
            _buildEducationSection(isDark),
            const SizedBox(height: 16),
          ],

          // Certifications
          if (_cv.certifications.isNotEmpty) ...[
            _buildCertificationsSection(isDark),
            const SizedBox(height: 16),
          ],

          // Achievements
          if (_cv.achievements.isNotEmpty) ...[
            _buildAchievementsSection(isDark),
            const SizedBox(height: 16),
          ],

          // Languages
          if (_cv.languages.isNotEmpty) ...[
            _buildLanguagesSection(isDark),
            const SizedBox(height: 24),
          ],

          const SizedBox(height: 40),
        ],
      ),
    );
  }

  Widget _buildAtsComplianceBadge(bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.successLight.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.successLight.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.verified, color: AppColors.successLight, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'ATS-Compliant: Standard typography, action verbs, and machine-readable single-column hierarchy.',
              style: TextStyle(
                fontSize: 12,
                color: isDark ? Colors.green.shade200 : Colors.green.shade900,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeaderCard(bool isDark) {
    return _buildCard(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _cv.fullName.toUpperCase(),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    if (_cv.targetJobRole.isNotEmpty)
                      Text(
                        _cv.targetJobRole.toUpperCase(),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isDark ? AppColors.primaryDark : AppColors.primaryLight,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.edit, size: 18),
                tooltip: 'Edit Contact Details',
                onPressed: () async {
                  final result = await AiCvEditDialogs.editPersonalInfo(
                    context,
                    fullName: _cv.fullName,
                    email: _cv.email,
                    phone: _cv.phone,
                    location: _cv.location,
                    targetJobRole: _cv.targetJobRole,
                  );
                  if (result != null) {
                    _updateCv(
                      _cv.copyWith(
                        fullName: result['fullName'],
                        targetJobRole: result['targetJobRole'],
                        email: result['email'],
                        phone: result['phone'],
                        location: result['location'],
                      ),
                    );
                  }
                },
              ),
            ],
          ),
          const Divider(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              if (_cv.email.isNotEmpty)
                _buildContactChip(Icons.email_outlined, _cv.email, isDark),
              if (_cv.phone.isNotEmpty)
                _buildContactChip(Icons.phone_outlined, _cv.phone, isDark),
              if (_cv.location.isNotEmpty)
                _buildContactChip(Icons.location_on_outlined, _cv.location, isDark),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildContactChip(IconData icon, String text, bool isDark) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: isDark ? AppColors.textSubDark : AppColors.textSubLight),
        const SizedBox(width: 4),
        Text(
          text,
          style: TextStyle(
            fontSize: 12,
            color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
          ),
        ),
      ],
    );
  }

  Widget _buildSummaryCard(bool isDark) {
    return _buildCard(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'PROFESSIONAL SUMMARY',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, letterSpacing: 0.5),
              ),
              Row(
                children: [
                  TextButton.icon(
                    icon: const Icon(Icons.auto_awesome, size: 14),
                    label: const Text('AI Rewrite', style: TextStyle(fontSize: 11)),
                    onPressed: () async {
                      await ref.read(aiCvControllerProvider.notifier).regenerateSection(
                        section: 'summary',
                        sectionData: {'summary': _cv.summary},
                        targetJobRole: _cv.targetJobRole,
                      );
                      setState(() {
                        _cv = ref.read(aiCvControllerProvider).currentCv ?? _cv;
                      });
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.edit, size: 16),
                    onPressed: () async {
                      final updated = await AiCvEditDialogs.editSummary(
                        context,
                        currentSummary: _cv.summary,
                      );
                      if (updated != null) {
                        _updateCv(_cv.copyWith(summary: updated));
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _cv.summary,
            style: TextStyle(
              fontSize: 13,
              height: 1.45,
              color: isDark ? AppColors.textMainDark : AppColors.textMainLight,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSkillsCard(bool isDark) {
    return _buildCard(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'TECHNICAL SKILLS',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, letterSpacing: 0.5),
          ),
          const SizedBox(height: 10),
          ..._cv.skillCategories.map((cat) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 8.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    cat.category,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: isDark ? AppColors.primaryDark : AppColors.primaryLight,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: cat.skills.map((s) {
                      return Chip(
                        label: Text(s, style: const TextStyle(fontSize: 11)),
                        backgroundColor: isDark ? AppColors.cardDark : AppColors.hoverLight,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: const EdgeInsets.all(4),
                      );
                    }).toList(),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildExperienceSection(bool isDark) {
    return _buildCard(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'WORK EXPERIENCE',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, letterSpacing: 0.5),
          ),
          const SizedBox(height: 10),
          ..._cv.workExperience.map((exp) {
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? AppColors.cardDark : Colors.grey.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: isDark ? AppColors.borderDark : AppColors.borderLight),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          exp.jobTitle,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                      ),
                      Text(
                        '${exp.startDate} - ${exp.endDate}',
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    exp.companyName,
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ...exp.bulletPoints.map((b) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('• ', style: TextStyle(fontWeight: FontWeight.bold)),
                            Expanded(child: Text(b, style: const TextStyle(fontSize: 12, height: 1.3))),
                          ],
                        ),
                      )),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton.icon(
                        icon: const Icon(Icons.auto_awesome, size: 14),
                        label: const Text('AI Polish Bullets', style: TextStyle(fontSize: 11)),
                        onPressed: () async {
                          await ref.read(aiCvControllerProvider.notifier).regenerateSection(
                            section: 'experience',
                            sectionData: {
                              'id': exp.id,
                              'jobTitle': exp.jobTitle,
                              'companyName': exp.companyName,
                              'description': exp.bulletPoints.join('\n'),
                            },
                          );
                          setState(() {
                            _cv = ref.read(aiCvControllerProvider).currentCv ?? _cv;
                          });
                        },
                      ),
                      IconButton(
                        icon: const Icon(Icons.edit, size: 16),
                        onPressed: () async {
                          final updated = await AiCvEditDialogs.editExperience(
                            context,
                            experience: exp,
                          );
                          if (updated != null) {
                            final list = _cv.workExperience.map((e) => e.id == exp.id ? updated : e).toList();
                            _updateCv(_cv.copyWith(workExperience: list));
                          }
                        },
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildInternshipsSection(bool isDark) {
    return _buildCard(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'INTERNSHIP EXPERIENCE',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, letterSpacing: 0.5),
          ),
          const SizedBox(height: 10),
          ..._cv.internships.map((intern) {
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? AppColors.cardDark : Colors.grey.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: isDark ? AppColors.borderDark : AppColors.borderLight),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          intern.jobTitle,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                      ),
                      Text(
                        '${intern.startDate} - ${intern.endDate}',
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    intern.companyName,
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ...intern.bulletPoints.map((b) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('• ', style: TextStyle(fontWeight: FontWeight.bold)),
                            Expanded(child: Text(b, style: const TextStyle(fontSize: 12, height: 1.3))),
                          ],
                        ),
                      )),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildProjectsSection(bool isDark) {
    return _buildCard(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'PROJECTS',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, letterSpacing: 0.5),
          ),
          const SizedBox(height: 10),
          ..._cv.projects.map((proj) {
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? AppColors.cardDark : Colors.grey.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: isDark ? AppColors.borderDark : AppColors.borderLight),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          proj.title,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                      ),
                      if (proj.role.isNotEmpty)
                        Text(
                          proj.role,
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                          ),
                        ),
                    ],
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
                  const SizedBox(height: 8),
                  ...proj.bulletPoints.map((b) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('• ', style: TextStyle(fontWeight: FontWeight.bold)),
                            Expanded(child: Text(b, style: const TextStyle(fontSize: 12, height: 1.3))),
                          ],
                        ),
                      )),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton.icon(
                        icon: const Icon(Icons.auto_awesome, size: 14),
                        label: const Text('AI Polish Bullets', style: TextStyle(fontSize: 11)),
                        onPressed: () async {
                          await ref.read(aiCvControllerProvider.notifier).regenerateSection(
                            section: 'project',
                            sectionData: {
                              'id': proj.id,
                              'title': proj.title,
                              'role': proj.role,
                              'technologies': proj.technologies,
                              'description': proj.bulletPoints.join('\n'),
                            },
                          );
                          setState(() {
                            _cv = ref.read(aiCvControllerProvider).currentCv ?? _cv;
                          });
                        },
                      ),
                      IconButton(
                        icon: const Icon(Icons.edit, size: 16),
                        onPressed: () async {
                          final updated = await AiCvEditDialogs.editProject(context, project: proj);
                          if (updated != null) {
                            final list = _cv.projects.map((p) => p.id == proj.id ? updated : p).toList();
                            _updateCv(_cv.copyWith(projects: list));
                          }
                        },
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildEducationSection(bool isDark) {
    return _buildCard(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'EDUCATION',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, letterSpacing: 0.5),
          ),
          const SizedBox(height: 8),
          ..._cv.education.map((edu) {
            return ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                edu.degree + (edu.fieldOfStudy.isNotEmpty ? ' in ${edu.fieldOfStudy}' : ''),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              subtitle: Text(
                '${edu.institution} (${edu.startYear} - ${edu.endYear})${edu.grade != null && edu.grade!.isNotEmpty ? ' • Grade: ${edu.grade}' : ''}',
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildCertificationsSection(bool isDark) {
    return _buildCard(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'CERTIFICATIONS',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, letterSpacing: 0.5),
          ),
          const SizedBox(height: 8),
          ..._cv.certifications.map((c) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  const Icon(Icons.workspace_premium, size: 16, color: AppColors.orangeAccent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${c.name} - ${c.organization}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                    ),
                  ),
                  if (c.issueDate.isNotEmpty)
                    Text(
                      c.issueDate,
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                      ),
                    ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildAchievementsSection(bool isDark) {
    return _buildCard(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'HONORS & ACHIEVEMENTS',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, letterSpacing: 0.5),
          ),
          const SizedBox(height: 8),
          ..._cv.achievements.map((ach) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('• ', style: TextStyle(fontWeight: FontWeight.bold)),
                  Expanded(child: Text(ach, style: const TextStyle(fontSize: 12))),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildLanguagesSection(bool isDark) {
    return _buildCard(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'LANGUAGES',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, letterSpacing: 0.5),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: _cv.languages.map((l) {
              return Chip(
                label: Text('${l.name}: ${l.proficiency}', style: const TextStyle(fontSize: 11)),
                backgroundColor: isDark ? AppColors.cardDark : AppColors.hoverLight,
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildCard({required bool isDark, required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.surfaceDark : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: isDark ? AppColors.borderDark : AppColors.borderLight),
      ),
      child: child,
    );
  }

  Widget _buildPdfPreviewWidget(CandidateModel? candidate) {
    final isPaid = candidate?.hasActivePaidPremium ?? false;
    return PdfPreview(
      build: (format) => AtsCvPdfGenerator.generatePdfBytes(_cv, isWatermarked: !isPaid),
      allowPrinting: isPaid,
      allowSharing: isPaid,
      canChangePageFormat: false,
      canChangeOrientation: false,
      canDebug: false,
      pdfFileName: 'ATS_Resume_${_cv.fullName.replaceAll(' ', '_')}.pdf',
    );
  }

  Widget _buildBottomActionBar(bool isDark, AiCvState state) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? AppColors.surfaceDark : Colors.white,
        border: Border(top: BorderSide(color: isDark ? AppColors.borderDark : AppColors.borderLight)),
      ),
      child: SafeArea(
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                label: Text(_cv.isSaved ? 'Saved' : 'Save to Profile'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _cv.isSaved ? AppColors.successLight : (isDark ? Colors.white : Colors.black),
                  side: BorderSide(
                    color: _cv.isSaved ? AppColors.successLight : (isDark ? AppColors.borderDark : AppColors.borderLight),
                  ),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: state.isSaving ? null : _saveCv,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ElevatedButton.icon(
                icon: _isExporting
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                    : const Icon(Icons.download, size: 18),
                label: const Text('Download PDF'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: isDark ? AppColors.primaryDark : AppColors.primaryLight,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: _isExporting ? null : _downloadPdf,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
