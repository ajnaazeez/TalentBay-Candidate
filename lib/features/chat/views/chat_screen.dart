import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../candidate/controllers/candidate_controller.dart';
import '../models/chat_model.dart';
import '../repositories/chat_repository.dart';
import '../../../../core/utils/firebase_error_handler.dart';
import '../../../../core/theme/app_colors.dart';

class ChatScreen extends ConsumerStatefulWidget {
  final String chatId;
  final String jobTitle;
  final String companyName;
  final String? companyLogoUrl;
  final String recipientName; // Recruiter name usually

  const ChatScreen({
    super.key,
    required this.chatId,
    required this.jobTitle,
    required this.companyName,
    this.companyLogoUrl,
    this.recipientName = 'Recruiter',
  });

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen>
    with SingleTickerProviderStateMixin {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _focusNode = FocusNode();
  bool _isSending = false;
  final ValueNotifier<bool> _showScrollToBottom = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _hasNewMessageWhileScrolledUp =
      ValueNotifier<bool>(false);
  late Stream<List<MessageModel>> _messagesStream;
  late Stream<ChatModel?> _chatStream;
  bool _hasMarkedInitialRead = false;
  int _knownMessageCount = 0;

  @override
  void initState() {
    super.initState();
    final repo = ref.read(chatRepositoryProvider);
    _messagesStream = repo.getMessages(widget.chatId);
    _chatStream = repo.watchChat(widget.chatId);
    _scrollController.addListener(_scrollListener);
    _markMessagesAsRead();
  }

  @override
  void didUpdateWidget(covariant ChatScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chatId != widget.chatId) {
      final repo = ref.read(chatRepositoryProvider);
      _messagesStream = repo.getMessages(widget.chatId);
      _chatStream = repo.watchChat(widget.chatId);
      _hasMarkedInitialRead = false;
      _knownMessageCount = 0;
      _showScrollToBottom.value = false;
      _hasNewMessageWhileScrolledUp.value = false;
      _markMessagesAsRead();
    }
  }

  Future<void> _markMessagesAsRead() async {
    final candidateState = ref.read(candidateControllerProvider);
    if (candidateState.value == null) return;
    final userId = candidateState.value!.uid;

    try {
      await ref.read(chatRepositoryProvider).markAsRead(widget.chatId, userId);
    } catch (e) {
      debugPrint('Error marking messages as read: $e');
    }
  }

  void _scrollListener() {
    if (_scrollController.hasClients) {
      // Show scroll to bottom button when scrolled up without rebuilding the whole screen
      final showButton = _scrollController.offset > 100;
      if (showButton != _showScrollToBottom.value) {
        _showScrollToBottom.value = showButton;
      }
      if (!showButton && _hasNewMessageWhileScrolledUp.value) {
        _hasNewMessageWhileScrolledUp.value = false;
      }
    }
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.removeListener(_scrollListener);
    _scrollController.dispose();
    _showScrollToBottom.dispose();
    _hasNewMessageWhileScrolledUp.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    _hasNewMessageWhileScrolledUp.value = false;
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty || _isSending) return;

