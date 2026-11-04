import '../../auth/models/candidate_model.dart';

import '../../auth/models/candidate_model.dart';

/// AiCvSubscriptionGuard
/// 
/// Enforces access gating for the AI CV Creation feature.
/// Only active, verified paid Premium subscribers are permitted access.
/// Free users and 7-day free trial users are restricted.
class AiCvSubscriptionGuard {
  /// Production subscription gating flag. Enforced for AI CV Creation.
  static const bool isSubscriptionRequired = true;

  /// Evaluates whether the given candidate has entitlement to use AI CV Creation.
  /// An active free trial must NOT be treated as an active Premium subscription for AI CV access.
  /// Only candidates with a verified active paid Premium subscription have access.
  static bool hasAccess(CandidateModel? candidate) {
    if (candidate == null) return false;

    if (!isSubscriptionRequired) {
      return true;
    }

    // Only active, verified paid Premium entitlement unlocks AI CV creation.
    // Trials and free tiers return false.
    return candidate.hasActivePaidPremium;
  }

  /// User-facing message when access is restricted
  static const String restrictedMessage =
      'AI CV Creation is an exclusive Premium feature. An active Premium subscription is required. Free trial does not include this feature.';
}


