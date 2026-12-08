import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/app_colors.dart';
import '../../candidate/controllers/candidate_controller.dart';
import '../controllers/mentorship_controller.dart';
import '../models/mentorship_models.dart';
import 'widgets/mentorship_widgets.dart';

class MentorshipRequestsScreen extends ConsumerStatefulWidget {
  final String? initialRequestId;

  const MentorshipRequestsScreen({
    super.key,
    this.initialRequestId,
  });

  @override
  ConsumerState<MentorshipRequestsScreen> createState() =>
      _MentorshipRequestsScreenState();
}

class _MentorshipRequestsScreenState
    extends ConsumerState<MentorshipRequestsScreen> {
  MentorshipRequestStatus? _statusFilter;
  String? _busyRequestId;
  final GlobalKey _highlightedCardKey = GlobalKey();
  bool _didScrollToInitial = false;

  void _scrollToHighlightedIfNeeded() {
    if (_didScrollToInitial) return;
    final targetId = widget.initialRequestId?.trim() ?? '';
    if (targetId.isEmpty) return;
    _didScrollToInitial = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _highlightedCardKey.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.15,
          duration: const Duration(milliseconds: 250),
        );
      }
    });
  }

  Future<void> _respond(
    MentorshipRequestModel request,
    MentorshipRequestStatus nextStatus,
  ) async {
    setState(() => _busyRequestId = request.requestId);
    try {
      final chatId = await ref.read(mentorshipRepositoryProvider).respondToRequest(
            requestId: request.requestId,
            status: nextStatus,
          );
      if (!mounted) return;
      if (nextStatus == MentorshipRequestStatus.accepted && chatId != null) {
        context.push('/mentorship/chat/$chatId');
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Request marked as ${nextStatus.label.toLowerCase()}.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to update request: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyRequestId = null);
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
        title: 'MENTORSHIP REQUESTS',
        description:
            'Sending and managing mentorship requests requires an active TalentBay Premium subscription.',
      );
    }

    final requestsAsync = ref.watch(candidateMentorshipRequestsProvider);

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        title: Text(
          'MENTORSHIP REQUESTS',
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
      body: requestsAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.primaryBrand),
        ),
        error: (_, _) => MentorshipErrorState(
          message: 'Could not load mentorship requests.',
          onRetry: () => ref.invalidate(candidateMentorshipRequestsProvider),
        ),
        data: (requests) {
          final filtered = _statusFilter == null
              ? requests
              : requests.where((r) => r.status == _statusFilter).toList();
          if (_statusFilter == null &&
              filtered.any((r) => r.requestId == widget.initialRequestId)) {
            _scrollToHighlightedIfNeeded();
          }

          return Column(
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text('All (${requests.length})'),
                        selected: _statusFilter == null,
                        selectedColor: AppColors.primaryBrand.withValues(alpha: 0.18),
                        onSelected: (_) => setState(() => _statusFilter = null),
                      ),
                    ),
                    for (final s in MentorshipRequestStatus.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(
                            '${s.label} (${requests.where((r) => r.status == s).length})',
                          ),
                          selected: _statusFilter == s,
                          selectedColor: AppColors.primaryBrand.withValues(alpha: 0.18),
                          onSelected: (_) => setState(() => _statusFilter = s),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? MentorshipEmptyState(
                        icon: Icons.inbox_outlined,
                        title: 'No Mentorship Requests',
                        subtitle:
                            'Requests you send to mentors or invitations from mentors will appear here.',
                        actionLabel: 'FIND MENTORS',
                        onAction: () => context.push('/mentorship/discover'),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          final req = filtered[index];
                          final isHighlighted = widget.initialRequestId != null &&
                              widget.initialRequestId!.trim().isNotEmpty &&
                              req.requestId == widget.initialRequestId!.trim();
                          final isBusy = _busyRequestId == req.requestId;
                          final timestamp = req.updatedAt ?? req.createdAt;
                          final dateLabel = timestamp != null
                              ? DateFormat('MMM d, yyyy').format(timestamp)
                              : '';

                          return Container(
                            key: isHighlighted ? _highlightedCardKey : null,
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: cardColor,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isHighlighted
                                    ? AppColors.primaryBrand
                                    : borderColor,
                                width: isHighlighted ? 2 : 1,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    LiveMentorAvatarBadge(
                                      mentorId: req.mentorId,
                                      fullName: req.mentorName.isNotEmpty
                                          ? req.mentorName
                                          : 'Mentor',
                                      size: 42,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            req.mentorName.isNotEmpty
                                                ? req.mentorName
                                                : 'Mentor #${req.mentorId.substring(0, req.mentorId.length.clamp(0, 8))}',
                                            style: TextStyle(
                                              color: textColor,
                                              fontWeight: FontWeight.w800,
                                              fontSize: 15,
                                            ),
                                          ),
                                          if (req.mentorHeadline.isNotEmpty) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              req.mentorHeadline,
                                              style: TextStyle(color: subColor, fontSize: 12),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    MentorshipStatusChip(status: req.status),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.primaryBrand.withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        req.isOutgoingFromCandidate
                                            ? 'SENT BY YOU'
                                            : 'MENTOR INVITE',
                                        style: const TextStyle(
                                          color: AppColors.primaryBrand,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    if (dateLabel.isNotEmpty) ...[
                                      const SizedBox(width: 8),
                                      Text(
                                        dateLabel,
                                        style: TextStyle(color: subColor, fontSize: 11),
                                      ),
                                    ],
                                  ],
                                ),
                                if (req.message.isNotEmpty) ...[
                                  const SizedBox(height: 10),
                                  Text(
                                    req.message,
                                    style: TextStyle(color: textColor, fontSize: 13, height: 1.4),
                                  ),
                                ],
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    if (req.canCandidateCancel)
                                      OutlinedButton(
                                        onPressed: isBusy
                                            ? null
                                            : () => _respond(
                                                  req,
                                                  MentorshipRequestStatus.cancelled,
                                                ),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: AppColors.error,
                                          side: const BorderSide(color: AppColors.error),
                                        ),
                                        child: Text(isBusy ? 'CANCELLING...' : 'CANCEL REQUEST'),
                                      ),
                                    if (req.canCandidateRespond) ...[
                                      ElevatedButton(
                                        onPressed: isBusy
                                            ? null
                                            : () => _respond(
                                                  req,
                                                  MentorshipRequestStatus.accepted,
                                                ),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppColors.primaryBrand,
                                          foregroundColor: Colors.white,
                                        ),
                                        child: const Text('ACCEPT'),
                                      ),
                                      OutlinedButton(
                                        onPressed: isBusy
                                            ? null
                                            : () => _respond(
                                                  req,
                                                  MentorshipRequestStatus.declined,
                                                ),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: AppColors.error,
                                          side: const BorderSide(color: AppColors.error),
                                        ),
                                        child: const Text('DECLINE'),
                                      ),
                                    ],
                                    if (req.isAccepted)
                                      ElevatedButton.icon(
                                        onPressed: () =>
                                            context.push('/mentorship/chat/${req.chatId}'),
                                        icon: const Icon(Icons.forum_outlined, size: 16),
                                        label: const Text('OPEN CHAT'),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppColors.statusAccept,
                                          foregroundColor: Colors.white,
                                        ),
                                      ),
                                    if (req.status == MentorshipRequestStatus.declined ||
                                        req.status == MentorshipRequestStatus.cancelled)
                                      TextButton(
                                        onPressed: () =>
                                            context.push('/mentorship/mentor/${req.mentorId}'),
                                        child: const Text('VIEW MENTOR'),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
