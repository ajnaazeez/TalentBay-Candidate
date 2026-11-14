import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/models/candidate_model.dart';
import 'candidate_controller.dart';
import '../models/ai_cv_model.dart';
import '../models/profile_sections.dart';
import '../repositories/ai_cv_repository.dart';
import '../services/ai_cv_service.dart';
import '../services/ai_cv_subscription_guard.dart';

class AiCvState {
  final bool isGenerating;
  final bool isSaving;
  final String? errorMessage;
  final AiCvModel? currentCv;
  final AiCvModel? latestSavedCv;
  final bool isSubscriptionRestricted;

  const AiCvState({
    this.isGenerating = false,
    this.isSaving = false,
    this.errorMessage,
    this.currentCv,
    this.latestSavedCv,
    this.isSubscriptionRestricted = false,
  });

  AiCvState copyWith({
    bool? isGenerating,
    bool? isSaving,
    String? errorMessage,
    AiCvModel? currentCv,
    AiCvModel? latestSavedCv,
    bool? isSubscriptionRestricted,
    bool clearError = false,
  }) {
    return AiCvState(
      isGenerating: isGenerating ?? this.isGenerating,
      isSaving: isSaving ?? this.isSaving,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      currentCv: currentCv ?? this.currentCv,
      latestSavedCv: latestSavedCv ?? this.latestSavedCv,
      isSubscriptionRestricted:
          isSubscriptionRestricted ?? this.isSubscriptionRestricted,
    );
  }
}

final aiCvControllerProvider =
    NotifierProvider<AiCvController, AiCvState>(AiCvController.new);

class AiCvController extends Notifier<AiCvState> {
  @override
  AiCvState build() {
    return const AiCvState();
  }

  /// Loads the candidate's latest saved CV from Firestore.
  Future<void> loadLatestCv(String candidateUid) async {
    if (candidateUid.isEmpty) return;
    try {
      final repo = ref.read(aiCvRepositoryProvider);
      final savedCv = await repo.getLatestCv(candidateUid);
      state = state.copyWith(latestSavedCv: savedCv);
    } catch (_) {}
  }

  /// Clears any lingering error message.
  void clearError() {
    state = state.copyWith(clearError: true);
  }

  /// Generates a new ATS-Friendly CV using AI.
  Future<AiCvModel?> generateCv({
    required CandidateModel candidate,
    String? targetJobRole,
    String? targetIndustry,
    List<WorkExperience>? customExperiences,
    List<Project>? customProjects,
    List<Skill>? customSkills,
    List<Education>? customEducation,
    List<Certification>? customCertifications,
    List<String>? customAchievements,
    Map<String, String>? customLanguages,
    String? customSummary,
  }) async {
    // 1. Subscription Guard Check
    if (!AiCvSubscriptionGuard.hasAccess(candidate)) {
      state = state.copyWith(
        isSubscriptionRestricted: true,
        errorMessage: AiCvSubscriptionGuard.restrictedMessage,
      );
      return null;
    }

    state = state.copyWith(
      isGenerating: true,
      clearError: true,
      isSubscriptionRestricted: false,
    );

    try {
      final service = ref.read(aiCvServiceProvider);
      final generatedCv = await service.generateAiCv(
        candidate: candidate,
        targetJobRole: targetJobRole,
        targetIndustry: targetIndustry,
        customExperiences: customExperiences,
        customProjects: customProjects,
        customSkills: customSkills,
        customEducation: customEducation,
        customCertifications: customCertifications,
        customAchievements: customAchievements,
        customLanguages: customLanguages,
        customSummary: customSummary,
      );

      state = state.copyWith(
        isGenerating: false,
        currentCv: generatedCv,
      );

      return generatedCv;
    } catch (e) {
      final errStr = e.toString().toLowerCase();
      final isPermDenied = errStr.contains('permission-denied') ||
          errStr.contains('unauthenticated') ||
          errStr.contains('subscription') ||
          errStr.contains('trial');
      state = state.copyWith(
        isGenerating: false,
        isSubscriptionRestricted: isPermDenied,
        errorMessage: isPermDenied
            ? AiCvSubscriptionGuard.restrictedMessage
            : 'Failed to generate CV: $e',
      );
      return null;
    }
  }

