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
  final ValueNotifier<bool> _showScrollToBottom = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _hasNewIncomingWhileScrolledUp =
      ValueNotifier<bool>(false);
  bool _sending = false;
  bool _loadingThread = false;
  bool _threadUnavailable = false;
  bool _isNearBottom = true;
  int _lastMessageCount = 0;
  MentorChatThreadModel? _loadedThread;
  late Stream<List<MentorChatMessageModel>> _messagesStream;
  late Stream<MentorChatThreadModel?> _chatThreadStream;

  String get _trimmedChatId => widget.chatId.trim();

  @override
  void initState() {
    super.initState();
    _loadedThread = widget.initialThread;
    final repo = ref.read(mentorshipRepositoryProvider);
    _messagesStream = repo.watchMessages(_trimmedChatId);
    _chatThreadStream = repo.watchChatById(_trimmedChatId);
    _scrollController.addListener(_onScroll);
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

  @override
  void didUpdateWidget(covariant MentorshipChatScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chatId.trim() != _trimmedChatId) {
      final repo = ref.read(mentorshipRepositoryProvider);
      _messagesStream = repo.watchMessages(_trimmedChatId);
      _chatThreadStream = repo.watchChatById(_trimmedChatId);
      _isNearBottom = true;
      _lastMessageCount = 0;
      _showScrollToBottom.value = false;
      _hasNewIncomingWhileScrolledUp.value = false;
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    // With reverse: true, offset 0 is the latest message at the bottom
    final showButton = _scrollController.offset > 120;
    _isNearBottom = !showButton;
    if (showButton != _showScrollToBottom.value) {
      _showScrollToBottom.value = showButton;
    }
    if (!showButton && _hasNewIncomingWhileScrolledUp.value) {
      _hasNewIncomingWhileScrolledUp.value = false;
    }
  }

  void _scrollToLatest({bool jump = false}) {
    _hasNewIncomingWhileScrolledUp.value = false;
    if (!_scrollController.hasClients) return;
    if (jump) {
      _scrollController.jumpTo(0);
    } else {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    }
  }

  void _handleMessageListChanges(
    List<MentorChatMessageModel> messages,
    String candidateUid,
  ) {
    if (messages.isEmpty) {
      _lastMessageCount = 0;
      return;
    }

    if (_lastMessageCount == 0) {
      _lastMessageCount = messages.length;
      return;
    }

    if (messages.length > _lastMessageCount) {
      _lastMessageCount = messages.length;
      final latest = messages.last;
      if (latest.senderId == candidateUid || _isNearBottom) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _scrollToLatest();
        });
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_hasNewIncomingWhileScrolledUp.value) {
            _hasNewIncomingWhileScrolledUp.value = true;
          }
        });
      }
    } else {
      _lastMessageCount = messages.length;
    }
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _showScrollToBottom.dispose();
    _hasNewIncomingWhileScrolledUp.dispose();
    super.dispose();
  }

  Future<void> _send(String candidateId) async {
    final text = _messageController.text.trim();
    if (text.isEmpty || _sending) return;

    setState(() => _sending = true);
    _messageController.clear();
    _isNearBottom = true;
    try {
      await ref.read(mentorshipRepositoryProvider).sendMessage(
            chatId: _trimmedChatId,
            senderId: candidateId,
            content: text,
          );
      if (mounted) _scrollToLatest();
    } catch (e) {
      if (mounted) {
        if (_messageController.text.isEmpty) {
          _messageController.text = text;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to send message: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _showMessageOptions(
    BuildContext context,
    MentorChatMessageModel msg,
  ) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit, color: Colors.blue),
              title: const Text('Edit Message'),
              onTap: () {
                Navigator.of(sheetCtx).pop();
                _showEditMessageDialog(context, msg);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.red),
              title: const Text('Delete for Everyone'),
              onTap: () {
                Navigator.of(sheetCtx).pop();
                _confirmDeleteMessage(context, msg);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _showEditMessageDialog(
    BuildContext context,
    MentorChatMessageModel msg,
  ) {
    showDialog(
      context: context,
      builder: (dialogCtx) => _EditMentorMessageDialog(
        initialText: msg.content,
        onSave: (newText) async {
          final messenger = ScaffoldMessenger.of(this.context);
          if (newText.isEmpty || newText == msg.content.trim()) return;
          try {
            await ref.read(mentorshipRepositoryProvider).editMessage(
                  chatId: _trimmedChatId,
                  messageId: msg.messageId,
                  newContent: newText,
                );
          } catch (e) {
            if (mounted) {
              messenger.showSnackBar(
                SnackBar(content: Text('Error editing message: $e')),
              );
            }
          }
        },
      ),
    );
  }

  void _confirmDeleteMessage(
    BuildContext context,
    MentorChatMessageModel msg,
  ) {
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Delete message?'),
        content: const Text(
          'This message will be deleted for everyone in this chat.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
          ),
          TextButton(
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(this.context);
              Navigator.of(dialogCtx).pop();
              try {
                await ref.read(mentorshipRepositoryProvider).deleteMessage(
                      chatId: _trimmedChatId,
                      messageId: msg.messageId,
                    );
              } catch (e) {
                if (mounted) {
                  messenger.showSnackBar(
                    SnackBar(content: Text('Error deleting message: $e')),
                  );
                }
              }
            },
            child: const Text(
              'Delete for Everyone',
              style: TextStyle(color: Colors.red),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmBlockToggle({
    required bool currentlyBlockedByMe,
    required String candidateId,
  }) async {
    if (candidateId.trim().isEmpty || _trimmedChatId.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(currentlyBlockedByMe ? 'Unblock mentor?' : 'Block mentor?'),
        content: Text(
          currentlyBlockedByMe
              ? 'You will be able to exchange messages and mentorship requests with this mentor again.'
              : 'Blocked mentors cannot send you messages or future mentorship requests until you unblock them.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: Text(
              currentlyBlockedByMe ? 'Unblock' : 'Block',
              style: TextStyle(
                color: currentlyBlockedByMe ? AppColors.primaryBrand : Colors.red,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    try {
      final repo = ref.read(mentorshipRepositoryProvider);
      if (currentlyBlockedByMe) {
        await repo.unblockUser(chatId: _trimmedChatId, userId: candidateId);
        messenger.showSnackBar(
          const SnackBar(content: Text('Mentor unblocked.')),
        );
      } else {
        await repo.blockUser(chatId: _trimmedChatId, userId: candidateId);
        messenger.showSnackBar(
          const SnackBar(content: Text('Mentor blocked.')),
        );
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Action failed: $e')),
      );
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

    return StreamBuilder<MentorChatThreadModel?>(
      stream: _chatThreadStream,
      initialData: _loadedThread,
      builder: (context, threadSnapshot) {
        final activeThread = threadSnapshot.data ?? _loadedThread;
        final mentorName = activeThread?.mentorName ?? 'Mentor Chat';
        final mentorHeadline = activeThread?.mentorHeadline ?? '';
        final hasAnyBlock = activeThread?.hasAnyBlock ?? false;
        final isBlockedByMe = candidate != null &&
            (activeThread?.isBlockedBy(candidate.uid) ?? false);

        return Scaffold(
          backgroundColor: bgColor,
          appBar: AppBar(
            backgroundColor: bgColor,
            elevation: 0,
            title: Row(
              children: [
                LiveMentorAvatarBadge(
                  mentorId: activeThread?.mentorId ?? '',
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
            actions: [
              if (candidate != null && _trimmedChatId.isNotEmpty)
                PopupMenuButton<String>(
                  icon: Icon(Icons.more_vert, color: textColor),
                  onSelected: (value) {
                    if (value == 'block_toggle') {
                      _confirmBlockToggle(
                        currentlyBlockedByMe: isBlockedByMe,
                        candidateId: candidate.uid,
                      );
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem<String>(
                      value: 'block_toggle',
                      child: Row(
                        children: [
                          Icon(
                            isBlockedByMe
                                ? Icons.check_circle_outline
                                : Icons.block,
                            color: isBlockedByMe
                                ? AppColors.primaryBrand
                                : Colors.red,
                            size: 18,
                          ),
                          const SizedBox(width: 10),
                          Text(isBlockedByMe ? 'Unblock User' : 'Block User'),
                        ],
                      ),
                    ),
                  ],
                ),
            ],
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
                  child: Stack(
                    children: [
                      StreamBuilder<List<MentorChatMessageModel>>(
                        stream: _messagesStream,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState == ConnectionState.waiting &&
                              !snapshot.hasData) {
                            return const Center(
                              child: CircularProgressIndicator(color: AppColors.primaryBrand),
                            );
                          }

                          if (snapshot.hasError && !snapshot.hasData) {
                            return MentorshipErrorState(
                              message: 'Unable to load conversation messages.',
                              onRetry: () => setState(() {
                                _messagesStream = ref
                                    .read(mentorshipRepositoryProvider)
                                    .watchMessages(_trimmedChatId);
                              }),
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

                          _handleMessageListChanges(messages, candidate.uid);
                          final reversedMessages = messages.reversed.toList();
                          final indexById = <String, int>{
                            for (var i = 0; i < reversedMessages.length; i++)
                              reversedMessages[i].messageId: i,
                          };

                          return LayoutBuilder(
                            builder: (context, constraints) {
                              final maxBubbleWidth =
                                  (constraints.maxWidth * 0.78).clamp(180.0, 520.0);
                              return ListView.builder(
                                key: PageStorageKey('mentor_chat_messages_$_trimmedChatId'),
                                controller: _scrollController,
                                reverse: true,
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: const EdgeInsets.all(16),
                                itemCount: reversedMessages.length,
                                findChildIndexCallback: (Key key) {
                                  if (key is ValueKey<String>) {
                                    return indexById[key.value];
                                  }
                                  return null;
                                },
                                itemBuilder: (context, index) {
                                  final msg = reversedMessages[index];
                                  final currentUid = candidate.uid.trim();
                                  final isMine = currentUid.isNotEmpty &&
                                      msg.senderId.trim() == currentUid;
                                  final timeText = msg.timestamp != null
                                      ? DateFormat('hh:mm a').format(msg.timestamp!)
                                      : '';

                                  return Align(
                                    key: ValueKey(msg.messageId),
                                alignment: isMine
                                    ? Alignment.centerRight
                                    : Alignment.centerLeft,
                                child: GestureDetector(
                                  onLongPress: (isMine && !msg.deleted)
                                      ? () => _showMessageOptions(context, msg)
                                      : null,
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
                                      if (msg.deleted)
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.block,
                                              size: 14,
                                              color: isMine
                                                  ? Colors.white.withValues(alpha: 0.8)
                                                  : subColor,
                                            ),
                                            const SizedBox(width: 6),
                                            Flexible(
                                              child: Text(
                                                msg.displayContentFor(isMine: isMine),
                                                style: TextStyle(
                                                  color: isMine
                                                      ? Colors.white.withValues(alpha: 0.85)
                                                      : subColor,
                                                  fontSize: 13.5,
                                                  fontStyle: FontStyle.italic,
                                                  height: 1.35,
                                                ),
                                              ),
                                            ),
                                          ],
                                        )
                                      else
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
                                      if (timeText.isNotEmpty ||
                                          (msg.isEdited && !msg.deleted)) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          msg.isEdited && !msg.deleted
                                              ? (timeText.isNotEmpty
                                                  ? 'Edited · $timeText'
                                                  : 'Edited')
                                              : timeText,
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
                                ),
                              );
                            },
                          );
                        },
                      );
                    },
                      ),
                      ValueListenableBuilder<bool>(
                        valueListenable: _showScrollToBottom,
                        builder: (context, showButton, _) {
                          if (!showButton) return const SizedBox.shrink();
                          return Positioned(
                            bottom: 12,
                            right: 16,
                            child: ValueListenableBuilder<bool>(
                              valueListenable: _hasNewIncomingWhileScrolledUp,
                              builder: (context, hasNew, _) {
                                return Material(
                                  elevation: 4,
                                  color: hasNew
                                      ? AppColors.primaryBrand
                                      : cardColor,
                                  borderRadius: BorderRadius.circular(24),
                                  child: InkWell(
                                    onTap: () => _scrollToLatest(),
                                    borderRadius: BorderRadius.circular(24),
                                    child: Container(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: hasNew ? 12 : 10,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(24),
                                        border: Border.all(
                                          color: hasNew
                                              ? AppColors.primaryBrand
                                              : borderColor,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (hasNew) ...[
                                            const Text(
                                              'New messages',
                                              style: TextStyle(
                                                color: Colors.white,
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                          ],
                                          Icon(
                                            Icons.keyboard_arrow_down,
                                            size: 20,
                                            color: hasNew
                                                ? Colors.white
                                                : textColor,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                if (hasAnyBlock)
                  SafeArea(
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: cardColor,
                        border: Border(top: BorderSide(color: borderColor)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.block, color: Colors.red, size: 18),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              isBlockedByMe
                                  ? 'You blocked this mentor. Unblock to message or send mentorship requests.'
                                  : 'You have been blocked. Messaging is disabled.',
                              style: TextStyle(color: subColor, fontSize: 12.5),
                            ),
                          ),
                          if (isBlockedByMe)
                            TextButton(
                              onPressed: () => _confirmBlockToggle(
                                currentlyBlockedByMe: true,
                                candidateId: candidate.uid,
                              ),
                              child: const Text(
                                'UNBLOCK',
                                style: TextStyle(
                                  color: AppColors.primaryBrand,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  )
                else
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
                              onSubmitted: (_) => _send(candidate.uid),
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
      },
    );
  }
}

class _EditMentorMessageDialog extends StatefulWidget {
  final String initialText;
  final Future<void> Function(String newText) onSave;

  const _EditMentorMessageDialog({
    required this.initialText,
    required this.onSave,
  });

  @override
  State<_EditMentorMessageDialog> createState() =>
      _EditMentorMessageDialogState();
}

class _EditMentorMessageDialogState extends State<_EditMentorMessageDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialText);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit Message'),
      content: TextField(
        controller: _controller,
        decoration: const InputDecoration(
          hintText: 'Enter new message',
          border: OutlineInputBorder(),
        ),
        maxLines: 4,
        minLines: 1,
        textCapitalization: TextCapitalization.sentences,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
        ),
        TextButton(
          onPressed: () {
            final newText = _controller.text.trim();
            Navigator.of(context).pop();
            widget.onSave(newText);
          },
          child: const Text('Save', style: TextStyle(color: Colors.blue)),
        ),
      ],
    );
  }
}
