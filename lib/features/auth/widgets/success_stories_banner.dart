import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';

/// Compact promotional banner highlighting the upcoming TalentBay Success
/// Stories showcase on the Candidate login screen without placeholder data.
class SuccessStoriesBanner extends StatelessWidget {
  const SuccessStoriesBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark
        ? const Color(0xFF0A1D21)
        : const Color(0xFFF3FAFA);
    final borderColor = AppColors.primaryBrand.withValues(
      alpha: isDark ? 0.35 : 0.25,
    );
    final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final taglineColor = isDark
        ? const Color(0xFFE2E8F0)
        : const Color(0xFF1E293B);
    final captionColor = isDark
        ? const Color(0xFF94A3B8)
        : const Color(0xFF64748B);
    final badgeTextColor = isDark
        ? const Color(0xFF4DD0C8)
        : const Color(0xFF007A82);

    return Semantics(
      container: true,
      label:
          'TalentBay Success Stories, Coming Soon. Real career journeys. Real opportunities. Real success.',
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: borderColor, width: 1),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: AppColors.primaryBrand.withValues(
                  alpha: isDark ? 0.18 : 0.11,
                ),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: AppColors.primaryBrand.withValues(alpha: 0.25),
                  width: 1,
                ),
              ),
              child: const Icon(
                Icons.workspace_premium_outlined,
                size: 18,
                color: AppColors.primaryBrand,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'TalentBay Success Stories',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: titleColor,
                          letterSpacing: 0.1,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primaryBrand.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: AppColors.primaryBrand.withValues(
                              alpha: 0.32,
                            ),
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          'COMING SOON',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.7,
                            color: badgeTextColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    'Real career journeys. Real opportunities. Real success.',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      height: 1.35,
                      color: taglineColor,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Verified candidate placement highlights will be featured here soon.',
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.35,
                      color: captionColor,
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
