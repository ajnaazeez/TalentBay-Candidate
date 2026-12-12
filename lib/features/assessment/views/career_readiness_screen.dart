import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:uuid/uuid.dart';

import '../models/assessment_model.dart';
import '../repositories/assessment_repository.dart';
import '../services/assessment_service.dart';
import 'assessment_screen.dart';
import 'widgets/assessment_disclaimer_widget.dart';
import '../../candidate/controllers/candidate_controller.dart';
import '../../jobs/models/job_model.dart';
import '../../payment/views/subscription_prompt_dialog.dart';
import '../../../core/theme/app_colors.dart';

/// Structured representation of an AI roadmap step
class RoadmapStepItem {
  final int stepNumber;
  final String title;
  final String description;
  final String actionHeader;
  final List<String> actionItems;

  const RoadmapStepItem({
    required this.stepNumber,
    required this.title,
    required this.description,
    required this.actionHeader,
    required this.actionItems,
  });
}

class CareerReadinessScreen extends ConsumerStatefulWidget {
  final String? jobId;

  @visibleForTesting
  final JobModel? initialTargetJob;
  @visibleForTesting
  final Map<String, dynamic>? initialAiGuidance;

  const CareerReadinessScreen({
    super.key,
    this.jobId,
    this.initialTargetJob,
    this.initialAiGuidance,
  });

  @override
  ConsumerState<CareerReadinessScreen> createState() =>
      _CareerReadinessScreenState();
}

