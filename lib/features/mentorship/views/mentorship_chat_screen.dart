import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/app_colors.dart';
import '../../../notification/repositories/notification_repository.dart';
import '../../candidate/controllers/candidate_controller.dart';
import '../controllers/mentorship_controller.dart';
import '../models/mentorship_models.dart';
import 'widgets/mentorship_widgets.dart';

class MentorshipChatScreen extends ConsumerStatefulWidget {
  final String chatId;
  final MentorChatThreadModel? initialThread;

  const MentorshipChatScreen({
    super.key,
    required this.chatId,
    this.initialThread,
  });

  @override
  ConsumerState<MentorshipChatScreen> createState() => _MentorshipChatScreenState();
}

class _MentorshipChatScreenState extends ConsumerState<MentorshipChatScreen> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _firstUnreadKey = GlobalKey();
  bool _sending = false;
  bool _loadingThread = false;
  bool _threadUnavailable = false;
  bool _hasPerformedInitialScroll = false;
  String? _firstUnreadMessageId;
  int _lastMessageCount = 0;
  MentorChatThreadModel? _loadedThread;

  String get _trimmedChatId => widget.chatId.trim();

  @override
  void initState() {
    super.initState();
    _loadedThread = widget.initialThread;
    Future.microtask(() async {
      if (_trimmedChatId.isEmpty) {
        if (mounted) setState(() => _threadUnavailable = true);
        return;
      }
      final candidate = ref.read(candidateControllerProvider).value;
      if (candidate != null && !candidate.hasMentorshipAccess) return;

      final repo = ref.read(mentorshipRepositoryProvider);
      await repo.markChatRead(_trimmedChatId);

      if (candidate != null && candidate.uid.isNotEmpty) {
        try {
          await ref
              .read(notificationRepositoryProvider)
              .markMatchingNotificationsRead(
                userId: candidate.uid,
                chatId: _trimmedChatId,
              );
        } catch (_) {}
      }

      if (_loadedThread == null) {
        if (mounted) setState(() => _loadingThread = true);
        try {
          final fetched = await repo.getChatById(_trimmedChatId);
          if (mounted) {
            setState(() {
              _loadedThread = fetched;
              _loadingThread = false;
              if (fetched == null) {
                _threadUnavailable = true;
              }
            });
          }
        } catch (_) {
          if (mounted) setState(() => _loadingThread = false);
        }
      }
    });
  }

  void _syncScrollPosition(List<MentorChatMessageModel> messages, String candidateUid) {
    if (messages.isEmpty) {
      _lastMessageCount = 0;
      return;
    }

    if (!_hasPerformedInitialScroll) {
      for (final m in messages) {
        if (m.senderId != candidateUid && !m.isRead) {
          _firstUnreadMessageId = m.messageId;
          break;
        }
      }
      _hasPerformedInitialScroll = true;
      _lastMessageCount = messages.length;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        final unreadCtx = _firstUnreadKey.currentContext;
        if (unreadCtx != null && _scrollController.position.maxScrollExtent > 0) {
          Scrollable.ensureVisible(
            unreadCtx,
            alignment: 0.25,
            duration: const Duration(milliseconds: 220),
          );
          return;
        }
        if (_scrollController.position.maxScrollExtent > 0) {
          _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
        }
      });
      return;
    }

    if (messages.length > _lastMessageCount) {
      _lastMessageCount = messages.length;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      });
    }
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _send(String candidateId) async {
    final text = _messageController.text.trim();
    if (text.isEmpty || _sending) return;

    setState(() => _sending = true);
    try {
      await ref.read(mentorshipRepositoryProvider).sendMessage(
            chatId: _trimmedChatId,
            senderId: candidateId,
            content: text,
          );
      _messageController.clear();
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent + 80,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to send message: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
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
        title: 'MENTOR CHAT',
        description:
            '1-on-1 mentorship messaging requires an active TalentBay Premium subscription.',
      );
    }

    final repo = ref.watch(mentorshipRepositoryProvider);
    final mentorName = _loadedThread?.mentorName ?? 'Mentor Chat';
    final mentorHeadline = _loadedThread?.mentorHeadline ?? '';

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        title: Row(
          children: [
            LiveMentorAvatarBadge(
              mentorId: _loadedThread?.mentorId ?? '',
              fullName: mentorName,
              size: 34,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    mentorName,
                    style: TextStyle(
                      color: textColor,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (mentorHeadline.isNotEmpty)
                    Text(
                      mentorHeadline,
                      style: TextStyle(color: subColor, fontSize: 11),
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
          ],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(color: borderColor, height: 1),
        ),
      ),
      body: candidate == null
          ? const Center(child: CircularProgressIndicator(color: AppColors.primaryBrand))
          : _trimmedChatId.isEmpty
              ? MentorshipErrorState(
                  message: 'This mentorship conversation could not be found.',
                  onRetry: () => context.go('/mentorship/chats'),
                )
              : Column(
              children: [
                Expanded(
                  child: StreamBuilder<List<MentorChatMessageModel>>(
                    stream: repo.watchMessages(_trimmedChatId),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting &&
                          !snapshot.hasData) {
                        return const Center(
                          child: CircularProgressIndicator(color: AppColors.primaryBrand),
                        );
                      }

                      if (snapshot.hasError) {
                        return MentorshipErrorState(
                          message: 'Unable to load conversation messages.',
                          onRetry: () => setState(() {}),
                        );
                      }

                      final messages = snapshot.data ?? const [];
                      if (messages.isEmpty) {
                        if (!_loadingThread && _threadUnavailable) {
                          return MentorshipErrorState(
                            message: 'This mentorship conversation is no longer available.',
                            onRetry: () => context.go('/mentorship/chats'),
                          );
                        }
                        return const MentorshipEmptyState(
                          icon: Icons.waving_hand_outlined,
                          title: 'Start Your Mentorship Conversation',
                          subtitle:
                              'Introduce your goals or ask your first question to begin.',
                        );
                      }

                      _syncScrollPosition(messages, candidate.uid);

                      return LayoutBuilder(
                        builder: (context, constraints) {
                          final maxBubbleWidth =
                              (constraints.maxWidth * 0.78).clamp(180.0, 520.0);
                          return ListView.builder(
                            controller: _scrollController,
                            padding: const EdgeInsets.all(16),
                            itemCount: messages.length,
                            itemBuilder: (context, index) {
                              final msg = messages[index];
                              final isMine = msg.senderId == candidate.uid;
                              final isFirstUnreadAnchor =
                                  _firstUnreadMessageId != null &&
                                  msg.messageId == _firstUnreadMessageId;
                              final timeText = msg.timestamp != null
                                  ? DateFormat('hh:mm a').format(msg.timestamp!)
                                  : '';

                              return Align(
                                key: isFirstUnreadAnchor ? _firstUnreadKey : null,
                                alignment: isMine
                                    ? Alignment.centerRight
                                    : Alignment.centerLeft,
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  constraints: BoxConstraints(
                                    maxWidth: maxBubbleWidth,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isMine
                                        ? AppColors.primaryBrand
                                        : cardColor,
                                    borderRadius: BorderRadius.circular(14),
                                    border: isMine
                                        ? null
                                        : Border.all(color: borderColor),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: isMine
                                        ? CrossAxisAlignment.end
                                        : CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        msg.content,
                                        style: TextStyle(
                                          color: isMine
                                              ? Colors.white
                                              : textColor,
                                          fontSize: 14,
                                          height: 1.35,
                                        ),
                                      ),
                                      if (timeText.isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          timeText,
                                          style: TextStyle(
                                            color: isMine
                                                ? Colors.white
                                                    .withValues(alpha: 0.75)
                                                : subColor,
                                            fontSize: 10,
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
                      );
                    },
                  ),
                ),
                SafeArea(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: bgColor,
                      border: Border(top: BorderSide(color: borderColor)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _messageController,
                            minLines: 1,
                            maxLines: 4,
                            style: TextStyle(color: textColor, fontSize: 14),
                            decoration: InputDecoration(
                              hintText: 'Write a message to your mentor...',
                              hintStyle: TextStyle(color: subColor, fontSize: 13),
                              filled: true,
                              fillColor: cardColor,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(20),
                                borderSide: BorderSide(color: borderColor),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(20),
                                borderSide: BorderSide(color: borderColor),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(
                          onPressed: _sending ? null : () => _send(candidate.uid),
                          style: IconButton.styleFrom(
                            backgroundColor: AppColors.primaryBrand,
                            foregroundColor: Colors.white,
                          ),
                          icon: _sending
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.send),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
