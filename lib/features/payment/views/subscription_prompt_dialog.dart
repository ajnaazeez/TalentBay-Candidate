import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:intl/intl.dart';
import 'package:talentbay_candidate/core/constants/payment_constants.dart';
import 'package:talentbay_candidate/core/utils/platform_utils.dart';
import 'package:talentbay_candidate/features/candidate/controllers/candidate_controller.dart';
import 'package:talentbay_candidate/features/payment/controllers/subscription_controller.dart';
import 'package:talentbay_candidate/features/payment/utils/apple_subscription_offer_helper.dart';
import '../../../core/theme/app_colors.dart';

class SubscriptionPromptDialog extends ConsumerWidget {
  final String? customTitle;
  final String? customMessage;

  const SubscriptionPromptDialog({
    super.key,
    this.customTitle,
    this.customMessage,
  });

  static Future<T?> show<T>(BuildContext context, {bool barrierDismissible = true, String? customTitle, String? customMessage}) {
    return showDialog<T>(
      context: context,
      barrierColor: Colors.black.withOpacity(0.95), // Highly opaque to prevent background text visibility
      barrierDismissible: barrierDismissible,
      builder: (context) => SubscriptionPromptDialog(
        customTitle: customTitle,
        customMessage: customMessage,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isLoading = ref.watch(subscriptionControllerProvider);
    final paymentNotice = ref.watch(paymentNoticeProvider);
    final controller = ref.read(subscriptionControllerProvider.notifier);
    final user = ref.watch(candidateControllerProvider).value;
    final hasActiveSubscription = user?.hasActivePaidPremium ?? false;
    final activePlanId = (user?.subscriptionPlanId ?? '').trim().toLowerCase();
    final activeAppleId = (user?.appleSubscriptionId ?? '').trim().toLowerCase();

    // Show supported paid plans (1 month, 3 months, 6 months)
    final plansToShow = PaymentConstants.subscriptionPlans;

    // Watch Apple product details on iOS
    final appleProductsAsync = ref.watch(appleProductsProvider);

    // Resolve monthly ProductDetails to retrieve store introductory and renewal prices
    ProductDetails? monthlyAppleProduct;
    appleProductsAsync.whenData((products) {
      final matches = products.where(
        (p) => p.id == 'com.talentbay.candidate.subscription.monthly',
      );
      if (matches.isNotEmpty) {
        monthlyAppleProduct = matches.first;
      }
    });

    final appleOfferInfo = AppleIntroductoryOfferInfo.fromProductDetails(monthlyAppleProduct);

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final titleText = customTitle ?? 'PREMIUM SUBSCRIPTION REQUIRED';
    final subtitleText = customMessage ??
        'Upgrade to Premium for full access to Skill Assessments, Career Readiness, Mentorship, and clean CV downloads.';

    String getDisplayPrice(Map<String, dynamic> plan) {
      if (Platform.isAndroid) {
        return '₹${plan['displayAmount']}';
      }
      
      // On iOS
      if (plan['id'] == '7_days_trial') {
        return appleOfferInfo.introPriceText;
      }
      
      final appleProductId = plan['appleProductId'];
      return appleProductsAsync.when(
        data: (products) {
          final match = products.where(
            (p) => p.id == appleProductId,
          );
          if (match.isEmpty) {
            return '₹${plan['displayAmount']}';
          }
          final p = match.first;
          // Prefer Apple's localized product price if returned in INR
          if (p.currencyCode == 'INR' || p.price.contains('₹')) {
            return p.price;
          }
          // If StoreKit returns non-INR currency (e.g. $ from sandbox / US storefront), display localized INR price
          return '₹${plan['displayAmount']}';
        },
        loading: () => '...',
        error: (err, stack) => '₹${plan['displayAmount']}',
      );
    }

    String getPlanTitle(Map<String, dynamic> plan) {
      if (Platform.isIOS && plan['id'] == '7_days_trial') {
        return appleOfferInfo.cardTitleText;
      }
      return plan['title'];
    }

    String? getPlanSubtitle(Map<String, dynamic> plan) {
      if (Platform.isIOS && plan['id'] == '7_days_trial') {
        return appleOfferInfo.renewalDisclosureText;
      }
      return null;
    }

    String? getPlanOfferTag(Map<String, dynamic> plan) {
      if (Platform.isIOS && plan['id'] == '7_days_trial') {
        return appleOfferInfo.offerBadgeText;
      }
      return plan['offer'] as String?;
    }

    return Dialog(
      backgroundColor: theme.scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      insetPadding: EdgeInsets.symmetric(
        horizontal: MediaQuery.of(context).size.shortestSide >= 600
            ? (MediaQuery.of(context).size.width - 480) / 2
            : 16,
        vertical: 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header Image
            Stack(
              children: [
                SizedBox(
                  height: 150,
                  width: double.infinity,
                  child: Image.asset(
                    'assets/images/splash.png',
                    fit: BoxFit.cover,
                    color: isDark ? Colors.white : Colors.black,
                    colorBlendMode: isDark ? BlendMode.modulate : null,
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: IconButton(
                    icon: const Icon(Icons.close),
                    color: isDark ? Colors.white : Colors.black,
                    onPressed: () => Navigator.pop(context),
                    style: IconButton.styleFrom(
                      backgroundColor: theme.scaffoldBackgroundColor
                          .withOpacity(0.7),
                      shape: const RoundedRectangleBorder(),
                    ),
                  ),
                ),
              ],
            ),

            Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    titleText,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 2.0,
                      fontFamily:
                          'Futura', // Fallback will handle if not present
                      color: theme.colorScheme.onSurface,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    subtitleText,
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.onSurface.withOpacity(0.6),
                      letterSpacing: 0.5,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  if (paymentNotice != null && paymentNotice.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      color: Colors.orange.shade800,
                      child: Text(
                        paymentNotice,
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  _buildBenefitRow(context, '78% Higher Chance of Getting Hired'),
                  _buildBenefitRow(context, 'Applying for the job'),
                  _buildBenefitRow(context, 'Chat with this recruiter'),
                  _buildBenefitRow(context, 'Score this assessment'),
                  _buildBenefitRow(context, '1-on-1 Career Mentorship'),
                  const SizedBox(height: 24),

                  if (hasActiveSubscription) ...[
                    _buildActiveSubscriptionBanner(
                      context,
                      isDark: isDark,
                      expiryDate: user?.subscriptionExpiryDate,
                      status: user?.subscriptionStatus,
                      activePlanId: activePlanId,
                      plans: plansToShow,
                    ),
                    const SizedBox(height: 20),
                  ],

                  // Informational Note: Platform Subscription Fee
                  Container(
                    margin: const EdgeInsets.only(bottom: 24),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark
                          ? AppColors.primaryBrand.withValues(alpha: 0.08)
                          : const Color(0xFFE6F8F5),
                      border: Border.all(
                        color: AppColors.primaryBrand.withValues(alpha: 0.35),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.info_outline,
                          color: AppColors.primaryBrand,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Platform Fee',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.5,
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                "These charges are for accessing TalentBay's platform features and services. They are not job application fees. Applying for jobs is free.",
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.35,
                                  color: theme.colorScheme.onSurface.withValues(alpha: 0.75),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Plans
                  ...plansToShow.map((plan) {
                    final planId =
                        (plan['id']?.toString() ?? '').trim().toLowerCase();
                    final planAppleId =
                        (plan['appleProductId']?.toString() ?? '')
                            .trim()
                            .toLowerCase();
                    final isActivePlan = hasActiveSubscription &&
                        ((planId.isNotEmpty && activePlanId == planId) ||
                            (planAppleId.isNotEmpty &&
                                (activePlanId == planAppleId ||
                                    activeAppleId == planAppleId)));
                    return _buildPlanCard(
                      context,
                      plan,
                      isLoading,
                      false,
                      getDisplayPrice(plan),
                      getPlanTitle(plan),
                      () {
                        Navigator.pop(context);
                        controller.startSubscription(context, plan);
                      },
                      subtitleText: getPlanSubtitle(plan),
                      customOfferTag: getPlanOfferTag(plan),
                      isActivePlan: isActivePlan,
                    );
                  }),

                  const SizedBox(height: 24),

                  // Footer
                  Text(
                    PlatformUtils.getPaymentFooterText(),
                    style: TextStyle(
                      fontSize: 10,
                      color: theme.colorScheme.onSurface.withOpacity(0.4),
                    ),
                    textAlign: TextAlign.center,
                  ),

                  if (Platform.isIOS) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Subscriptions automatically renew unless auto-renew is turned off at least 24 hours before the end of the current period. Manage your subscription in your iTunes Account settings.',
                      style: TextStyle(
                        fontSize: 9,
                        color: theme.colorScheme.onSurface.withOpacity(0.4),
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        GestureDetector(
                          onTap: () => PlatformUtils.launchURL(
                            context,
                            'https://www.apple.com/legal/internet-services/itunes/dev/stdeula/',
                          ),
                          child: const Text(
                            'Terms of Use (EULA)',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.primaryBrand,
                              decoration: TextDecoration.underline,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          '  •  ',
                          style: TextStyle(
                            fontSize: 11,
                            color: theme.colorScheme.onSurface.withOpacity(0.4),
                          ),
                        ),
                        GestureDetector(
                          onTap: () => PlatformUtils.launchURL(
                            context,
                            'https://www.waqtixllp.com/privacy-and-policy',
                          ),
                          child: const Text(
                            'Privacy Policy',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.primaryBrand,
                              decoration: TextDecoration.underline,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBenefitRow(BuildContext context, String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        children: [
          const Icon(
            Icons.check_circle,
            color: AppColors.primaryBrand,
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 14, color: theme.colorScheme.onSurface),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveSubscriptionBanner(
    BuildContext context, {
    required bool isDark,
    required DateTime? expiryDate,
    required String? status,
    required String activePlanId,
    required List<Map<String, dynamic>> plans,
  }) {
    final theme = Theme.of(context);
    String matchedPlanTitle = 'Premium Subscription';
    for (final p in plans) {
      final pid = (p['id']?.toString() ?? '').trim().toLowerCase();
      if (pid.isNotEmpty && pid == activePlanId) {
        matchedPlanTitle = p['title']?.toString() ?? matchedPlanTitle;
        break;
      }
    }
    final isCancelled = (status ?? '').trim().toLowerCase() == 'cancelled';
    final expiryText = expiryDate != null
        ? '${isCancelled ? 'Valid until' : 'Active until'} ${DateFormat('dd MMM yyyy').format(expiryDate)}'
        : null;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF10B981).withValues(alpha: 0.12)
            : const Color(0xFFECFDF5),
        border: Border.all(
          color: const Color(0xFF10B981),
          width: 1.2,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const Icon(
            Icons.verified_user,
            color: Color(0xFF10B981),
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  matchedPlanTitle,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                if (expiryText != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    expiryText,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.75),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            color: const Color(0xFF10B981),
            child: const Text(
              'ACTIVE',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: Colors.white,
                letterSpacing: 0.6,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlanCard(
    BuildContext context,
    Map<String, dynamic> plan,
    bool isLoading,
    bool isUsed,
    String priceText,
    String titleText,
    VoidCallback onTap, {
    String? subtitleText,
    String? customOfferTag,
    bool isActivePlan = false,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final offer = customOfferTag ?? (plan['offer'] as String?);

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      child: InkWell(
        onTap: (isLoading || isUsed) ? null : onTap,
        child: Opacity(
          opacity: isUsed ? 0.5 : 1.0,
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(
                color: isActivePlan
                    ? const Color(0xFF10B981)
                    : theme.colorScheme.onSurface.withOpacity(0.1),
                width: isActivePlan ? 1.5 : 1,
              ),
              color: isDark ? Colors.grey[900] : Colors.white,
            ),
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            titleText,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.0,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                          if (isActivePlan)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              color: const Color(0xFF10B981),
                              child: const Text(
                                'ACTIVE',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                          if (offer != null && !isUsed)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              color: AppColors.primaryBrand,
                              child: Text(
                                offer,
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        priceText,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                      if (subtitleText != null && subtitleText.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          subtitleText,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: theme.colorScheme.onSurface.withOpacity(0.65),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (isUsed)
                  Text(
                    'USED',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.onSurface.withOpacity(0.4),
                    ),
                  )
                else if (isLoading)
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  Icon(
                    Icons.arrow_forward,
                    color: theme.colorScheme.onSurface,
                    size: 20,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
