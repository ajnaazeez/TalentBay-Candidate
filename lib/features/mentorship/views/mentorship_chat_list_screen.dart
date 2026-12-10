import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/app_colors.dart';
import '../../candidate/controllers/candidate_controller.dart';
import '../controllers/mentorship_controller.dart';
import 'widgets/mentorship_widgets.dart';

class MentorshipChatListScreen extends ConsumerWidget {
  const MentorshipChatListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppColors.backgroundDark : AppColors.backgroundLight;
    final cardColor = isDark ? AppColors.surfaceDark : AppColors.surfaceLight;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final textColor = isDark ? AppColors.textMainDark : AppColors.textMainLight;
    final subColor = isDark ? AppColors.textSubDark : AppColors.textSubLight;

    final candidate = ref.watch(candidateControllerProvider).value;
    if (candidate != null && !candidate.hasMentorshipAccess) {
      return const MentorshipLockedScreen(
        title: 'MENTOR CHATS',
        description:
            '1-on-1 mentorship conversations require an active TalentBay Premium subscription.',
      );
    }

    final chatsAsync = ref.watch(candidateMentorChatsProvider);

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        title: Text(
          'MENTOR CHATS',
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
      body: chatsAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.primaryBrand),
        ),
        error: (_, _) => MentorshipErrorState(
          message: 'Unable to load mentor conversations.',
          onRetry: () => ref.invalidate(candidateMentorChatsProvider),
        ),
        data: (threads) {
          if (threads.isEmpty) {
            return MentorshipEmptyState(
              icon: Icons.forum_outlined,
              title: 'No Mentor Conversations Yet',
              subtitle:
                  'Messaging becomes available automatically once your mentorship request is accepted.',
              actionLabel: 'FIND MENTORS',
              onAction: () => context.push('/mentorship/discover'),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: threads.length,
            itemBuilder: (context, index) {
              final thread = threads[index];
              final timeLabel = thread.lastMessageTime != null
                  ? DateFormat('MMM d').format(thread.lastMessageTime!)
                  : '';

              return InkWell(
                onTap: () => context.push('/mentorship/chat/${thread.chatId}', extra: thread),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    children: [
                      LiveMentorAvatarBadge(
                        mentorId: thread.mentorId,
                        fullName: thread.mentorName,
                        size: 46,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    thread.mentorName,
                                    style: TextStyle(
                                      color: textColor,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (timeLabel.isNotEmpty)
                                  Text(
                                    timeLabel,
                                    style: TextStyle(color: subColor, fontSize: 11),
                                  ),
                              ],
                            ),
                            if (thread.mentorHeadline.isNotEmpty)
                              Text(
                                thread.mentorHeadline,
                                style: TextStyle(color: subColor, fontSize: 11),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            const SizedBox(height: 4),
                            Text(
                              thread.hasAnyBlock
                                  ? 'Blocked conversation'
                                  : thread.lastMessage.isNotEmpty
                                      ? thread.lastMessage
                                      : 'Conversation started • Say hello!',
                              style: TextStyle(
                                color: thread.hasAnyBlock ? Colors.red : subColor,
                                fontSize: 13,
                                fontStyle: thread.hasAnyBlock
                                    ? FontStyle.italic
                                    : FontStyle.normal,
                                fontWeight: thread.unreadCountCandidate > 0
                                    ? FontWeight.w700
                                    : FontWeight.w400,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      if (thread.unreadCountCandidate > 0) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppColors.primaryBrand,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(
                            '${thread.unreadCountCandidate}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
