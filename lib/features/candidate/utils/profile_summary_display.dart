/// Resolves how a candidate's `bio` (CV Headline) and `aboutMe`
/// (Professional Summary) should render across the Profile Introduction header
/// and the dedicated CV Headline section so neither field appears twice.
class ProfileSummaryDisplay {
  final String headline;
  final String summary;
  final bool areIdentical;
  final bool showSummaryInIntro;
  final bool showHeadlineInSection;
  final bool hasAnyContent;

  const ProfileSummaryDisplay({
    required this.headline,
    required this.summary,
    required this.areIdentical,
    required this.showSummaryInIntro,
    required this.showHeadlineInSection,
    required this.hasAnyContent,
  });

  static String _normalize(String? value) {
    return (value ?? '').trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
  }

  factory ProfileSummaryDisplay.fromFields({
    String? bio,
    String? aboutMe,
  }) {
    final trimmedHeadline = (bio ?? '').trim();
    final trimmedSummary = (aboutMe ?? '').trim();
    final identical = trimmedHeadline.isNotEmpty &&
        trimmedSummary.isNotEmpty &&
        _normalize(trimmedHeadline) == _normalize(trimmedSummary);

    return ProfileSummaryDisplay(
      headline: trimmedHeadline,
      summary: trimmedSummary,
      areIdentical: identical,
      showSummaryInIntro: trimmedSummary.isNotEmpty,
      showHeadlineInSection: trimmedHeadline.isNotEmpty && !identical,
      hasAnyContent: trimmedHeadline.isNotEmpty || trimmedSummary.isNotEmpty,
    );
  }
}
