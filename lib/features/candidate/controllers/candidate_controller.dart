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
        if (candidate != null &&
            !candidate.isTrialActive &&
            candidate.isPremium &&
            candidate.subscriptionExpiryDate != null) {
          if (candidate.subscriptionExpiryDate!.isBefore(DateTime.now())) {
            // Asynchronously update Firestore so future reads are correct
            Future.microtask(() {
              _repository.markSubscriptionExpired(candidate.uid);
            });
            // Immediately yield the un-premium state
            return candidate.copyWith(
              isPremium: false,
              subscriptionStatus: 'expired',
            );
          }
        }

        // Auto-initialize 7-day free trial for eligible new candidate
        if (candidate != null &&
            !candidate.hasActivePaidPremium &&
            !candidate.hasUsedTrial &&
            candidate.trialExpiryDate == null) {
          Future.microtask(() async {
            try {
              await FirebaseFunctions.instanceFor(region: 'us-central1')
                  .httpsCallable('startCandidateFreeTrial')
                  .call();
            } catch (_) {}
          });
        }

        return candidate;
      });
    }
    return Stream.value(null);
  }

  Future<void> updateProfile(CandidateModel candidate) async {
    await _repository.updateCandidate(candidate);
  }
}