    final candidateState = ref.read(candidateControllerProvider);
    final senderId =
        candidateState.value?.uid ?? FirebaseAuth.instance.currentUser?.uid;
    if (senderId == null || senderId.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to send message: user session not ready.'),
          ),
        );
      }
      return;
    }

    setState(() => _isSending = true);
    _messageController.clear();

    try {
      await ref
          .read(chatRepositoryProvider)
          .sendMessage(
            chatId: widget.chatId,
            senderId: senderId,
            content: text,
          );
      _scrollToBottom();
    } catch (e) {
      if (mounted) {
        if (_messageController.text.isEmpty) {
          _messageController.text = text;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Error sending message: ${FirebaseErrorHandler.getMessage(e)}',
            ),
            backgroundColor: Colors.red[400],
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSending = false);
      }
    }
  }

  void _showMessageOptions(BuildContext context, MessageModel message) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      constraints: BoxConstraints(
        maxWidth: MediaQuery.of(context).size.shortestSide >= 600 ? 550 : double.infinity,
      ),
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.edit, color: Colors.blue),
                title: const Text('Edit Message'),
                onTap: () {
                  Navigator.pop(context);
                  _showEditDialog(context, message);
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
                title: const Text('Delete for Everyone'),
                onTap: () {
                  Navigator.pop(context);
                  _confirmDelete(context, message);
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  void _showEditDialog(BuildContext context, MessageModel message) {
    showDialog(
      context: context,
      builder: (dialogCtx) => _EditChatMessageDialog(
        initialText: message.decryptedContent,
        onSave: (newText) async {
          final messenger = ScaffoldMessenger.of(this.context);
          if (newText.isEmpty || newText == message.decryptedContent) return;
          try {
            await ref.read(chatRepositoryProvider).editMessage(
                  chatId: widget.chatId,
                  messageId: message.id,
                  newContent: newText,
                );
          } catch (e) {
            if (mounted) {
              messenger.showSnackBar(
                SnackBar(
                  content: Text(
                    'Error editing message: ${FirebaseErrorHandler.getMessage(e)}',
                  ),
                ),
              );
            }
          }
        },
      ),
    );
  }

  void _confirmDelete(BuildContext context, MessageModel message) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Delete message?'),
          content: const Text(
            'This message will be deleted for everyone in this chat.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
            ),
            TextButton(
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(this.context);
                Navigator.pop(context);
                try {
                  final deletedBy =
                      ref.read(candidateControllerProvider).value?.uid;
                  await ref
                      .read(chatRepositoryProvider)
                      .deleteMessage(
                        chatId: widget.chatId,
                        messageId: message.id,
                        deletedBy: deletedBy,
                      );
                } catch (e) {
                  if (mounted) {
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(
                          'Error deleting message: ${FirebaseErrorHandler.getMessage(e)}',
                        ),
                      ),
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
        );
      },
    );
  }

  Future<void> _confirmBlockToggle({
    required bool currentlyBlockedByMe,
    required String userId,
  }) async {
    if (userId.trim().isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(currentlyBlockedByMe ? 'Unblock user?' : 'Block user?'),
        content: Text(
          currentlyBlockedByMe
              ? 'You will be able to send and receive messages in this conversation again.'
              : 'Blocked users cannot send you messages, and you cannot send messages until you unblock them.',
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
      final repo = ref.read(chatRepositoryProvider);
      if (currentlyBlockedByMe) {
        await repo.unblockUser(chatId: widget.chatId, userId: userId);
        messenger.showSnackBar(
          const SnackBar(content: Text('User unblocked.')),
        );
      } else {
        await repo.blockUser(chatId: widget.chatId, userId: userId);
        messenger.showSnackBar(
          const SnackBar(content: Text('User blocked.')),
        );
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Action failed: ${FirebaseErrorHandler.getMessage(e)}'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final candidateState = ref.watch(candidateControllerProvider);
    final candidateUid = candidateState.value?.uid.trim() ?? '';
    final firebaseUid = Firebase.apps.isNotEmpty
        ? (FirebaseAuth.instance.currentUser?.uid.trim() ?? '')
        : '';
    final currentUserId = candidateUid.isNotEmpty ? candidateUid : firebaseUid;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return StreamBuilder<ChatModel?>(
      stream: _chatStream,
      builder: (context, chatSnapshot) {
        final chat = chatSnapshot.data;
        final hasAnyBlock = chat?.hasAnyBlock ?? false;
        final isBlockedByMe =
            currentUserId.isNotEmpty && (chat?.isBlockedBy(currentUserId) ?? false);

        return Scaffold(
          backgroundColor: isDark ? Colors.black : Colors.white,
          appBar: _buildAppBar(
            context,
            currentUserId: currentUserId,
            isBlockedByMe: isBlockedByMe,
          ),
          body: SafeArea(
            child: Stack(
              children: [
                Column(
                  children: [
                    Expanded(
                      child: StreamBuilder<List<MessageModel>>(
                        stream: _messagesStream,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState == ConnectionState.waiting &&
                              !snapshot.hasData) {
                            return _buildLoadingState();
                          }

                          if (snapshot.hasError && !snapshot.hasData) {
                            return Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text('Unable to load messages.'),
                                  const SizedBox(height: 12),
                                  ElevatedButton(
                                    onPressed: () => setState(() {
                                      _messagesStream = ref
                                          .read(chatRepositoryProvider)
                                          .getMessages(widget.chatId);
                                    }),
                                    child: const Text('RETRY'),
                                  ),
                                ],
                              ),
                            );
                          }

                          final messages = snapshot.data ?? [];

                          if (messages.isNotEmpty) {
                            if (!_hasMarkedInitialRead) {
                              _hasMarkedInitialRead = true;
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (mounted) _markMessagesAsRead();
                              });
                            } else if (messages.length > _knownMessageCount) {
                              final latest = messages.first;
                              final isScrolledUp = _scrollController.hasClients &&
                                  _scrollController.offset > 100;
                              if (latest.senderId != currentUserId && isScrolledUp) {
                                WidgetsBinding.instance.addPostFrameCallback((_) {
                                  if (mounted &&
                                      !_hasNewMessageWhileScrolledUp.value) {
                                    _hasNewMessageWhileScrolledUp.value = true;
                                  }
                                });
                              } else if (latest.senderId != currentUserId &&
                                  !isScrolledUp) {
                                WidgetsBinding.instance.addPostFrameCallback((_) {
                                  if (mounted) _markMessagesAsRead();
                                });
                              }
                            }
                          }
                          _knownMessageCount = messages.length;

                          if (messages.isEmpty) {
                            return _buildEmptyState();
                          }

                          return _buildMessageList(messages, currentUserId);
                        },
                      ),
                    ),
                    if (hasAnyBlock)
                      _buildBlockedBanner(
                        context,
                        isDark: isDark,
                        isBlockedByMe: isBlockedByMe,
                        currentUserId: currentUserId,
                      )
                    else
                      _buildInputArea(),
                  ],
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: _showScrollToBottom,
                  builder: (context, show, _) {
                    return show ? _buildScrollToBottomButton() : const SizedBox.shrink();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBlockedBanner(
    BuildContext context, {
    required bool isDark,
    required bool isBlockedByMe,
    required String currentUserId,
  }) {
    final bg = isDark ? Colors.grey[900] : Colors.grey[100];
    final borderColor = isDark ? Colors.grey[800]! : Colors.grey[300]!;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: bg,
        border: Border(top: BorderSide(color: borderColor)),
      ),
      child: Row(
        children: [
          const Icon(Icons.block, color: Colors.red, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isBlockedByMe
                  ? 'You blocked this user. Unblock to send messages.'
                  : 'You have been blocked. Messaging is disabled.',
              style: TextStyle(
                fontSize: 13,
                color: isDark ? Colors.grey[300] : Colors.grey[800],
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (isBlockedByMe)
            TextButton(
              onPressed: () => _confirmBlockToggle(
                currentlyBlockedByMe: true,
                userId: currentUserId,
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
    );
  }

  PreferredSizeWidget _buildAppBar(
    BuildContext context, {
    required String currentUserId,
    required bool isBlockedByMe,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor = isDark ? Colors.black : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black;
    final borderColor = isDark ? Colors.grey[800]! : Colors.grey[300]!;

    return AppBar(
      elevation: 0,
      backgroundColor: backgroundColor,
      leading: IconButton(
        icon: Icon(Icons.arrow_back, color: textColor),
        onPressed: () => Navigator.pop(context),
      ),
      title: Row(
        children: [
          Hero(
            tag: 'company_logo_${widget.chatId}',
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: isDark ? Colors.grey[900] : Colors.white,
                borderRadius: BorderRadius.zero,
                border: Border.all(color: borderColor),
              ),
              child:
                  widget.companyLogoUrl != null &&
                      widget.companyLogoUrl!.isNotEmpty
                  ? Image.network(
                      widget.companyLogoUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.business_rounded,
                        color: Colors.black,
                        size: 20,
                      ),
                    )
                  : Icon(Icons.business_rounded, color: textColor, size: 20),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.recipientName.toUpperCase(),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${widget.jobTitle} • ${widget.companyName}'.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 10,
                    color: Colors.grey,
                    fontWeight: FontWeight.w500,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        if (currentUserId.isNotEmpty)
          PopupMenuButton<String>(
            icon: Icon(Icons.more_vert, color: textColor),
            onSelected: (value) {
              if (value == 'block_toggle') {
                _confirmBlockToggle(
                  currentlyBlockedByMe: isBlockedByMe,
                  userId: currentUserId,
                );
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem<String>(
                value: 'block_toggle',
                child: Row(
                  children: [
                    Icon(
                      isBlockedByMe ? Icons.check_circle_outline : Icons.block,
                      color: isBlockedByMe ? AppColors.primaryBrand : Colors.red,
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
    );
  }

  Widget _buildLoadingState() {
    return const Center(
      child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: Colors.black12),
            ),
            child: Icon(
              Icons.chat_bubble_outline,
              size: 40,
              color: Theme.of(context).brightness == Brightness.dark
                  ? Colors.white
                  : Colors.black,
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'START THE CONVERSATION',
            style: TextStyle(
              color: Theme.of(context).brightness == Brightness.dark
                  ? Colors.white
                  : Colors.black,
              fontSize: 14,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Send a message to begin chatting',
            style: TextStyle(color: Colors.grey, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageList(List<MessageModel> messages, String currentUserId) {
    final indexById = <String, int>{
      for (var i = 0; i < messages.length; i++) messages[i].id: i,
    };

    return ListView.builder(
      key: PageStorageKey('chat_messages_${widget.chatId}'),
      controller: _scrollController,
      reverse: true,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      itemCount: messages.length,
      findChildIndexCallback: (Key key) {
        if (key is ValueKey<String>) {
          return indexById[key.value];
        }
        return null;
      },
      itemBuilder: (context, index) {
        final message = messages[index];
        final isMe = currentUserId.isNotEmpty &&
            message.senderId.trim() == currentUserId;
        final showDateSeparator = _shouldShowDateSeparator(messages, index);

        return Column(
          key: ValueKey(message.id),
          children: [
            if (showDateSeparator) _buildDateSeparator(message.timestamp),
            _MessageBubble(
              message: message,
              isMe: isMe,
              showAvatar: !isMe,
              companyLogoUrl: widget.companyLogoUrl,
              onLongPress: (isMe && !message.isDeleted)
                  ? () => _showMessageOptions(context, message)
                  : null,
            ),
          ],
        );
      },
    );
  }

  bool _shouldShowDateSeparator(List<MessageModel> messages, int index) {
    if (index == messages.length - 1) return true;

    final currentMessage = messages[index];
    final nextMessage = messages[index + 1];

    final currentDate = DateTime(
      currentMessage.timestamp.year,
      currentMessage.timestamp.month,
      currentMessage.timestamp.day,
    );
    final nextDate = DateTime(
      nextMessage.timestamp.year,
      nextMessage.timestamp.month,
      nextMessage.timestamp.day,
    );

    return currentDate != nextDate;
  }

  Widget _buildDateSeparator(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final messageDate = DateTime(date.year, date.month, date.day);

    String dateText;
    if (messageDate == today) {
      dateText = 'TODAY';
    } else if (messageDate == yesterday) {
      dateText = 'YESTERDAY';
    } else {
      dateText = DateFormat('MMM dd, yyyy').format(date).toUpperCase();
    }

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 24),
      child: Row(
        children: [
          Expanded(child: Divider(color: Colors.grey[200])),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              dateText,
              style: const TextStyle(
                color: Colors.grey,
                fontSize: 10,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.0,
              ),
            ),
          ),
          Expanded(child: Divider(color: Colors.grey[200])),
        ],
      ),
    );
  }

  Widget _buildInputArea() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor = isDark ? Colors.black : Colors.white;
    final borderColor = isDark ? Colors.grey[800]! : Colors.grey[200]!;
    final inputFillColor = isDark ? Colors.grey[900] : Colors.white;
    final hintColor = isDark ? Colors.grey[400] : Colors.grey;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        color: backgroundColor,
        border: Border(top: BorderSide(color: borderColor)),
      ),
      child: SafeArea(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _messageController,
                focusNode: _focusNode,
                style: TextStyle(color: isDark ? Colors.white : Colors.black),
                decoration: InputDecoration(
                  hintText: 'Type a message...',
                  hintStyle: TextStyle(color: hintColor, fontSize: 14),
                  filled: true,
                  fillColor: inputFillColor,
                  contentPadding: const EdgeInsets.symmetric(
                    vertical: 12,
                    horizontal: 16,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(0),
                    borderSide: BorderSide(
                      color: isDark ? Colors.grey[700]! : Colors.grey[300]!,
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(0),
                    borderSide: BorderSide(
                      color: isDark ? Colors.grey[700]! : Colors.grey[300]!,
                    ),
                  ),
                  focusedBorder: const OutlineInputBorder(
                    borderRadius: BorderRadius.zero,
                    borderSide: BorderSide(
                      color: AppColors.primaryBrand,
                      width: 1,
                    ),
                  ),
                ),
                textCapitalization: TextCapitalization.sentences,
                onSubmitted: (_) => _sendMessage(),
              ),
            ),
            const SizedBox(width: 12),
            InkWell(
              onTap: _isSending ? null : _sendMessage,
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: _isSending ? Colors.grey : AppColors.primaryBrand,
                  borderRadius: BorderRadius.circular(50),
                ),
                child: _isSending
                    ? const Center(
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        ),
                      )
                    : const Icon(Icons.arrow_upward, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScrollToBottomButton() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor = isDark ? Colors.black : Colors.white;
    final borderColor = isDark ? Colors.grey[800]! : Colors.grey[300]!;

    return Positioned(
      bottom: 100,
      right: 20,
      child: InkWell(
        onTap: _scrollToBottom,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: backgroundColor,
            shape: BoxShape.rectangle,
            border: Border.all(color: borderColor),
          ),
          child: Icon(
            Icons.keyboard_arrow_down,
            color: Theme.of(context).brightness == Brightness.dark
                ? Colors.white
                : Colors.black,
            size: 24,
          ),
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final MessageModel message;
  final bool isMe;
  final bool showAvatar;
  final String? companyLogoUrl;
  final VoidCallback? onLongPress;

  const _MessageBubble({
    required this.message,
    required this.isMe,
    required this.showAvatar,
    this.companyLogoUrl,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        mainAxisAlignment: isMe
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!isMe && showAvatar) _buildAvatar(isDark),
          if (!isMe && showAvatar) const SizedBox(width: 8),
          Flexible(
            child: Column(
              crossAxisAlignment: isMe
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  onLongPress: onLongPress,
                  child: Container(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.of(context).size.width * 0.75,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: isMe
                          ? AppColors.primaryBrand
                          : (isDark ? Colors.grey[900] : Colors.grey[100]),
                      border: Border.all(
                        color: isMe
                            ? Colors.transparent
                            : (isDark ? Colors.grey[800]! : Colors.grey[200]!),
                      ),
                      borderRadius: BorderRadius.only(
                        topLeft: const Radius.circular(12),
                        topRight: const Radius.circular(12),
                        bottomLeft: isMe
                            ? const Radius.circular(12)
                            : const Radius.circular(0),
                        bottomRight: isMe
                            ? const Radius.circular(0)
                            : const Radius.circular(12),
                      ),
                    ),
                    child: message.isDeleted
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.block,
                                size: 14,
                                color: isMe
                                    ? Colors.white.withValues(alpha: 0.8)
                                    : Colors.grey,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  message.displayContentFor(isMe: isMe),
                                  style: TextStyle(
                                    color: isMe
                                        ? Colors.white.withValues(alpha: 0.85)
                                        : (isDark
                                              ? Colors.grey[400]
                                              : Colors.grey[700]),
                                    fontSize: 13.5,
                                    fontStyle: FontStyle.italic,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Text(
                            message.decryptedContent,
                            style: TextStyle(
                              color: isMe
                                  ? Colors.white
                                  : (isDark ? Colors.white : Colors.black),
                              fontSize: 14,
                              height: 1.4,
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _formatTime(message.timestamp),
                      style: const TextStyle(
                        color: Colors.grey,
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (isMe) ...[
                      const SizedBox(width: 4),
                      Icon(
                        Icons.done_all,
                        size: 14,
                        color: AppColors.primaryBrand.withOpacity(0.8),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          if (!isMe && !showAvatar) const SizedBox(width: 40),
        ],
      ),
    );
  }

  Widget _buildAvatar(bool isDark) {
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: isDark ? Colors.grey[800] : Colors.white,
        shape: BoxShape.circle,
        border: Border.all(
          color: isDark ? Colors.grey[700]! : Colors.grey[300]!,
        ),
      ),
      child: companyLogoUrl != null && companyLogoUrl!.isNotEmpty
          ? ClipOval(
              child: Image.network(
                companyLogoUrl!,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) =>
                    const Icon(Icons.person, color: Colors.black, size: 16),
              ),
            )
          : const Icon(Icons.person, color: Colors.black, size: 16),
    );
  }

  String _formatTime(DateTime time) {
    final now = DateTime.now();
    final difference = now.difference(time);

    if (difference.inMinutes < 1) {
      return 'Just now';
    } else if (difference.inHours < 1) {
      return '${difference.inMinutes}m ago';
    } else if (difference.inDays < 1) {
      final hour = time.hour > 12
          ? time.hour - 12
          : (time.hour == 0 ? 12 : time.hour);
      final period = time.hour >= 12 ? 'PM' : 'AM';
      final minute = time.minute.toString().padLeft(2, '0');
      return '$hour:$minute $period';
    } else {
      return DateFormat('MMM dd, h:mm a').format(time);
    }
  }
}

class _EditChatMessageDialog extends StatefulWidget {
  final String initialText;
  final Future<void> Function(String newText) onSave;

  const _EditChatMessageDialog({
    required this.initialText,
    required this.onSave,
  });

  @override
  State<_EditChatMessageDialog> createState() => _EditChatMessageDialogState();
}

class _EditChatMessageDialogState extends State<_EditChatMessageDialog> {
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
        maxLines: 3,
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
