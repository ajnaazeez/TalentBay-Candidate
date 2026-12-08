import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../payment/views/subscription_prompt_dialog.dart';
import '../../../../core/theme/app_colors.dart';
import '../../controllers/mentorship_controller.dart';
import '../../models/mentorship_models.dart';

void openMentorshipUpgradeDialog(BuildContext context) {
  SubscriptionPromptDialog.show(
    context,
    customTitle: 'UNLOCK 1-ON-1 MENTORSHIP',
    customMessage:
        'Upgrade to TalentBay Premium to discover verified industry mentors, send mentorship requests, manage your opt-in profile, and chat 1-on-1.',
  );
}

class MentorshipLockedScreen extends StatelessWidget {
  final String title;
  final String description;

  const MentorshipLockedScreen({
    super.key,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppColors.backgroundDark : AppColors.backgroundLight;
    final cardColor = isDark ? AppColors.surfaceDark : AppColors.surfaceLight;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final textColor = isDark ? AppColors.textMainDark : AppColors.textMainLight;
    final subColor = isDark ? AppColors.textSubDark : AppColors.textSubLight;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        title: Text(
          title.toUpperCase(),
          style: TextStyle(
            color: textColor,
            fontSize: 17,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.3,
            fontFamily: 'Futura',
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(color: borderColor, height: 1),
        ),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AppColors.primaryBrand.withValues(alpha: 0.4),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.primaryBrand.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.lock_outline_rounded,
                      size: 32,
                      color: AppColors.primaryBrand,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      'PREMIUM FEATURE – UPGRADE TO UNLOCK',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.warning,
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    description,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: subColor,
                      fontSize: 13.5,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () => openMentorshipUpgradeDialog(context),
                      icon: const Icon(Icons.workspace_premium, size: 18),
                      label: const Text(
                        'UPGRADE TO PREMIUM',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryBrand,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Uint8List? decodeMentorDataUriBytes(String? rawUrl) {
  final trimmed = rawUrl?.trim() ?? '';
  if (!trimmed.toLowerCase().startsWith('data:image/')) return null;

  try {
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.data != null) {
      final bytes = uri.data!.contentAsBytes();
      if (bytes.isNotEmpty) return bytes;
    }
  } catch (_) {}

  final commaIndex = trimmed.indexOf(',');
  if (commaIndex == -1 || commaIndex >= trimmed.length - 1) return null;
  try {
    final bytes = base64Decode(trimmed.substring(commaIndex + 1).trim());
    return bytes.isNotEmpty ? bytes : null;
  } catch (_) {
    return null;
  }
}

bool isMentorHttpImageUrl(String? rawUrl) {
  final trimmed = rawUrl?.trim() ?? '';
  final uri = Uri.tryParse(trimmed);
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}

class LiveMentorAvatarBadge extends ConsumerWidget {
  final String mentorId;
  final String fullName;
  final String? initialAvatarUrl;
  final double size;

  const LiveMentorAvatarBadge({
    super.key,
    required this.mentorId,
    required this.fullName,
    this.initialAvatarUrl,
    this.size = 48,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fallbackUrl = initialAvatarUrl?.trim();
    final asyncAvatar = mentorId.trim().isEmpty
        ? null
        : ref.watch(mentorAvatarUrlProvider(mentorId));
    final resolvedUrl = (asyncAvatar?.value?.trim().isNotEmpty == true)
        ? asyncAvatar!.value!.trim()
        : (fallbackUrl != null && fallbackUrl.isNotEmpty ? fallbackUrl : null);

    return MentorAvatarBadge(
      fullName: fullName,
      avatarUrl: resolvedUrl,
      size: size,
    );
  }
}

class MentorAvatarBadge extends StatelessWidget {
  final String fullName;
  final String? avatarUrl;
  final double size;

  const MentorAvatarBadge({
    super.key,
    required this.fullName,
    this.avatarUrl,
    this.size = 48,
  });

  String get _initials {
    final parts = fullName
        .trim()
        .split(RegExp(r'\s+'))
        .where((e) => e.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'M';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Widget _buildInitialsFallback() {
    return Center(
      child: Text(
        _initials,
        style: TextStyle(
          color: AppColors.primaryBrand,
          fontWeight: FontWeight.w900,
          fontSize: size * 0.36,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final trimmed = avatarUrl?.trim() ?? '';
    final dataUriBytes = decodeMentorDataUriBytes(trimmed);
    final isHttp = dataUriBytes == null && isMentorHttpImageUrl(trimmed);

    Widget content;
    if (dataUriBytes != null) {
      content = Image.memory(
        dataUriBytes,
        key: ValueKey('mem:${trimmed.hashCode}:${trimmed.length}'),
        width: size,
        height: size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _buildInitialsFallback(),
      );
    } else if (isHttp) {
      content = Image.network(
        trimmed,
        key: ValueKey('net:$trimmed'),
        width: size,
        height: size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) return child;
          return Stack(
            fit: StackFit.expand,
            children: [
              _buildInitialsFallback(),
              child,
            ],
          );
        },
        errorBuilder: (_, _, _) => _buildInitialsFallback(),
      );
    } else {
      content = _buildInitialsFallback();
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.primaryBrand.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.primaryBrand.withValues(alpha: 0.28),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: content,
    );
  }
}

class MentorshipStatusChip extends StatelessWidget {
  final MentorshipRequestStatus status;

  const MentorshipStatusChip({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    Color color;
    switch (status) {
      case MentorshipRequestStatus.accepted:
        color = AppColors.statusAccept;
      case MentorshipRequestStatus.pending:
        color = AppColors.warning;
      case MentorshipRequestStatus.declined:
        color = AppColors.error;
      case MentorshipRequestStatus.cancelled:
        color = Colors.grey;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        status.label.toUpperCase(),
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

class MentorshipErrorState extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const MentorshipErrorState({
    super.key,
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isDark ? AppColors.borderDark : AppColors.borderLight,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: AppColors.error, size: 36),
              const SizedBox(height: 12),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('RETRY'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryBrand,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class MentorshipEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  const MentorshipEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.primaryBrand.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 36, color: AppColors.primaryBrand),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: isDark ? AppColors.textMainDark : AppColors.textMainLight,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                height: 1.45,
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: onAction,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryBrand,
                  foregroundColor: Colors.white,
                ),
                child: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
