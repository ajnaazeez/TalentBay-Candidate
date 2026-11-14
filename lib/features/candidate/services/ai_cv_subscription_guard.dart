import '../../auth/models/candidate_model.dart';

/// AiCvSubscriptionGuard
/// 
/// Enforces access gating for the AI CV Creation feature.
/// - Active paid Premium subscribers: Full generation, unwatermarked preview, download, save, share, print.
/// - Active 7-day trial users: Generation permitted, watermarked preview permitted; export/save/download/print blocked.
/// - Free users and expired trial users: Blocked from generation, preview, export, and save.
class AiCvSubscriptionGuard {
  /// Production subscription gating flag. Enforced for AI CV Creation.
  static const bool isSubscriptionRequired = true;

  /// Evaluates whether the given candidate has entitlement to generate AI CVs.
  /// Both active paid Premium subscribers and active 7-day trial users have generation access.
  /// Free users and expired trial users return false.
  static bool hasAccess(CandidateModel? candidate) {
    if (candidate == null) return false;

    if (!isSubscriptionRequired) {
      return true;
    }

    return candidate.hasActivePaidPremium || candidate.isTrialActive;
  }

  /// Evaluates whether the given candidate has full paid access (unwatermarked preview, download, save, share, print).
  static bool hasPaidAccess(CandidateModel? candidate) {
    if (candidate == null) return false;
    return candidate.hasActivePaidPremium;
  }

  /// User-facing message when generation access is restricted
  static const String restrictedMessage =
      'An active subscription or free trial is required to generate AI CVs. Upgrade to unlock this feature.';
}


