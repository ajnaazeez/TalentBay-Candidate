import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../candidate/controllers/candidate_controller.dart';
import '../../payment/views/subscription_prompt_dialog.dart';
import '../controllers/mentorship_controller.dart';
import '../models/mentorship_models.dart';
import 'widgets/mentorship_widgets.dart';

class MentorDetailsScreen extends ConsumerStatefulWidget {
  final String mentorId;
  final MentorPublicProfile? initialMentor;

  const MentorDetailsScreen({
    super.key,
    required this.mentorId,
    this.initialMentor,
  });

  @override
  ConsumerState<MentorDetailsScreen> createState() => _MentorDetailsScreenState();
}

class _MentorDetailsScreenState extends ConsumerState<MentorDetailsScreen> {
  bool _submitting = false;

  Future<void> _showSendRequestDialog(MentorPublicProfile mentor, String candidateId) async {
    final candidate = ref.read(candidateControllerProvider).value;
    if (candidate == null || !candidate.hasMentorshipAccess) {
      await SubscriptionPromptDialog.show(
        context,
        customTitle: 'PREMIUM REQUIRED FOR MENTORSHIP',
        customMessage:
            'Upgrade to TalentBay Premium to send mentorship requests and connect 1-on-1 with mentors.',
      );
      return;
    }

    final result = await showModalBottomSheet<({String message, List<String> guidanceAreas})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _SendMentorshipRequestSheet(
        mentorName: mentor.fullName,
        initialAreas: candidate.guidanceAreas,
      ),
    );

    if (result == null || !mounted) {
      return;
    }

