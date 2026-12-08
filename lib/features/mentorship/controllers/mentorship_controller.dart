import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../candidate/controllers/candidate_controller.dart';
import '../models/mentorship_models.dart';
import '../repositories/mentorship_repository.dart';

final mentorshipRepositoryProvider = Provider<MentorshipRepositoryBase>(
  (ref) => MentorshipRepository(),
);

final availableMentorsProvider = FutureProvider.autoDispose<List<MentorPublicProfile>>((ref) async {
  final repo = ref.watch(mentorshipRepositoryProvider);
  return repo.fetchAvailableMentors();
});

final mentorAvatarUrlProvider =
    FutureProvider.autoDispose.family<String?, String>((ref, mentorId) async {
  final trimmedId = mentorId.trim();
  if (trimmedId.isEmpty) return null;

  final cachedMentors = ref.watch(availableMentorsProvider).value;
  if (cachedMentors != null) {
    for (final mentor in cachedMentors) {
      if (mentor.uid == trimmedId &&
          mentor.avatarUrl != null &&
          mentor.avatarUrl!.trim().isNotEmpty) {
        return mentor.avatarUrl!.trim();
      }
    }
  }

  final repo = ref.watch(mentorshipRepositoryProvider);
  return repo.fetchMentorAvatarUrl(trimmedId);
});

final candidateMentorshipRequestsProvider =
    StreamProvider.autoDispose<List<MentorshipRequestModel>>((ref) {
  final candidate = ref.watch(candidateControllerProvider).value;
  if (candidate == null || candidate.uid.isEmpty) {
    return Stream.value(const []);
  }
  final repo = ref.watch(mentorshipRepositoryProvider);
  return repo.watchCandidateRequests(candidate.uid);
});

final candidateMentorChatsProvider =
    StreamProvider.autoDispose<List<MentorChatThreadModel>>((ref) {
  final candidate = ref.watch(candidateControllerProvider).value;
  if (candidate == null || candidate.uid.isEmpty) {
    return Stream.value(const []);
  }
  final repo = ref.watch(mentorshipRepositoryProvider);
  return repo.watchCandidateChats(candidate.uid);
});

/// Pure filter helper used by FindMentorsScreen and unit tests.
List<MentorPublicProfile> filterAvailableMentors(
  List<MentorPublicProfile> mentors, {
  String query = '',
  String? expertiseFilter,
  String? languageFilter,
  int minExperienceYears = 0,
}) {
  final q = query.trim().toLowerCase();
  final expFilter = expertiseFilter?.trim().toLowerCase();
  final langFilter = languageFilter?.trim().toLowerCase();

  return mentors.where((m) {
    if (!m.isAvailable || !m.isEligible) return false;
    if (m.experienceYears < minExperienceYears) return false;

    if (expFilter != null && expFilter.isNotEmpty) {
      final hasExpertise = m.expertiseAreas.any((e) => e.toLowerCase() == expFilter);
      if (!hasExpertise) return false;
    }

    if (langFilter != null && langFilter.isNotEmpty) {
      final hasLanguage = m.languages.any((l) => l.toLowerCase() == langFilter);
      if (!hasLanguage) return false;
    }

    if (q.isNotEmpty) {
      final matchesText =
          m.fullName.toLowerCase().contains(q) ||
          m.jobTitle.toLowerCase().contains(q) ||
          m.company.toLowerCase().contains(q) ||
          m.bio.toLowerCase().contains(q) ||
          m.expertiseAreas.any((e) => e.toLowerCase().contains(q)) ||
          m.languages.any((l) => l.toLowerCase().contains(q));
      if (!matchesText) return false;
    }

    return true;
  }).toList();
}

const List<String> kDefaultGuidanceAreas = [
  'Career Transition',
  'Resume & Portfolio Review',
  'Interview Prep',
  'Skill Roadmap',
  'System Design & Architecture',
  'Leadership & Growth',
];
