import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../auth/models/candidate_model.dart';
import '../repositories/candidate_repository.dart';

final optimisticSavedJobsProvider =
    NotifierProvider<OptimisticSavedJobsNotifier, Map<String, bool>>(
      OptimisticSavedJobsNotifier.new,
    );

/// Resolves the effective saved job IDs by applying pending optimistic overrides
/// on top of the latest Firestore-backed [confirmedIds].
List<String> resolveEffectiveSavedJobIds(
  List<String> confirmedIds,
  Map<String, bool> optimisticOverrides,
) {
  if (optimisticOverrides.isEmpty) return confirmedIds;
  final result = <String>[];
  final seen = <String>{};
  for (final rawId in confirmedIds) {
    final id = rawId.trim();
    if (id.isEmpty || !seen.add(id)) continue;
    if (optimisticOverrides[id] == false) continue;
    result.add(id);
  }
  for (final entry in optimisticOverrides.entries) {
    final id = entry.key.trim();
    if (id.isEmpty || !entry.value || !seen.add(id)) continue;
    result.add(id);
  }
  return result;
}

class OptimisticSavedJobsNotifier extends Notifier<Map<String, bool>> {
  final Set<String> _inFlight = {};

  @override
  Map<String, bool> build() => const {};

  /// Toggles saved state optimistically before executing the Firestore write,
  /// preventing rapid duplicate writes and rolling back if the write fails.
  Future<void> toggle({
    required CandidateRepository repository,
    required String uid,
    required String jobId,
    required bool currentSaved,
  }) async {
    final normalizedJobId = jobId.trim();
    if (normalizedJobId.isEmpty || _inFlight.contains(normalizedJobId)) {
      return;
    }

    _inFlight.add(normalizedJobId);
    final targetSaved = !currentSaved;
    state = {...state, normalizedJobId: targetSaved};

    try {
      if (currentSaved) {
        await repository.removeSavedJob(uid, normalizedJobId);
      } else {
        await repository.addSavedJob(uid, normalizedJobId);
      }
    } catch (_) {
      final reverted = Map<String, bool>.from(state)..remove(normalizedJobId);
      state = reverted;
      rethrow;
    } finally {
      _inFlight.remove(normalizedJobId);
    }
  }

  /// Drops optimistic entries once the Firestore candidate stream confirms them.
  void reconcile(List<String> confirmedSavedIds) {
    if (state.isEmpty) return;
    final confirmed = confirmedSavedIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    final next = Map<String, bool>.from(state);
    var changed = false;
    next.removeWhere((jobId, desired) {
      if (_inFlight.contains(jobId)) return false;
      final matches = confirmed.contains(jobId) == desired;
      if (matches) changed = true;
      return matches;
    });
    if (changed) {
      state = next;
    }
  }
}

final candidateControllerProvider =
    StreamNotifierProvider.autoDispose<CandidateController, CandidateModel?>(
      () {
        return CandidateController();
      },
    );

class CandidateController extends StreamNotifier<CandidateModel?> {
  late CandidateRepository _repository;

  @override
  Stream<CandidateModel?> build() {
    _repository = ref.watch(candidateRepositoryProvider);
    final authState = ref.watch(authStateChangesProvider);
    final user = authState.value ?? FirebaseAuth.instance.currentUser;

    if (user != null) {
      return _repository.getCandidateStream(user.uid).map((candidate) {
        if (candidate != null) {
          final currentOverrides = ref.read(optimisticSavedJobsProvider);
          if (currentOverrides.isNotEmpty) {
            final savedIds = candidate.savedJobIds;
            Future.microtask(() {
              ref
                  .read(optimisticSavedJobsProvider.notifier)
                  .reconcile(savedIds);
            });
          }
          final isPaidActive = candidate.hasActivePaidPremium;
          if (candidate.isPremium && !isPaidActive) {
            // Asynchronously update Firestore so future reads are correct
            Future.microtask(() {
              _repository.markSubscriptionExpired(candidate.uid);
            });
            // Immediately yield the un-premium state
            return candidate.copyWith(
              isPremium: false,
              subscriptionStatus: candidate.subscriptionStatus == 'active'
                  ? 'expired'
                  : candidate.subscriptionStatus,
            );
          }
        }

        return candidate;
      });
    }
    return Stream.value(null);
  }

  Future<void> updateProfile(CandidateModel candidate) async {
    await _repository.updateCandidate(candidate);
  }

  Future<void> updateProfileFields(
    String uid,
    Map<String, dynamic> fields, {
    CandidateModel? updatedCandidate,
  }) async {
    await _repository.updateCandidateFields(
      uid,
      fields,
      updatedCandidate: updatedCandidate,
    );
  }
}