    setState(() => _submitting = true);
    try {
      final repo = ref.read(mentorshipRepositoryProvider);
      await repo.submitMentorshipRequest(
        mentorId: mentor.uid,
        candidateId: candidateId,
        message: result.message,
        mentorshipGoals: candidate.mentorshipGoals,
        guidanceAreas: result.guidanceAreas,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Mentorship request sent successfully.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to send request: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _updateRequestStatus(
    MentorshipRequestModel request,
    MentorshipRequestStatus nextStatus,
  ) async {
    setState(() => _submitting = true);
    try {
      final repo = ref.read(mentorshipRepositoryProvider);
      final chatId = await repo.respondToRequest(
        requestId: request.requestId,
        status: nextStatus,
      );
      if (!mounted) return;
      if (nextStatus == MentorshipRequestStatus.accepted && chatId != null) {
        context.push('/mentorship/chat/$chatId');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Action failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppColors.backgroundDark : AppColors.backgroundLight;
    final cardColor = isDark ? AppColors.surfaceDark : AppColors.surfaceLight;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final textColor = isDark ? AppColors.textMainDark : AppColors.textMainLight;
    final subColor = isDark ? AppColors.textSubDark : AppColors.textSubLight;

    final candidate = ref.watch(candidateControllerProvider).value;
    if (candidate != null && !candidate.hasMentorshipAccess) {
      return const MentorshipLockedScreen(
        title: 'MENTOR PROFILE',
        description:
            'Viewing detailed mentor profiles and sending mentorship requests require an active TalentBay Premium subscription.',
      );
    }

    final mentorsAsync = ref.watch(availableMentorsProvider);
    final requests =
        ref.watch(candidateMentorshipRequestsProvider).value ?? const <MentorshipRequestModel>[];
    final chats =
        ref.watch(candidateMentorChatsProvider).value ?? const <MentorChatThreadModel>[];

    MentorPublicProfile? liveMentor;
    final list = mentorsAsync.value ?? const [];
    for (final m in list) {
      if (m.uid == widget.mentorId) {
        liveMentor = m;
        break;
      }
    }
    final mentor = liveMentor ?? widget.initialMentor;

    MentorshipRequestModel? existingRequest;
    for (final r in requests) {
      if (r.mentorId == widget.mentorId) {
        existingRequest = r;
        break;
      }
    }

    MentorChatThreadModel? blockedThread;
    for (final c in chats) {
      if (c.mentorId == widget.mentorId && c.hasAnyBlock) {
        blockedThread = c;
        break;
      }
    }

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        title: Text(
          'MENTOR PROFILE',
          style: TextStyle(
            color: textColor,
            fontSize: 18,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.5,
            fontFamily: 'Futura',
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(color: borderColor, height: 1),
        ),
      ),
      body: mentor == null
          ? mentorsAsync.when(
              loading: () => const Center(
                child: CircularProgressIndicator(color: AppColors.primaryBrand),
              ),
              error: (_, _) => MentorshipErrorState(
                message: 'Could not load mentor details.',
                onRetry: () => ref.invalidate(availableMentorsProvider),
              ),
              data: (_) => const MentorshipEmptyState(
                icon: Icons.person_off_outlined,
                title: 'Mentor Not Available',
                subtitle: 'This mentor profile is currently unavailable or inactive.',
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: borderColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          LiveMentorAvatarBadge(
                            mentorId: mentor.uid,
                            fullName: mentor.fullName,
                            initialAvatarUrl: mentor.avatarUrl,
                            size: 64,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  mentor.fullName,
                                  style: TextStyle(
                                    color: textColor,
                                    fontSize: 19,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                if (mentor.headline.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    mentor.headline,
                                    style: TextStyle(color: subColor, fontSize: 13.5),
                                  ),
                                ],
                                const SizedBox(height: 6),
                                Text(
                                  '${mentor.experienceYears} Years Experience',
                                  style: const TextStyle(
                                    color: AppColors.primaryBrand,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (existingRequest != null) ...[
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Text(
                              'Request Status:',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                            MentorshipStatusChip(status: existingRequest.status),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                if (mentor.bio.isNotEmpty) ...[
                  Text(
                    'ABOUT',
                    style: TextStyle(
                      color: subColor,
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: borderColor),
                    ),
                    child: Text(
                      mentor.bio,
                      style: TextStyle(color: textColor, fontSize: 14, height: 1.5),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                if (mentor.expertiseAreas.isNotEmpty) ...[
                  Text(
                    'EXPERTISE AREAS',
                    style: TextStyle(
                      color: subColor,
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: mentor.expertiseAreas
                        .map(
                          (e) => Chip(
                            label: Text(e),
                            backgroundColor: AppColors.primaryBrand.withValues(alpha: 0.1),
                            labelStyle: const TextStyle(
                              color: AppColors.primaryBrand,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 16),
                ],
                if (mentor.languages.isNotEmpty) ...[
                  Text(
                    'LANGUAGES',
                    style: TextStyle(
                      color: subColor,
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: mentor.languages
                        .map(
                          (l) => Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: cardColor,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: borderColor),
                            ),
                            child: Text(l, style: TextStyle(color: textColor, fontSize: 12)),
                          ),
                        )
                        .toList(),
                  ),
                ],
              ],
            ),
      bottomNavigationBar: mentor == null || candidate == null
          ? null
          : SafeArea(
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: bgColor,
                  border: Border(top: BorderSide(color: borderColor)),
                ),
                child: _buildActionButtons(
                  mentor,
                  existingRequest,
                  candidate.uid,
                  blockedThread: blockedThread,
                ),
              ),
            ),
    );
  }

  Widget _buildActionButtons(
    MentorPublicProfile mentor,
    MentorshipRequestModel? existingRequest,
    String candidateId, {
    MentorChatThreadModel? blockedThread,
  }) {
    if (blockedThread != null && blockedThread.hasAnyBlock) {
      final blockedByMe = blockedThread.isBlockedBy(candidateId);
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.block, color: Colors.red, size: 18),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  blockedByMe
                      ? 'You blocked this mentor. Unblock to send requests.'
                      : 'Mentorship requests unavailable (conversation blocked).',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          if (blockedByMe)
            OutlinedButton(
              onPressed: _submitting
                  ? null
                  : () async {
                      setState(() => _submitting = true);
                      try {
                        await ref.read(mentorshipRepositoryProvider).unblockUser(
                              chatId: blockedThread.chatId,
                              userId: candidateId,
                            );
                      } finally {
                        if (mounted) setState(() => _submitting = false);
                      }
                    },
              child: const Text('UNBLOCK MENTOR'),
            ),
        ],
      );
    }

    if (existingRequest != null && existingRequest.isAccepted) {
      return ElevatedButton.icon(
        onPressed: () => context.push('/mentorship/chat/${existingRequest.chatId}'),
        icon: const Icon(Icons.forum_outlined),
        label: const Text('OPEN MENTOR CHAT'),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.statusAccept,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 14),
        ),
      );
    }

    if (existingRequest != null && existingRequest.isPending) {
      if (existingRequest.canCandidateRespond) {
        return Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _submitting
                    ? null
                    : () => _updateRequestStatus(
                          existingRequest,
                          MentorshipRequestStatus.declined,
                        ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.error,
                  side: const BorderSide(color: AppColors.error),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: const Text('REJECT'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ElevatedButton(
                onPressed: _submitting
                    ? null
                    : () => _updateRequestStatus(
                          existingRequest,
                          MentorshipRequestStatus.accepted,
                        ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryBrand,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: const Text('ACCEPT INVITE'),
              ),
            ),
          ],
        );
      }

      return Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          const Text(
            'Mentorship request pending mentor response.',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          TextButton(
            onPressed: _submitting
                ? null
                : () => _updateRequestStatus(
                      existingRequest,
                      MentorshipRequestStatus.cancelled,
                    ),
            child: const Text('CANCEL', style: TextStyle(color: AppColors.error)),
          ),
        ],
      );
    }

    return ElevatedButton.icon(
      onPressed: _submitting ? null : () => _showSendRequestDialog(mentor, candidateId),
      icon: const Icon(Icons.send_outlined),
      label: Text(_submitting ? 'SENDING...' : 'SEND MENTORSHIP REQUEST'),
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.primaryBrand,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 14),
      ),
    );
  }
}

class _SendMentorshipRequestSheet extends StatefulWidget {
  final String mentorName;
  final List<String> initialAreas;

  const _SendMentorshipRequestSheet({
    required this.mentorName,
    required this.initialAreas,
  });

  @override
  State<_SendMentorshipRequestSheet> createState() =>
      _SendMentorshipRequestSheetState();
}

class _SendMentorshipRequestSheetState
    extends State<_SendMentorshipRequestSheet> {
  final TextEditingController _noteController = TextEditingController();
  late final Set<String> _selectedAreas = {...widget.initialAreas};
  String? _noteError;

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final maxHeight = mediaQuery.size.height * 0.9;

    return SafeArea(
      top: false,
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        padding: EdgeInsets.only(bottom: mediaQuery.viewInsets.bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: Colors.grey.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Text(
                  'Request Mentorship from ${widget.mentorName}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Your name, role headline, skills, and goals are shared safely. Private email/phone remain hidden.',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: kDefaultGuidanceAreas.map((area) {
                    final isSelected = _selectedAreas.contains(area);
                    return FilterChip(
                      label: Text(area, style: const TextStyle(fontSize: 11)),
                      selected: isSelected,
                      selectedColor:
                          AppColors.primaryBrand.withValues(alpha: 0.18),
                      onSelected: (v) {
                        setState(() {
                          if (v) {
                            _selectedAreas.add(area);
                          } else {
                            _selectedAreas.remove(area);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                const Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Introduction & Goals',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Text(
                      '* Required',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: AppColors.error,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  'Introduce yourself and mention your mentorship goals before sending a request.',
                  style: TextStyle(fontSize: 11.5, color: Colors.grey),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _noteController,
                  minLines: 3,
                  maxLines: 4,
                  maxLength: 500,
                  onChanged: (_) {
                    if (_noteError != null) {
                      setState(() => _noteError = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText: 'Introduction & goals *',
                    hintText:
                        'Introduce yourself and share what guidance you are looking for...',
                    errorText: _noteError,
                    errorMaxLines: 2,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () {
                      final trimmed = _noteController.text.trim();
                      if (trimmed.isEmpty) {
                        setState(() {
                          _noteError =
                              'Please introduce yourself and describe your mentorship goals before sending.';
                        });
                        return;
                      }
                      Navigator.of(context).pop((
                        message: trimmed,
                        guidanceAreas: _selectedAreas.toList(),
                      ));
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryBrand,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text(
                      'SEND REQUEST',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