  /// Updates local CV state after user edits.
  void updateCv(AiCvModel updatedCv) {
    state = state.copyWith(currentCv: updatedCv);
  }

  /// Saves the current CV to Firestore.
  Future<bool> saveCurrentCv([AiCvModel? cvToSave]) async {
    final cv = cvToSave ?? state.currentCv;
    if (cv == null) return false;

    final candidate = ref.read(candidateControllerProvider).value;
    if (!AiCvSubscriptionGuard.hasPaidAccess(candidate)) {
      state = state.copyWith(
        isSaving: false,
        errorMessage: 'An active Premium subscription is required to save CV to profile.',
      );
      return false;
    }

    state = state.copyWith(isSaving: true, clearError: true);

    try {
      final repo = ref.read(aiCvRepositoryProvider);
      await repo.saveCv(cv);

      final saved = cv.copyWith(isSaved: true, updatedAt: DateTime.now());
      state = state.copyWith(
        isSaving: false,
        currentCv: saved,
        latestSavedCv: saved,
        clearError: true,
      );
      return true;
    } catch (e) {
      state = state.copyWith(
        isSaving: false,
        errorMessage: 'Failed to save CV: $e',
      );
      return false;
    }
  }

  /// Regenerates an individual section using AI.
  Future<void> regenerateSection({
    required String section,
    required Map<String, dynamic> sectionData,
    String? targetJobRole,
  }) async {
    final cv = state.currentCv;
    if (cv == null) return;

    final candidate = ref.read(candidateControllerProvider).value;
    if (!AiCvSubscriptionGuard.hasAccess(candidate)) {
      state = state.copyWith(
        isSubscriptionRestricted: true,
        errorMessage: AiCvSubscriptionGuard.restrictedMessage,
      );
      return;
    }

    try {
      final service = ref.read(aiCvServiceProvider);
      final dynamic result = await service.regenerateSection(
        section: section,
        sectionData: sectionData,
        targetJobRole: targetJobRole ?? cv.targetJobRole,
        candidate: candidate,
      );

      if (result is Map) {
        if (section == 'summary' && result['summary'] is String) {
          updateCv(cv.copyWith(summary: result['summary'] as String));
        } else if ((section == 'experience' || section == 'internship') &&
            result['bulletPoints'] is List) {
          final expId = sectionData['id'];
          final newBullets = (result['bulletPoints'] as List)
              .map((e) => e.toString())
              .toList();

          if (section == 'experience') {
            final updatedList = cv.workExperience.map((e) {
              if (e.id == expId) {
                return e.copyWith(bulletPoints: newBullets);
              }
              return e;
            }).toList();
            updateCv(cv.copyWith(workExperience: updatedList));
          } else {
            final updatedList = cv.internships.map((e) {
              if (e.id == expId) {
                return e.copyWith(bulletPoints: newBullets);
              }
              return e;
            }).toList();
            updateCv(cv.copyWith(internships: updatedList));
          }
        } else if (section == 'project' && result['bulletPoints'] is List) {
          final projId = sectionData['id'];
          final newBullets = (result['bulletPoints'] as List)
              .map((e) => e.toString())
              .toList();
          final updatedList = cv.projects.map((p) {
            if (p.id == projId) {
              return p.copyWith(bulletPoints: newBullets);
            }
            return p;
          }).toList();
          updateCv(cv.copyWith(projects: updatedList));
        }
      }
    } catch (e) {
      final errStr = e.toString().toLowerCase();
      final isPermDenied = errStr.contains('permission-denied') ||
          errStr.contains('unauthenticated') ||
          errStr.contains('subscription') ||
          errStr.contains('trial');
      state = state.copyWith(
        isSubscriptionRestricted: isPermDenied,
        errorMessage: isPermDenied
            ? AiCvSubscriptionGuard.restrictedMessage
            : 'Section regeneration failed: $e',
      );
    }
  }

  void setCurrentCv(AiCvModel cv) {
    state = state.copyWith(currentCv: cv);
  }
}

