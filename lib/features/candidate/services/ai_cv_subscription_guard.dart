import '../../auth/models/candidate_model.dart';

/// AiCvSubscriptionGuard
/// 
/// Enforces access gating for the AI CV Creation feature.
/// - Active paid Premium subscribers (and mock premium): Full generation, unwatermarked preview, download, save, share, print.
/// - Free candidates without subscription: Generation permitted with TalentBay watermark preview; download and save blocked.
class AiCvSubscriptionGuard {
  /// Evaluates whether the given candidate has entitlement to generate AI CVs.
  /// All verified candidates can generate ATS CVs.
  static bool hasAccess(CandidateModel? candidate) {
    return candidate != null;
  }

  /// Evaluates whether the given candidate has full paid access (unwatermarked preview, download, save, share, print).
  static bool hasPaidAccess(CandidateModel? candidate) {
    if (candidate == null) return false;
    return candidate.hasActivePaidPremium;
  }

  /// Evaluates whether watermark should be displayed on CV preview/PDF.
  static bool shouldWatermark(CandidateModel? candidate) {
    return !hasPaidAccess(candidate);
  }

  /// Evaluates whether the candidate is permitted to download/export the CV.
  static bool canDownload(CandidateModel? candidate) {
    return hasPaidAccess(candidate);
  }

  /// Evaluates whether the candidate is permitted to save the CV to their profile.
  static bool canSave(CandidateModel? candidate) {
    return hasPaidAccess(candidate);
  }

  /// User-facing message when save or download is attempted by an unsubscribed user
  static const String restrictedMessage =
      'Upgrade to Premium to download clean PDFs and save your CV to your profile.';
}


