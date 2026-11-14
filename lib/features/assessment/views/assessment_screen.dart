import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:uuid/uuid.dart';
import '../models/assessment_model.dart';
import '../services/assessment_service.dart';
import '../repositories/assessment_repository.dart';
import '../../candidate/controllers/candidate_controller.dart';
import '../../../../core/utils/firebase_error_handler.dart';
import '../../../../core/theme/app_colors.dart';
import 'package:talentbay_candidate/features/payment/views/subscription_prompt_dialog.dart';

class AssessmentScreen extends ConsumerStatefulWidget {
  final String skill;
  final String difficulty;

  const AssessmentScreen({
    super.key,
    required this.skill,
    this.difficulty = 'Medium',
  });

  @override
  ConsumerState<AssessmentScreen> createState() => _AssessmentScreenState();
}

class _AssessmentScreenState extends ConsumerState<AssessmentScreen> {
  static const _uuid = Uuid();
  String? _currentRequestId;
  String? _errorCode;

  List<AssessmentQuestion> _questions = [];
  final List<int?> _userAnswers = [];
  int _currentQuestionIndex = 0;
  bool _isLoading = true;
  bool _isGenerating = false;
  bool _isSubmitting = false;
  String? _errorMessage;

  // Timer logic
  Timer? _timer;
  int _remainingSeconds = 600; // 10 minutes

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final candidate = ref.read(candidateControllerProvider).value;
      if (candidate != null && !candidate.hasActivePaidPremium) {
        if (!candidate.isTrialActive) {
          SubscriptionPromptDialog.show(context, barrierDismissible: false).then(
            (_) {
              if (mounted) Navigator.of(context).pop();
            },
          );
          return;
        }
        if (candidate.hasExhaustedTrialAiQuota) {
          SubscriptionPromptDialog.show(
            context,
            barrierDismissible: false,
            customTitle: 'Trial Limit Reached',
            customMessage:
                'All 3 shared trial AI attempts have been used. Upgrade to Premium for unlimited skill assessments and career roadmaps.',
          ).then(
            (_) {
              if (mounted) Navigator.of(context).pop();
            },
          );
          return;
        }
      }
      _loadQuestions();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_remainingSeconds > 0) {
        setState(() {
          _remainingSeconds--;
        });
      } else {
        _timer?.cancel();
        _submitAssessment(isAutoSubmit: true);
      }
    });
  }

  Future<void> _loadQuestions({bool isRetry = false}) async {
    if (_isGenerating) return;

    // Generate fresh requestId for new generation, preserve for retry
    if (!isRetry || _currentRequestId == null) {
      _currentRequestId = _uuid.v4();
    }
    final requestId = _currentRequestId!;

    setState(() {
      _isLoading = true;
      _isGenerating = true;
      _errorMessage = null;
      _errorCode = null;
    });

    try {
      // Generate questions for the skill with unique/reusable requestId
      final questions = await AssessmentService.generateQuestionsWithAI(
        widget.skill,
        requestId: requestId,
        count: 15,
        difficulty: widget.difficulty,
      );
      _questions = questions;
      _userAnswers.clear();
      _userAnswers.addAll(List.filled(_questions.length, null));
      _currentQuestionIndex = 0;
      _remainingSeconds = 600;

      if (mounted) {
        setState(() {
          _isLoading = false;
          _isGenerating = false;
          _errorMessage = null;
          _errorCode = null;
        });
        _startTimer();
      }
    } catch (e) {
      if (mounted) {
        String? errorCode;
        String errorMsg = FirebaseErrorHandler.getMessage(e);

        if (e is FirebaseFunctionsException) {
          errorCode = e.code;
          errorMsg = e.message ?? errorMsg;
        } else {
          final errStr = e.toString().toLowerCase();
          if (errStr.contains('resource-exhausted') || errStr.contains('quota')) {
            errorCode = 'resource-exhausted';
          } else if (errStr.contains('permission-denied') || errStr.contains('unauthorized') || errStr.contains('trial ai attempts')) {
            errorCode = 'permission-denied';
          } else if (errStr.contains('unavailable') || errStr.contains('in progress')) {
            errorCode = 'unavailable';
          }
        }

        final isQuotaOrPermission = errorCode == 'permission-denied' ||
            errorCode == 'resource-exhausted' ||
            errorMsg.toLowerCase().contains('trial ai attempts') ||
            errorMsg.toLowerCase().contains('quota');

        setState(() {
          _isLoading = false;
          _isGenerating = false;
          _errorCode = errorCode;
          _errorMessage = isQuotaOrPermission
              ? 'All 3 shared trial AI attempts have been used. Upgrade to Premium for unlimited skill assessments.'
              : errorMsg;
        });

        if (isQuotaOrPermission) {
          SubscriptionPromptDialog.show(
            context,
            customTitle: 'Trial Limit Reached',
            customMessage: 'All 3 shared trial AI attempts have been used. Upgrade to Premium for unlimited skill assessments and career roadmaps.',
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to load assessment: $errorMsg'),
            ),
          );
        }
      }
    }
  }

  void _selectAnswer(int answerIndex) {
    setState(() {
      _userAnswers[_currentQuestionIndex] = answerIndex;
    });
  }

  void _nextQuestion() {
    if (_currentQuestionIndex < _questions.length - 1) {
      setState(() {
        _currentQuestionIndex++;
      });
    }
  }

  void _previousQuestion() {
    if (_currentQuestionIndex > 0) {
      setState(() {
        _currentQuestionIndex--;
      });
    }
  }

  Future<void> _submitAssessment({bool isAutoSubmit = false}) async {
    if (_isSubmitting) return;

    // Check if all questions are answered for manual submission
    if (!isAutoSubmit && _userAnswers.contains(null)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please answer all questions before submitting'),
          backgroundColor: Colors.black,
        ),
      );
      return;
    }

    setState(() {
      _isSubmitting = true;
    });

    try {
      final candidateState = ref.read(candidateControllerProvider);
      final candidate = candidateState.value;

      if (candidate == null) {
        throw Exception('Candidate not found');
      }

      if (candidate.uid.isEmpty) {
        throw Exception('Invalid candidate ID');
      }

      // If timer expired, treat unanswered questions (null) as -1 (incorrect)
      final resolvedAnswers = _userAnswers.map((ans) => ans ?? -1).toList();

      // Calculate score based on actual correct answers
      int score = 0;
      for (int i = 0; i < _questions.length; i++) {
        if (resolvedAnswers[i] == _questions[i].correctAnswerIndex) {
          score++;
        }
      }

      // Calculate proficiency level
      final proficiencyLevel = AssessmentService.calculateProficiencyLevel(
        score,
        _questions.length,
      );

      // Create assessment result
      final result = AssessmentResult(
        id: const Uuid().v4(),
        candidateId: candidate.uid,
        skill: widget.skill,
        questions: _questions,
        userAnswers: resolvedAnswers,
        score: score,
        totalQuestions: _questions.length,
        completedAt: DateTime.now(),
        proficiencyLevel: proficiencyLevel,
        difficulty: widget.difficulty,
      );

      // Save to Firestore
      debugPrint(
        'Saving assessment result: ${result.id} for candidate: ${candidate.uid}',
      );
      await ref.read(assessmentRepositoryProvider).saveAssessmentResult(result);
      debugPrint('Assessment result saved successfully');

      if (mounted) {
        // Navigate to results screen
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (context) => AssessmentResultScreen(result: result),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Error submitting assessment: ${FirebaseErrorHandler.getMessage(e)}',
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final candidate = ref.watch(candidateControllerProvider).value;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor = isDark ? Colors.black : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black;

    if (_isLoading) {
      return Scaffold(
        backgroundColor: backgroundColor,
        appBar: AppBar(
          title: Text(widget.skill.toUpperCase()),
          backgroundColor: backgroundColor,
          elevation: 0,
          centerTitle: true,
          titleTextStyle: TextStyle(
            color: textColor,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.5,
            fontSize: 16,
          ),
          iconTheme: IconThemeData(color: textColor),
        ),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(color: textColor),
              const SizedBox(height: 24),
              Text(
                'Generating your assessment questions...',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: textColor,
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Curating custom multiple-choice questions for ${widget.skill}',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey[600], fontSize: 12),
              ),
              if (candidate != null && candidate.isTrialActive && !candidate.hasActivePaidPremium) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.primaryBrand.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: AppColors.primaryBrand.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.auto_awesome, size: 14, color: AppColors.primaryBrand),
                      const SizedBox(width: 6),
                      Text(
                        candidate.remainingTrialAiAttempts > 0
                            ? '${candidate.remainingTrialAiAttempts} uses remaining'
                            : 'Trial AI feature limit reached',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primaryBrand,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (_errorMessage != null && _questions.isEmpty) {
      return Scaffold(
        backgroundColor: backgroundColor,
        appBar: AppBar(
          title: Text(widget.skill.toUpperCase()),
          backgroundColor: backgroundColor,
          elevation: 0,
          centerTitle: true,
          titleTextStyle: TextStyle(
            color: textColor,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.5,
            fontSize: 16,
          ),
          iconTheme: IconThemeData(color: textColor),
          leading: IconButton(
            icon: Icon(Icons.close, color: textColor),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 48,
                  color: Colors.orange[400],
                ),
                const SizedBox(height: 16),
                Text(
                  'ASSESSMENT TEMPORARILY UNAVAILABLE',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _errorMessage ?? 'Unable to generate questions at this moment.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey[600], fontSize: 13),
                ),
                const SizedBox(height: 24),
                if (_errorCode == 'permission-denied' ||
                    _errorCode == 'resource-exhausted' ||
                    (_errorMessage?.toLowerCase().contains('trial ai attempts') ?? false) ||
                    (_errorMessage?.toLowerCase().contains('quota') ?? false))
                  ElevatedButton(
                    onPressed: () {
                      SubscriptionPromptDialog.show(
                        context,
                        customTitle: 'Trial Limit Reached',
                        customMessage: _errorMessage,
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.black,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 32,
                        vertical: 16,
                      ),
                      elevation: 0,
                      shape: const RoundedRectangleBorder(
                        borderRadius: BorderRadius.zero,
                      ),
                    ),
                    child: const Text(
                      'UPGRADE TO PREMIUM',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.2,
                      ),
                    ),
                  )
                else
                  ElevatedButton(
                    onPressed: _isGenerating ? null : () => _loadQuestions(isRetry: true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.black,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 32,
                        vertical: 16,
                      ),
                      elevation: 0,
                      shape: const RoundedRectangleBorder(
                        borderRadius: BorderRadius.zero,
                      ),
                    ),
                    child: _isGenerating
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text(
                            'RETRY GENERATION',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.2,
                            ),
                          ),
                  ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(
                    'GO BACK',
                    style: TextStyle(
                      color: textColor,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final currentQuestion = _questions[_currentQuestionIndex];
    final progress = (_currentQuestionIndex + 1) / _questions.length;

    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: AppBar(
        title: Text(
          widget.skill.toUpperCase(),
          style: TextStyle(
            color: textColor,
            fontSize: 16,
            fontWeight: FontWeight.w900,
            letterSpacing: 2.0,
            fontFamily: 'Futura',
          ),
        ),
        backgroundColor: backgroundColor,
        elevation: 0,
        centerTitle: true,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(Icons.close, color: textColor),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Progress Bar
            Container(
              color: backgroundColor,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'QUESTION ${_currentQuestionIndex + 1}/${_questions.length}',
                        style: const TextStyle(
                          color: Colors.grey,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.2,
                        ),
                      ),
                      _buildTimer(),
                    ],
                  ),
                  const SizedBox(height: 12),
                  LinearProgressIndicator(
                    value: progress,
                    backgroundColor: Colors.grey[200],
                    valueColor: AlwaysStoppedAnimation<Color>(textColor),
                    minHeight: 2,
                  ),
                ],
              ),
            ),

            const Divider(height: 1, color: Colors.black12),

            // Question Content
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 8),

                    // Difficulty Badge (Minimalist)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(color: textColor),
                        borderRadius: BorderRadius.zero,
                      ),
                      child: Text(
                        currentQuestion.difficulty.toUpperCase(),
                        style: TextStyle(
                          color: textColor,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.0,
                        ),
                      ),
                    ),

                    const SizedBox(height: 32),

                    // Question
                    Text(
                      currentQuestion.question,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: textColor,
                        height: 1.3,
                        letterSpacing: -0.5,
                      ),
                    ),

                    const SizedBox(height: 48),

                    // Options
                    ...List.generate(
                      currentQuestion.options.length,
                      (index) => _buildOptionCard(
                        currentQuestion.options[index],
                        index,
                        _userAnswers[_currentQuestionIndex] == index,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Navigation Buttons
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: backgroundColor,
                border: const Border(top: BorderSide(color: Colors.black12)),
              ),
              child: Row(
                children: [
                  if (_currentQuestionIndex > 0)
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _previousQuestion,
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 20),
                          side: BorderSide(color: textColor),
                          shape: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.zero,
                          ),
                          foregroundColor: textColor,
                        ),
                        child: const Text(
                          'PREVIOUS',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ),
                    ),
                  if (_currentQuestionIndex > 0) const SizedBox(width: 16),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      onPressed: _userAnswers[_currentQuestionIndex] != null
                          ? (_currentQuestionIndex == _questions.length - 1
                                ? _submitAssessment
                                : _nextQuestion)
                          : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.black,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        elevation: 0,
                        shape: const RoundedRectangleBorder(
                          borderRadius: BorderRadius.zero,
                        ),
                        disabledBackgroundColor: isDark
                            ? Colors.grey[800]
                            : Colors.grey[300],
                        disabledForegroundColor: Colors.grey[500],
                      ),
                      child: _isSubmitting
                          ? const SizedBox(
                              height: 16,
                              width: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  Colors.white,
                                ),
                              ),
                            )
                          : Text(
                              _currentQuestionIndex == _questions.length - 1
                                  ? 'SUBMIT ASSESSMENT'
                                  : 'NEXT QUESTION',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.2,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTimer() {
    final minutes = (_remainingSeconds / 60).floor();
    final seconds = _remainingSeconds % 60;
    final timeStr =
        '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';

    final isLowTime = _remainingSeconds < 60;

    return Row(
      children: [
        Icon(
          Icons.timer_outlined,
          size: 14,
          color: isLowTime
              ? Colors.red
              : Theme.of(context).brightness == Brightness.dark
              ? Colors.white
              : Colors.black,
        ),
        const SizedBox(width: 4),
        Text(
          timeStr,
          style: TextStyle(
            color: isLowTime
                ? Colors.red
                : Theme.of(context).brightness == Brightness.dark
                ? Colors.white
                : Colors.black,
            fontSize: 12,
            fontWeight: FontWeight.w900,
            fontFamily: 'Futura',
          ),
        ),
      ],
    );
  }

  Widget _buildOptionCard(String option, int index, bool isSelected) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return GestureDetector(
      onTap: () => _selectAnswer(index),
      behavior: HitTestBehavior.opaque,
      child: Container(
        margin: EdgeInsets.only(bottom: 16),
        padding: EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        decoration: BoxDecoration(
          color: isSelected
              ? Colors.black
              : (isDark ? Colors.grey[900] : Colors.white),
          border: Border.all(
            color: isSelected
                ? Colors.black
                : (isDark ? Colors.grey[800]! : Colors.grey[300]!),
            width: 1,
          ),
          borderRadius: BorderRadius.zero,
        ),
        child: Row(
          children: [
            Icon(
              isSelected ? Icons.check_circle : Icons.circle_outlined,
              size: 20,
              color: isSelected ? Colors.white : Colors.grey[400],
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                option,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                  color: isSelected
                      ? Colors.white
                      : (isDark ? Colors.white : const Color(0xFF1E293B)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Assessment Result Screen
class AssessmentResultScreen extends StatelessWidget {
  final AssessmentResult result;

  const AssessmentResultScreen({super.key, required this.result});

  @override
  Widget build(BuildContext context) {
    final percentage = result.percentage;
    final isPassed = percentage >= 70;

    return Scaffold(
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? Colors.black
          : Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            // Custom App Bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'RESULTS',
                    style: TextStyle(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? Colors.white
                          : Colors.black,
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 2.0,
                      fontFamily: 'Futura',
                    ),
                  ),
                ],
              ),
            ),

            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const SizedBox(height: 40),
                    Container(
                      height: 120,
                      width: 120,
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: Theme.of(context).brightness == Brightness.dark
                              ? Colors.white
                              : Colors.black,
                          width: 2,
                        ),
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: Icon(
                          isPassed
                              ? Icons.emoji_events_outlined
                              : Icons.sentiment_neutral,
                          size: 48,
                          color: Theme.of(context).brightness == Brightness.dark
                              ? Colors.white
                              : Colors.black,
                        ),
                      ),
                    ),
                    const SizedBox(height: 40),
                    Text(
                      isPassed ? 'CONGRATULATIONS' : 'COMPLETED',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 2.0,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Colors.white
                            : Colors.black,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'You have completed the assessment for',
                      style: TextStyle(fontSize: 14, color: Colors.grey[600]),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      result.skill.toUpperCase(),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.0,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Colors.white
                            : Colors.black,
                      ),
                    ),
                    const SizedBox(height: 60),

                    // Score
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          '${percentage.toInt()}',
                          style: TextStyle(
                            fontSize: 80,
                            fontWeight: FontWeight.w900,
                            color:
                                Theme.of(context).brightness == Brightness.dark
                                ? Colors.white
                                : Colors.black,
                            height: 1.0,
                            letterSpacing: -2.0,
                          ),
                        ),
                        Text(
                          '%',
                          style: TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.bold,
                            color:
                                Theme.of(context).brightness == Brightness.dark
                                ? Colors.white
                                : Colors.black,
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 8),
                    Text(
                      '${result.score} / ${result.totalQuestions} CORRECT',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.5,
                        color: Colors.grey,
                      ),
                    ),

                    const SizedBox(height: 60),

                    // Proficiency & Difficulty Level
                    Container(
                      padding: const EdgeInsets.all(24),
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Colors.grey[900]
                            : Colors.grey[50],
                        border: Border.all(
                          color: Theme.of(context).brightness == Brightness.dark
                              ? Colors.grey[800]!
                              : Colors.grey[200]!,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              children: [
                                const Text(
                                  'PROFICIENCY',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 1.5,
                                    color: Colors.grey,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  result.proficiencyLevel.toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 1.0,
                                    color:
                                        Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? Colors.white
                                        : Colors.black,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            width: 1,
                            height: 40,
                            color: Colors.grey[200],
                          ),
                          Expanded(
                            child: Column(
                              children: [
                                const Text(
                                  'DIFFICULTY',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 1.5,
                                    color: Colors.grey,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  result.difficulty.toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 1.0,
                                    color:
                                        Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? Colors.white
                                        : Colors.black,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Footer Action
            Padding(
              padding: const EdgeInsets.all(24),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.of(context).popUntil((route) => route.isFirst);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.black,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    elevation: 0,
                    shape: const RoundedRectangleBorder(
                      borderRadius: BorderRadius.zero,
                    ),
                  ),
                  child: const Text(
                    'BACK TO HOME',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
