import 'package:flutter/material.dart';

/// Shared disclaimer displayed across Career Readiness and Skill Assessment sections.
class AssessmentDisclaimerWidget extends StatelessWidget {
  final bool isDark;
  final EdgeInsetsGeometry padding;

  const AssessmentDisclaimerWidget({
    super.key,
    required this.isDark,
    this.padding = EdgeInsets.zero,
  });

  static const String aiGuidanceDisclaimer =
      'AI guidance is based on your assessment and job requirements. It is intended as guidance and does not guarantee job selection.';

  static const String teamAssistanceDisclaimer =
      'Our internal team may provide general, non-personalized assistance to help candidates with their job search. This assistance does not guarantee job placement or employment.';

  @override
  Widget build(BuildContext context) {
    final subColor = isDark ? Colors.grey[400] : Colors.grey[600];

    return Padding(
      padding: padding,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isDark ? Colors.grey[900]!.withValues(alpha: 0.6) : Colors.grey[50],
          border: Border.all(
            color: isDark ? Colors.grey[800]! : Colors.grey[200]!,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.info_outline,
              size: 15,
              color: isDark ? Colors.grey[400] : Colors.grey[600],
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    aiGuidanceDisclaimer,
                    style: TextStyle(
                      fontSize: 11,
                      color: subColor,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    teamAssistanceDisclaimer,
                    style: TextStyle(
                      fontSize: 11,
                      color: subColor,
                      height: 1.4,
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
}

