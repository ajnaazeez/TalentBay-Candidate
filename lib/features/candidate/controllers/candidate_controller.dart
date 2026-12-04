import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../auth/models/candidate_model.dart';
import '../repositories/candidate_repository.dart';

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