class _CareerReadinessScreenState
    extends ConsumerState<CareerReadinessScreen> {
  /// Client-side memory cache to provide 0ms instant display when returning to this screen
  static final Map<String, Map<String, dynamic>> _guidanceMemoryCache = {};
  static const _uuid = Uuid();

  bool _isLoadingAi = false;
  String? _aiError;
  String? _aiErrorCode;
  Map<String, dynamic>? _aiGuidance;
  JobModel? _targetJob;
  bool _isLoadingJob = false;

  /// Current request ID and input signature to maintain idempotent generation/retry lifecycle
  String? _currentRequestId;
  String? _lastGenerationSignature;

  /// Set of skill names whose detailed 4-step plan is expanded
  final Set<String> _expandedSkills = {};

  /// Scroll controller to allow auto-scrolling to roadmap when "Start Learning Plan" is tapped
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _roadmapKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _targetJob = widget.initialTargetJob;
    if (widget.initialAiGuidance != null) {
      _aiGuidance = widget.initialAiGuidance;
      _expandSkillsFromGuidance(widget.initialAiGuidance!, const {});
    }
    if (_targetJob == null && widget.jobId != null && widget.jobId!.isNotEmpty) {
      _loadJobDetails(widget.jobId!);
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadJobDetails(String jobId) async {
    setState(() => _isLoadingJob = true);
    try {
      final doc =
          await FirebaseFirestore.instance.collection('jobs').doc(jobId).get();
      if (doc.exists && doc.data() != null) {
        if (mounted) {
          setState(() {
            _targetJob = JobModel.fromMap(doc.data()!);
          });
        }
      }
    } catch (e) {
      debugPrint('Error loading job details for readiness: $e');
    } finally {
      if (mounted) setState(() => _isLoadingJob = false);
    }
  }

  Future<void> _fetchAiGuidance(
    Map<String, double> skillScores, {
    bool forceRefresh = false,
    bool isRetry = false,
  }) async {
    if (_isLoadingAi) return;

    // Check client entitlement
    final user = ref.read(candidateControllerProvider).value;
    if (user == null || !user.hasAssessmentAndCareerReadinessAccess) {
      setState(() {
        _isLoadingAi = false;
        _aiError =
            'Premium Required. AI Career Readiness guidance requires an active Premium subscription.';
        _aiErrorCode = 'permission-denied';
      });
      SubscriptionPromptDialog.show(
        context,
        customTitle: 'Premium Required',
        customMessage:
            'AI Career Readiness guidance requires an active Premium subscription. Upgrade to Premium for full access to tailored roadmaps.',
      );
      return;
    }
    final uid = user?.uid ?? 'anon';
    final scoresSignature = (skillScores.keys.toList()..sort())
        .map((k) => '$k:${skillScores[k]?.round()}')
        .join(',');
    final targetJobId = widget.jobId ?? _targetJob?.roleName ?? 'general';
    final cacheKey = '$uid|$targetJobId|$scoresSignature';

    if (!forceRefresh && !isRetry && _guidanceMemoryCache.containsKey(cacheKey)) {
      final cached = _guidanceMemoryCache[cacheKey]!;
      setState(() {
        _aiGuidance = cached;
        _isLoadingAi = false;
        _aiError = null;
        _aiErrorCode = null;
        _expandSkillsFromGuidance(cached, skillScores);
      });
      return;
    }

    // Determine request ID:
    // Generate new UUID v4 when:
    // - Explicit force refresh
    // - Input signature changes (target job or skill scores change)
    // - No prior request ID exists
    // - Not an explicit retry of the same in-flight or failed generation
    final currentSignature = '$targetJobId|$scoresSignature';
    final canReuseRetryId = isRetry && _aiErrorCode == 'unavailable';
    if (forceRefresh ||
        !canReuseRetryId ||
        _currentRequestId == null ||
        _lastGenerationSignature != currentSignature) {
      _currentRequestId = _uuid.v4();
      _lastGenerationSignature = currentSignature;
    }

    final requestId = _currentRequestId!;

    setState(() {
      _isLoadingAi = true;
      _aiError = null;
      _aiErrorCode = null;
    });

    try {
      final targetSkills = _targetJob != null
          ? (_targetJob!.skillsRequired.isNotEmpty
              ? _targetJob!.skillsRequired
              : _targetJob!.mustHaveSkills)
          : null;

      final guidance = await AssessmentService.getCareerReadinessGuidance(
        requestId: requestId,
        skillScores: skillScores,
        targetJobTitle: _targetJob?.roleName,
        targetJobSkills: targetSkills,
        forceRefresh: forceRefresh,
      );

      // Save to memory cache
      _guidanceMemoryCache[cacheKey] = guidance;

      if (mounted) {
        setState(() {
          _aiGuidance = guidance;
          _isLoadingAi = false;
          _aiError = null;
          _aiErrorCode = null;
          _expandSkillsFromGuidance(guidance, skillScores);
        });
      }
    } catch (e) {
      debugPrint('Career Readiness AI error: $e');
      if (!mounted) return;

      String? errorCode;
      String errorMessage = 'Failed to generate career readiness guidance.';

      if (e is FirebaseFunctionsException) {
        errorCode = e.code;
        errorMessage = e.message ?? errorMessage;
      } else {
        final errStr = e.toString().toLowerCase();
        if (errStr.contains('permission-denied') || errStr.contains('unauthorized') || errStr.contains('premium')) {
          errorCode = 'permission-denied';
          errorMessage = 'Premium Required. AI Career Readiness guidance requires an active Premium subscription.';
        } else if (errStr.contains('unavailable') || errStr.contains('currently being generated')) {
          errorCode = 'unavailable';
          errorMessage = 'Career readiness guidance is currently being generated. Please retry shortly.';
        }
      }

      // 1. Permission Denied / Premium Required: Show upgrade prompt
      if (errorCode == 'permission-denied' || errorCode == 'resource-exhausted') {
        setState(() {
          _aiGuidance = null;
          _isLoadingAi = false;
          _aiErrorCode = errorCode;
          _aiError = errorMessage.isNotEmpty
              ? errorMessage
              : 'Premium Required. AI Career Readiness guidance requires an active Premium subscription.';
        });
        SubscriptionPromptDialog.show(
          context,
          customTitle: 'Premium Required',
          customMessage: _aiError,
        );
        return;
      }

      // 3. Unavailable / Lock Contention: Keep request ID, show clear retry message
      if (errorCode == 'unavailable') {
        setState(() {
          _aiGuidance = null;
          _isLoadingAi = false;
          _aiErrorCode = errorCode;
          _aiError = 'Guidance is currently generating for your profile. Please tap "Try Again" in a moment.';
        });
        return;
      }

      // 4. Confirmed Offline Status Only: Gracefully fallback to local guidance
      final isOffline = e is SocketException ||
          (e is FirebaseFunctionsException && e.code == 'unavailable' && (e.message?.toLowerCase().contains('offline') ?? false)) ||
          e.toString().toLowerCase().contains('failed host lookup') ||
          e.toString().toLowerCase().contains('network is unreachable');

      if (isOffline) {
        final fallback = _generateLocalGuidance(skillScores);
        _guidanceMemoryCache[cacheKey] = fallback;
        setState(() {
          _aiGuidance = fallback;
          _isLoadingAi = false;
          _aiError = null;
          _aiErrorCode = null;
          _expandSkillsFromGuidance(fallback, skillScores);
        });
        return;
      }

      // 5. All other domain / function errors: Show error state without substituting local fallback
      setState(() {
        _aiGuidance = null;
        _isLoadingAi = false;
        _aiErrorCode = errorCode ?? 'error';
        _aiError = errorMessage;
      });
    }
  }

  Map<String, dynamic> _generateLocalGuidance(Map<String, double> skillScores) {
    final skillsToStrengthen = <Map<String, dynamic>>[];
    for (final entry in skillScores.entries) {
      final skill = entry.key;
      final score = entry.value.round();
      final guidance = score >= 75
          ? 'Strong foundation. Focus on advanced patterns, optimization, and system design.'
          : score >= 60
              ? 'Solid foundation. Practice practical scenarios and hands-on projects to boost your confidence.'
              : 'Great start. Strengthen core fundamentals and review key practical concepts.';

      skillsToStrengthen.add({
        'skill': skill,
        'score': score,
        'guidance': guidance,
        'roadmapSteps': [
          {
            'stepNumber': 1,
            'title': 'Build the basics',
            'description': 'Master core principles and fundamental concepts',
            'actionHeader': 'LEARN',
            'actionItems': [
              'Review core syntax and essential fundamentals of $skill',
              'Understand key terminology, best practices, and data structures',
              'Explore documentation and standard design patterns in $skill',
            ],
          },
          {
            'stepNumber': 2,
            'title': 'Practice hands-on',
            'description': 'Build practical projects and realistic mini-applications',
            'actionHeader': 'DO',
            'actionItems': [
              'Build 2-3 focused mini-projects implementing $skill features',
              'Solve real-world challenges and debug common edge cases',
              'Refactor existing code to adhere to clean code standards',
            ],
          },
          {
            'stepNumber': 3,
            'title': 'Go deeper',
            'description': 'Tackle performance, optimization, and edge cases',
            'actionHeader': 'FOCUS ON',
            'actionItems': [
              'Learn performance optimization techniques in $skill',
              'Study architectural patterns, modularity, and security standards',
              'Implement automated unit testing and error handling',
            ],
          },
          {
            'stepNumber': 4,
            'title': 'Check your progress',
            'description': 'Validate your improvement with practical assessments',
            'actionHeader': 'CHECK YOUR PROGRESS',
            'actionItems': [
              'Retake the $skill assessment to verify score improvement',
              'Showcase your projects in your candidate profile portfolio',
            ],
          },
        ],
      });
    }

    final targetJob = _targetJob?.roleName;
    final summary = skillScores.isNotEmpty
        ? 'You have demonstrated a solid technical foundation across ${skillScores.keys.join(', ')}. Targeted hands-on practice will help you reach full career readiness.'
        : 'Complete skill assessments to receive tailored learning paths for your career journey.';

    final advice = targetJob != null && targetJob.isNotEmpty
        ? 'To excel as a $targetJob, focus on mastering the key required technologies and building end-to-end projects that highlight both your technical proficiency and problem-solving ability.'
        : 'Maintain consistent daily practice across your assessed skills and validate your progress by retaking assessments as you build projects.';

    return {
      'overallSummary': summary,
      'skillsToStrengthen': skillsToStrengthen,
      'jobMatchAdvice': advice,
    };
  }

  void _expandSkillsFromGuidance(
    Map<String, dynamic> guidance,
    Map<String, double> skillScores,
  ) {
    final skillsList = guidance['skillsToStrengthen'] as List?;
    if (skillsList != null && skillsList.isNotEmpty) {
      for (var item in skillsList) {
        if (item is Map) {
          final sName = item['skill']?.toString();
          if (sName != null && sName.isNotEmpty) {
            _expandedSkills.add(sName.toLowerCase().trim());
          }
        }
      }
    }
    for (var sName in skillScores.keys) {
      if (sName.isNotEmpty) {
        _expandedSkills.add(sName.toLowerCase().trim());
      }
    }
  }

  void _scrollToRoadmap(String skillName) {
    setState(() {
      _expandedSkills.add(skillName.toLowerCase().trim());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_roadmapKey.currentContext != null) {
        Scrollable.ensureVisible(
          _roadmapKey.currentContext!,
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeInOut,
        );
      }
    });
  }

  /// Parses raw roadmap steps (supports both structured JSON and plain string arrays)
  List<RoadmapStepItem> _parseSteps(dynamic rawSteps, String skillName) {
    if (rawSteps is! List || rawSteps.isEmpty) {
      return _generateDefaultSteps(skillName);
    }

    final parsed = <RoadmapStepItem>[];

    for (int i = 0; i < rawSteps.length; i++) {
      final item = rawSteps[i];

      if (item is Map) {
        // Structured JSON format from Cloud Function
        final stepNum = (item['stepNumber'] is num)
            ? (item['stepNumber'] as num).toInt()
            : (i + 1);
        final title = item['title']?.toString() ?? _defaultTitleForStep(stepNum);
        final description = item['description']?.toString() ?? '';
        final actionHeader =
            item['actionHeader']?.toString() ?? _defaultHeaderForStep(stepNum);
        final actionItems = (item['actionItems'] as List? ?? [])
            .map((s) => s.toString())
            .where((s) => s.isNotEmpty)
            .toList();

        parsed.add(
          RoadmapStepItem(
            stepNumber: stepNum,
            title: title,
            description: description,
            actionHeader: actionHeader,
            actionItems: actionItems.isNotEmpty
                ? actionItems
                : ['Focus on fundamental concepts and practical application.'],
          ),
        );
      } else if (item is String) {
        // Plain string format parsing (backward compatible)
        final cleanText = item.replaceAll(RegExp(r'^\d+[\.\)]\s*'), '').trim();
        final stepNum = i + 1;
        final title = _defaultTitleForStep(stepNum);
        final actionHeader = _defaultHeaderForStep(stepNum);
        final items = _extractActionBullets(cleanText);

        parsed.add(
          RoadmapStepItem(
            stepNumber: stepNum,
            title: title,
            description: cleanText.length > 80
                ? '${cleanText.substring(0, 77)}...'
                : cleanText,
            actionHeader: actionHeader,
            actionItems: items,
          ),
        );
      }
    }

    return parsed;
  }

  String _defaultTitleForStep(int stepNum) {
    switch (stepNum) {
      case 1:
        return 'Build the basics';
      case 2:
        return 'Practice';
      case 3:
        return 'Go deeper';
      case 4:
        return 'Check your progress';
      default:
        return 'Step $stepNum';
    }
  }

  String _defaultHeaderForStep(int stepNum) {
    switch (stepNum) {
      case 1:
        return 'LEARN';
      case 2:
        return 'DO';
      case 3:
        return 'FOCUS ON';
      case 4:
        return 'CHECK YOUR PROGRESS';
      default:
        return 'ACTION ITEMS';
    }
  }

  List<String> _extractActionBullets(String text) {
    if (text.contains('•') || text.contains('- ')) {
      return text
          .split(RegExp(r'[•\-]\s*'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
    }

    // Split long sentence by key delimiters like " such as ", ", ", or " and "
    final parts = text
        .split(RegExp(r'(?:,?\s+such as\s+|,?\s+including\s+|,|;|\band\b)'))
        .map((s) => s.trim())
        .where((s) => s.length > 3)
        .toList();

    if (parts.length >= 2) {
      return parts;
    }

    return [text];
  }

  List<RoadmapStepItem> _generateDefaultSteps(String skillName) {
    return [
      RoadmapStepItem(
        stepNumber: 1,
        title: 'Build the basics',
        description: 'Review core definitions, formulas, and fundamental concepts.',
        actionHeader: 'LEARN',
        actionItems: [
          'Core principles & vocabulary',
          'Foundational syntax or design patterns',
        ],
      ),
      RoadmapStepItem(
        stepNumber: 2,
        title: 'Practice',
        description: 'Apply concepts through hands-on exercises and micro-projects.',
        actionHeader: 'DO',
        actionItems: [
          'Build a small sample project',
          'Solve practical exercise scenarios',
        ],
      ),
      RoadmapStepItem(
        stepNumber: 3,
        title: 'Go deeper',
        description: 'Explore advanced optimizations and best practices.',
        actionHeader: 'FOCUS ON',
        actionItems: [
          'Performance optimization',
          'Industry standard workflow patterns',
        ],
      ),
      RoadmapStepItem(
        stepNumber: 4,
        title: 'Check your progress',
        description: 'Verify your skills with an updated assessment.',
        actionHeader: 'CHECK YOUR PROGRESS',
        actionItems: [
          'Retake skill assessment to verify score improvement',
        ],
      ),
    ];
  }

  void _showReassessModal(
    BuildContext context,
    Map<String, double> candidateSkillScores,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? Colors.grey[900]! : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black;

    // Collect all job required skills or assessed skills
    final allSkills = <String>{};
    if (_targetJob != null) {
      final req = _targetJob!.skillsRequired.isNotEmpty
          ? _targetJob!.skillsRequired
          : _targetJob!.mustHaveSkills;
      allSkills.addAll(req);
    }
    allSkills.addAll(candidateSkillScores.keys);

    showModalBottomSheet(
      context: context,
      backgroundColor: cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Select Skill to Assess',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: textColor,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Retake an assessment after revising to measure your progress.',
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? Colors.grey[400] : Colors.grey[600],
                ),
              ),
              const SizedBox(height: 16),
              if (allSkills.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(child: Text('No skills available yet.')),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: allSkills.length,
                    separatorBuilder: (_, index) => const Divider(height: 1),
                    itemBuilder: (context, idx) {
                      final skill = allSkills.elementAt(idx);
                      final currentScore = candidateSkillScores[skill];

                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          skill,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: textColor,
                          ),
                        ),
                        subtitle: Text(
                          currentScore != null
                              ? 'Current score: ${currentScore.toInt()}%'
                              : 'Not assessed yet',
                          style: TextStyle(
                            fontSize: 12,
                            color: currentScore != null
                                ? (currentScore >= 70
                                    ? Colors.green
                                    : Colors.orange)
                                : Colors.grey,
                          ),
                        ),
                        trailing: Icon(
                          Icons.arrow_forward_ios,
                          size: 14,
                          color: AppColors.primaryBrand,
                        ),
                        onTap: () {
                          Navigator.pop(ctx);
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => AssessmentScreen(
                                skill: skill,
                                difficulty: 'Medium',
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  ({Color background, Color foreground}) _resolveScoreBadgeColors(
    double score,
    bool isDark,
  ) {
    if (score >= 75) {
      return (
        background: isDark ? const Color(0xFF14532D) : const Color(0xFFDCFCE7),
        foreground: isDark ? AppColors.successDark : AppColors.successLight,
      );
    }
    if (score >= 50) {
      return (
        background: isDark ? const Color(0xFF1E3A8A) : const Color(0xFFDBEAFE),
        foreground: isDark ? AppColors.accentDark : AppColors.primaryLight,
      );
    }
    return (
      background: isDark ? const Color(0xFF3B2D13) : const Color(0xFFFEF3C7),
      foreground: isDark ? AppColors.orangeAccentDark : const Color(0xFFB45309),
    );
  }

  ({Color background, Color foreground, String label, String reason})
      _resolveSkillPriorityStyle(
    double? score,
    bool isUnassessed,
    bool isDark,
  ) {
    if (isUnassessed) {
      return (
        background: isDark ? const Color(0xFF3B2D13) : const Color(0xFFFEF3C7),
        foreground: isDark ? AppColors.orangeAccentDark : const Color(0xFFB45309),
        label: 'Not assessed yet',
        reason:
            'Required for this role but not evaluated yet. Assess to establish baseline.',
      );
    }
    final s = score ?? 0;
    if (s >= 80) {
      return (
        background: isDark ? const Color(0xFF14532D) : const Color(0xFFDCFCE7),
        foreground: isDark ? AppColors.successDark : AppColors.successLight,
        label: 'Already strong',
        reason:
            'Great score! Review advanced practical topics to keep skills sharp.',
      );
    }
    if (s >= 60) {
      return (
        background: isDark ? const Color(0xFF1E3A8A) : const Color(0xFFDBEAFE),
        foreground: isDark ? AppColors.accentDark : AppColors.primaryLight,
        label: 'Good start',
        reason:
            'Solid foundation. Practice practical scenarios to boost your confidence.',
      );
    }
    return (
      background: isDark ? const Color(0xFF451A03) : const Color(0xFFFFEDD5),
      foreground: isDark ? AppColors.orangeAccentDark : const Color(0xFFC2410C),
      label: 'Needs improvement',
      reason: 'This is one of your priority focus areas to strengthen.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final candidate = ref.watch(candidateControllerProvider).value;
    final uid = (Firebase.apps.isNotEmpty
            ? FirebaseAuth.instance.currentUser?.uid
            : null) ??
        candidate?.uid;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final bgColor = theme.scaffoldBackgroundColor;
    final cardColor = isDark ? AppColors.cardDark : AppColors.cardLight;
    final nestedSurfaceColor =
        isDark ? AppColors.backgroundDark : AppColors.surfaceLight;
    final textColor = theme.colorScheme.onSurface;
    final subTextColor =
        isDark ? AppColors.textSubDark : AppColors.textSubLight;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;

    if (uid == null) {
      return Scaffold(
        backgroundColor: bgColor,
        appBar: AppBar(
          title: Text(
            'Prepare for Role',
            style: TextStyle(
              color: textColor,
              fontWeight: FontWeight.bold,
              fontSize: 18,
            ),
          ),
          backgroundColor: bgColor,
          elevation: 0,
          scrolledUnderElevation: 0,
          iconTheme: IconThemeData(color: textColor),
        ),
        body: Center(
          child: Text(
            'Please log in to view performance.',
            style: TextStyle(color: textColor),
          ),
        ),
      );
    }

    final assessmentsAsync = ref.watch(candidateAssessmentsProvider(uid));

    if (_isLoadingJob) {
      return Scaffold(
        backgroundColor: bgColor,
        appBar: AppBar(
          title: Text(
            'Prepare for Role',
            style: TextStyle(
              color: textColor,
              fontWeight: FontWeight.bold,
              fontSize: 18,
            ),
          ),
          backgroundColor: bgColor,
          elevation: 0,
          scrolledUnderElevation: 0,
          iconTheme: IconThemeData(color: textColor),
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: Text(
          _targetJob != null ? 'Prepare for Role' : 'Personal Preparation Plan',
          style: TextStyle(
            color: textColor,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
        backgroundColor: bgColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        iconTheme: IconThemeData(color: textColor),
      ),
      body: Builder(
        builder: (context) {
          if (assessmentsAsync.isLoading && !assessmentsAsync.hasValue) {
            return const Center(child: CircularProgressIndicator());
          }
          if (assessmentsAsync.hasError && !assessmentsAsync.hasValue) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Could not load your assessment history. Please try again.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: textColor, fontSize: 14),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () =>
                          ref.invalidate(candidateAssessmentsProvider(uid)),
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            );
          }

          final assessments = assessmentsAsync.value ?? <AssessmentResult>[];
          final skillScores =
              AssessmentRepository.extractLatestSkillScores(assessments);
          final overallReadiness =
              AssessmentRepository.calculateOverallPerformance(skillScores);

          // Job required skills (if target job)
          final requiredJobSkills = _targetJob != null
              ? (_targetJob!.skillsRequired.isNotEmpty
                  ? _targetJob!.skillsRequired
                  : _targetJob!.mustHaveSkills)
              : <String>[];

          final jobSkillMatch = _targetJob != null
              ? AssessmentRepository.calculateJobSkillMatch(
                  candidateSkillScores: skillScores,
                  requiredSkills: requiredJobSkills,
                )
              : overallReadiness;

          // Identify unassessed required skills
          final unassessedSkills = requiredJobSkills.where((reqSkill) {
            final normalizedKey = reqSkill.trim().toLowerCase();
            return !skillScores.keys.any((k) => k.trim().toLowerCase() == normalizedKey);
          }).toList();

          // Auto-trigger AI guidance fetch if guidance is null, not loading, and candidate has premium access
          final hasAccess = candidate?.hasAssessmentAndCareerReadinessAccess ?? false;
          final hasGuidanceInput =
              skillScores.isNotEmpty || requiredJobSkills.isNotEmpty;
          if (hasAccess &&
              _aiGuidance == null &&
              !_isLoadingAi &&
              _aiError == null &&
              hasGuidanceInput &&
              !_isLoadingJob) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _fetchAiGuidance(skillScores);
            });
          }

          return SingleChildScrollView(
            controller: _scrollController,
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (candidate != null && !candidate.hasAssessmentAndCareerReadinessAccess) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.primaryBrand.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.primaryBrand.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.lock_outline_rounded,
                              size: 18,
                              color: AppColors.primaryBrand,
                            ),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'PREMIUM REQUIRED',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w900,
                                  color: AppColors.primaryBrand,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'AI-powered personalized career roadmaps and readiness guidance require an active Premium subscription.',
                          style: TextStyle(
                            fontSize: 12,
                            color: subTextColor,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            onPressed: () => SubscriptionPromptDialog.show(
                              context,
                              customTitle: 'Premium Required',
                              customMessage:
                                  'AI Career Readiness guidance requires an active Premium subscription. Upgrade to Premium for full access to tailored roadmaps.',
                            ),
                            icon: const Icon(Icons.star, size: 16),
                            label: const Text('UPGRADE TO PREMIUM'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primaryBrand,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // 1. TOP PREPARATION HERO SUMMARY CARD
                _buildHeroHeaderCard(
                  context,
                  jobTitle: _targetJob?.roleName,
                  companyName: _targetJob?.companyName,
                  matchScore: jobSkillMatch,
                  overallReadiness: overallReadiness,
                  unassessedCount: unassessedSkills.length,
                  totalAssessedCount: skillScores.length,
                  cardColor: cardColor,
                  borderColor: borderColor,
                  textColor: textColor,
                  subTextColor: subTextColor,
                  isDark: isDark,
                ),
                const SizedBox(height: 16),

                // 2. "START HERE" TOP FOCUS BANNER
                _buildStartHereBanner(
                  context,
                  skillScores: skillScores,
                  unassessedSkills: unassessedSkills,
                  cardColor: cardColor,
                  borderColor: borderColor,
                  textColor: textColor,
                  subTextColor: subTextColor,
                  isDark: isDark,
                ),
                const SizedBox(height: 20),

                // 3. YOUR PREPARATION PRIORITIES (Skills You Can Strengthen)
                _buildPrioritySkillsSection(
                  context,
                  skillScores: skillScores,
                  requiredJobSkills: requiredJobSkills,
                  unassessedSkills: unassessedSkills,
                  cardColor: cardColor,
                  borderColor: borderColor,
                  textColor: textColor,
                  subTextColor: subTextColor,
                  isDark: isDark,
                ),
                const SizedBox(height: 24),

                // 4. ACTIONABLE AI IMPROVEMENT ROADMAP SECTION
                Container(key: _roadmapKey),
                _buildAiRoadmapSection(
                  context,
                  skillScores: skillScores,
                  hasAccess: hasAccess,
                  hasRequiredJobSkills: requiredJobSkills.isNotEmpty,
                  cardColor: cardColor,
                  nestedSurfaceColor: nestedSurfaceColor,
                  borderColor: borderColor,
                  textColor: textColor,
                  subTextColor: subTextColor,
                  isDark: isDark,
                ),
                const SizedBox(height: 24),

                // 5. READY TO CHECK YOUR PROGRESS? CTA
                _buildReassessCtaCard(
                  context,
                  skillScores: skillScores,
                  cardColor: cardColor,
                  borderColor: borderColor,
                  textColor: textColor,
                  subTextColor: subTextColor,
                  isDark: isDark,
                ),
                const SizedBox(height: 20),

                // 6. SUBTLE AI DISCLAIMER
                _buildSubtleAiDisclaimer(isDark: isDark),
                const SizedBox(height: 32),
              ],
            ),
          );
        },
      ),
    );
  }

  /// 1. Hero Summary Header Widget
  Widget _buildHeroHeaderCard(
    BuildContext context, {
    required String? jobTitle,
    required String? companyName,
    required double matchScore,
    required double overallReadiness,
    required int unassessedCount,
    required int totalAssessedCount,
    required Color cardColor,
    required Color borderColor,
    required Color textColor,
    required Color subTextColor,
    required bool isDark,
  }) {
    final displayScore = jobTitle != null ? matchScore : overallReadiness;
    final primaryAccent = Theme.of(context).colorScheme.primary;
    final badgeStyle = _resolveScoreBadgeColors(displayScore, isDark);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      jobTitle != null ? 'PREPARE FOR' : 'PREPARATION SUMMARY',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: primaryAccent,
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      jobTitle ?? 'Role Readiness Plan',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: textColor,
                      ),
                    ),
                    if (companyName != null && companyName.isNotEmpty)
                      Text(
                        companyName,
                        style: TextStyle(fontSize: 12, color: subTextColor),
                      ),
                  ],
                ),
              ),

              // Match / Readiness Score Badge
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: badgeStyle.background,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    Text(
                      '${displayScore.toInt()}%',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        color: badgeStyle.foreground,
                      ),
                    ),
                    Text(
                      jobTitle != null ? 'SKILL MATCH' : 'READINESS',
                      style: TextStyle(
                        fontSize: 8,
                        fontWeight: FontWeight.w800,
                        color: badgeStyle.foreground,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            jobTitle != null
                ? 'You\'re on a good start. Strengthen these key focus skills to improve your match score and readiness for this role.'
                : 'You\'re on a good start. Strengthen these key focus skills to maximize your overall career readiness.',
            style: TextStyle(
              fontSize: 13,
              color: subTextColor,
              height: 1.35,
            ),
          ),
          if (unassessedCount > 0) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF451A03)
                    : const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF78350F)
                      : const Color(0xFFFDE68A),
                ),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline,
                      size: 15, color: Color(0xFFD97706)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '$unassessedCount required skill${unassessedCount == 1 ? '' : 's'} haven\'t been assessed yet',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? const Color(0xFFFDE68A)
                            : const Color(0xFF92400E),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 2. "START HERE" Top Priority Focus Card Widget
  Widget _buildStartHereBanner(
    BuildContext context, {
    required Map<String, double> skillScores,
    required List<String> unassessedSkills,
    required Color cardColor,
    required Color borderColor,
    required Color textColor,
    required Color subTextColor,
    required bool isDark,
  }) {
    if (skillScores.isEmpty && unassessedSkills.isEmpty) {
      return const SizedBox.shrink();
    }

    // Determine top focus skill: unassessed skill first, or skill with lowest score
    String topSkill;
    String topScoreLabel;
    String recommendation;
    double? topSkillScore;
    final bool topIsUnassessed = unassessedSkills.isNotEmpty;

    if (topIsUnassessed) {
      topSkill = unassessedSkills.first;
      topScoreLabel = 'Not assessed yet';
      recommendation =
          'Take this assessment first to discover your baseline readiness.';
    } else {
      final sortedAssessed = skillScores.entries.toList()
        ..sort((a, b) => a.value.compareTo(b.value));
      topSkill = sortedAssessed.first.key;
      topSkillScore = sortedAssessed.first.value;
      topScoreLabel = '${topSkillScore.toInt()}%';
      recommendation =
          'Start with core concepts and fundamental topics to quickly raise your score.';
    }

    final theme = Theme.of(context);
    final primaryAccent = theme.colorScheme.primary;
    final onPrimary = theme.colorScheme.onPrimary;
    final statusStyle =
        _resolveSkillPriorityStyle(topSkillScore, topIsUnassessed, isDark);

    const double buttonHeight = 44;
    const double buttonGap = 10;
    const double buttonRadius = 8;
    const buttonTextStyle = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
    );

    Widget buildViewPlanButton() {
      return SizedBox(
        height: buttonHeight,
        child: ElevatedButton(
          key: const Key('recommended_view_plan_button'),
          onPressed: () => _scrollToRoadmap(topSkill),
          style: ElevatedButton.styleFrom(
            backgroundColor: primaryAccent,
            foregroundColor: onPrimary,
            elevation: 0,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            minimumSize: const Size(0, buttonHeight),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(buttonRadius),
            ),
            textStyle: buttonTextStyle,
          ),
          child: const FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('View Plan', maxLines: 1, softWrap: false),
          ),
        ),
      );
    }

    Widget buildStartLearningPlanButton() {
      return SizedBox(
        height: buttonHeight,
        child: OutlinedButton(
          key: const Key('recommended_start_learning_plan_button'),
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => AssessmentScreen(
                  skill: topSkill,
                  difficulty: 'Medium',
                ),
              ),
            );
          },
          style: OutlinedButton.styleFrom(
            foregroundColor: textColor,
            backgroundColor: cardColor,
            side: BorderSide(color: borderColor),
            elevation: 0,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            minimumSize: const Size(0, buttonHeight),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(buttonRadius),
            ),
            textStyle: buttonTextStyle,
          ),
          child: const FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('Start Learning Plan', maxLines: 1, softWrap: false),
          ),
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: primaryAccent,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'START HERE',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: onPrimary,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Recommended First Focus',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: subTextColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  topSkill,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusStyle.background,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  topScoreLabel,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: statusStyle.foreground,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            recommendation,
            style: TextStyle(fontSize: 12, color: subTextColor),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(1.0);
              final shouldStack = constraints.maxWidth < 270 || textScale > 1.3;

              if (shouldStack) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    buildViewPlanButton(),
                    const SizedBox(height: buttonGap),
                    buildStartLearningPlanButton(),
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(child: buildViewPlanButton()),
                  const SizedBox(width: buttonGap),
                  Expanded(child: buildStartLearningPlanButton()),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  /// 3. Preparation Priorities (Skills You Can Strengthen) Widget
  Widget _buildPrioritySkillsSection(
    BuildContext context, {
    required Map<String, double> skillScores,
    required List<String> requiredJobSkills,
    required List<String> unassessedSkills,
    required Color cardColor,
    required Color borderColor,
    required Color textColor,
    required Color subTextColor,
    required bool isDark,
  }) {
    final sortedAssessed = skillScores.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Your Preparation Priorities',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: textColor,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'Sorted by priority',
              style: TextStyle(fontSize: 11, color: subTextColor),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Focus on skills with lower scores or unassessed gaps first.',
          style: TextStyle(fontSize: 12, color: subTextColor),
        ),
        const SizedBox(height: 12),

        // Render Unassessed Skills Cards
        if (unassessedSkills.isNotEmpty)
          ...unassessedSkills.map((skill) {
            return _buildSkillPriorityCard(
              context,
              skillName: skill,
              score: null,
              isUnassessed: true,
              cardColor: cardColor,
              borderColor: borderColor,
              textColor: textColor,
              subTextColor: subTextColor,
              isDark: isDark,
            );
          }),

        // Render Assessed Skills Cards
        ...sortedAssessed.map((entry) {
          return _buildSkillPriorityCard(
            context,
            skillName: entry.key,
            score: entry.value,
            isUnassessed: false,
            cardColor: cardColor,
            borderColor: borderColor,
            textColor: textColor,
            subTextColor: subTextColor,
            isDark: isDark,
          );
        }),
      ],
    );
  }

  Widget _buildSkillPriorityCard(
    BuildContext context, {
    required String skillName,
    required double? score,
    required bool isUnassessed,
    required Color cardColor,
    required Color borderColor,
    required Color textColor,
    required Color subTextColor,
    required bool isDark,
  }) {
    final statusStyle =
        _resolveSkillPriorityStyle(score, isUnassessed, isDark);
    final statusLabel = statusStyle.label;
    final statusBg = statusStyle.background;
    final statusFg = statusStyle.foreground;
    final reasonText = statusStyle.reason;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: borderColor,
        ),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(14.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        skillName,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: textColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: statusBg,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          statusLabel,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: statusFg,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      score != null ? '${score.toInt()}%' : '--',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: textColor,
                      ),
                    ),
                  ],
                ),
                if (!isUnassessed) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (score! / 100).clamp(0.0, 1.0),
                      backgroundColor:
                          isDark ? Colors.grey[800] : Colors.grey[200],
                      color: statusFg,
                      minHeight: 6,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  reasonText,
                  style: TextStyle(fontSize: 11, color: subTextColor),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 4. Actionable AI Improvement Roadmap Section Widget
  Widget _buildAiRoadmapSection(
    BuildContext context, {
    required Map<String, double> skillScores,
    required bool hasAccess,
    required bool hasRequiredJobSkills,
    required Color cardColor,
    required Color nestedSurfaceColor,
    required Color borderColor,
    required Color textColor,
    required Color subTextColor,
    required bool isDark,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'AI Step-by-Step Roadmap',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: textColor,
                ),
              ),
            ),
            if (_aiGuidance != null)
              IconButton(
                icon: const Icon(Icons.refresh, size: 18),
                onPressed: () => _fetchAiGuidance(skillScores, forceRefresh: true),
                tooltip: 'Refresh AI Roadmap',
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Actionable steps designed to systematically improve your readiness.',
          style: TextStyle(fontSize: 12, color: subTextColor),
        ),
        const SizedBox(height: 12),

        // Loading State
        if (_isLoadingAi)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              children: [
                CircularProgressIndicator(color: AppColors.primaryBrand),
                const SizedBox(height: 16),
                Text(
                  'Creating your career roadmap...',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Analyzing your skill scores and building step-by-step action plans',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: subTextColor),
                ),
              ],
            ),
          ),

        // Error State
        if (_aiError != null && !_isLoadingAi)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              children: [
                Text(
                  _aiError!,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: subTextColor),
                ),
                const SizedBox(height: 12),
                if (_aiErrorCode == 'resource-exhausted' || _aiErrorCode == 'permission-denied')
                  ElevatedButton.icon(
                    onPressed: () => SubscriptionPromptDialog.show(
                      context,
                      customTitle: _aiErrorCode == 'resource-exhausted' ? 'AI Quota Reached' : 'Platform Fee Required',
                      customMessage: _aiError,
                    ),
                    icon: const Icon(Icons.star, size: 16),
                    label: const Text('Upgrade to Premium'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryBrand,
                      foregroundColor: Colors.white,
                    ),
                  )
                else
                  OutlinedButton.icon(
                    onPressed: () => _fetchAiGuidance(skillScores, isRetry: true),
                    icon: const Icon(Icons.refresh, size: 16),
                    label: const Text('Try Again'),
                  ),
              ],
            ),
          ),

        // Empty Assessment State (for entitled users before completing any assessment)
        if (hasAccess &&
            skillScores.isEmpty &&
            !hasRequiredJobSkills &&
            _aiGuidance == null &&
            !_isLoadingAi &&
            _aiError == null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              children: [
                Text(
                  'Complete at least one skill assessment to generate your personalized AI career roadmap.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: subTextColor),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.assignment_outlined, size: 16),
                  label: const Text('Go to Assessments'),
                ),
              ],
            ),
          ),

        // Loaded AI Content State
        if (_aiGuidance != null && !_isLoadingAi) ...[
          // Overall Summary Banner
          if (_aiGuidance!['overallSummary'] != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: nestedSurfaceColor,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderColor),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.auto_awesome,
                    size: 18,
                    color: AppColors.primaryBrand,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'AI SUMMARY',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primaryBrand,
                            letterSpacing: 0.5,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _aiGuidance!['overallSummary'].toString(),
                          style: TextStyle(
                            fontSize: 12,
                            color: textColor,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

          // Skill Roadmaps
          if (_aiGuidance!['skillsToStrengthen'] is List) ...[
            ...(_aiGuidance!['skillsToStrengthen'] as List).map((item) {
              if (item is! Map) return const SizedBox.shrink();

              final skillName = item['skill']?.toString() ?? 'Skill';
              final guidanceText = item['guidance']?.toString() ?? '';
              final steps = _parseSteps(item['roadmapSteps'], skillName);

              final isExpanded =
                  _expandedSkills.contains(skillName.toLowerCase().trim());

              if (!isExpanded) {
                return const SizedBox.shrink(); // Progressive disclosure: only rendered when expanded
              }

              return Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.35),
                    width: 1.5,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 1),
                                child: Icon(
                                  Icons.map_outlined,
                                  size: 18,
                                  color: AppColors.primaryBrand,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  skillName.toUpperCase(),
                                  softWrap: true,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w900,
                                    color: textColor,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColors.primaryBrand.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'YOUR PLAN',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: AppColors.primaryBrand,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (guidanceText.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        guidanceText,
                        style: TextStyle(fontSize: 12, color: subTextColor),
                      ),
                    ],
                    const SizedBox(height: 16),

                    // Render 4 Actionable Steps
                    ...steps.map((step) {
                      return _buildStepCard(
                        context,
                        step: step,
                        cardColor: nestedSurfaceColor,
                        borderColor: borderColor,
                        textColor: textColor,
                        subTextColor: subTextColor,
                        isDark: isDark,
                      );
                    }),
                  ],
                ),
              );
            }),
          ],
        ],
      ],
    );
  }

  /// Single Actionable Step Card
  Widget _buildStepCard(
    BuildContext context, {
    required RoadmapStepItem step,
    required Color cardColor,
    required Color borderColor,
    required Color textColor,
    required Color subTextColor,
    required bool isDark,
  }) {
    IconData stepIcon;
    switch (step.stepNumber) {
      case 1:
        stepIcon = Icons.menu_book_rounded;
        break;
      case 2:
        stepIcon = Icons.code_rounded;
        break;
      case 3:
        stepIcon = Icons.psychology_rounded;
        break;
      case 4:
        stepIcon = Icons.fact_check_rounded;
        break;
      default:
        stepIcon = Icons.check_circle_outline;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: AppColors.primaryBrand,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Text(
                    '${step.stepNumber}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'STEP ${step.stepNumber} — ${step.title.toUpperCase()}',
                  softWrap: true,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: textColor,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(stepIcon, size: 16, color: subTextColor),
              ),
            ],
          ),
          if (step.description.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              step.description,
              style: TextStyle(fontSize: 12, color: subTextColor),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            step.actionHeader,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: AppColors.primaryBrand,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 4),
          ...step.actionItems.map((item) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 2.0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '• ',
                    style: TextStyle(
                      color: AppColors.primaryBrand,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      item,
                      style: TextStyle(fontSize: 12, color: textColor),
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

  /// 5. Reassess CTA Card Widget
  Widget _buildReassessCtaCard(
    BuildContext context, {
    required Map<String, double> skillScores,
    required Color cardColor,
    required Color borderColor,
    required Color textColor,
    required Color subTextColor,
    required bool isDark,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: (isDark ? AppColors.successDark : AppColors.successLight)
                      .withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.trending_up_rounded,
                  color: isDark ? AppColors.successDark : AppColors.successLight,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'READY TO CHECK YOUR PROGRESS?',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: textColor,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Improve your skills and retake the assessment to see your progress.',
                      style: TextStyle(fontSize: 11, color: subTextColor),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => _showReassessModal(context, skillScores),
              icon: const Icon(Icons.assignment_turned_in_outlined, size: 16),
              label: const Text('Reassess Skills'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primaryBrand,
                side: BorderSide(color: AppColors.primaryBrand),
                padding: const EdgeInsets.symmetric(vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 6. Subtle AI Disclaimer Widget
  Widget _buildSubtleAiDisclaimer({required bool isDark}) {
    return AssessmentDisclaimerWidget(isDark: isDark);
  }
}
