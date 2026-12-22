import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/app_colors.dart';
import '../../payment/views/subscription_prompt_dialog.dart';
import '../controllers/ai_assistant_controller.dart';
import '../models/ai_assistant_models.dart';
import '../services/tara_voice_service.dart';

class AiAssistantScreen extends ConsumerStatefulWidget {
  final VoidCallback? onOpenActivityTab;

  const AiAssistantScreen({super.key, this.onOpenActivityTab});

  @override
  ConsumerState<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends ConsumerState<AiAssistantScreen> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  bool _welcomeSpokenForOpen = false;

  @override
  void initState() {
    super.initState();
    TaraVoiceService.ensureInitialized();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || _welcomeSpokenForOpen) return;
      _welcomeSpokenForOpen = true;
      ref.read(aiAssistantControllerProvider.notifier).initialize();
      await TaraVoiceService.isVoiceEnabled();
      await TaraVoiceService.triggerWelcomeOnScreenOpen();
    });
  }

  @override
  void dispose() {
    TaraVoiceService.stop();
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendText(String text, {String? quickActionId}) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    _inputController.clear();
    _scrollToBottom();
    await ref
        .read(aiAssistantControllerProvider.notifier)
        .sendMessage(trimmed, quickActionId: quickActionId);
    _scrollToBottom();
  }

  void _handleActionLink(AssistantActionLink action) {
    switch (action.type) {
      case 'job_details':
        final jobId = action.jobId ?? '';
        if (jobId.isNotEmpty) {
          context.push('/job/$jobId');
        }
        break;
      case 'subscription':
        SubscriptionPromptDialog.show(context);
        break;
      case 'activity_tab':
        if (widget.onOpenActivityTab != null) {
          widget.onOpenActivityTab!();
        }
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop('open_activity');
        } else {
          context.go('/home');
        }
        break;
      case 'create_ticket':
        _openCreateTicketSheet();
        break;
      case 'my_tickets':
        _openMyTicketsSheet();
        break;
      case 'route':
      default:
        final route = action.route ?? '';
        if (route.isNotEmpty) {
          if (route == '/home') {
            context.go('/home');
          } else {
            context.push(route);
          }
        }
        break;
    }
  }

  Future<void> _openCreateTicketSheet({String? initialCategory}) async {
    final selected = await showModalBottomSheet<SupportTicketModel>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CreateSupportTicketSheet(
        initialCategory: initialCategory,
      ),
    );
    if (selected != null && mounted) {
      _scrollToBottom();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Support Ticket ${selected.ticketRef} created.'),
          backgroundColor: AppColors.primaryBrand,
        ),
      );
    }
  }

  Future<void> _openMyTicketsSheet() async {
    ref.read(aiAssistantControllerProvider.notifier).loadMySupportTickets();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _MySupportTicketsSheet(
        onNewTicket: () {
          Navigator.of(context).pop();
          _openCreateTicketSheet();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(aiAssistantControllerProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppColors.backgroundDark : AppColors.backgroundLight;
    final surfaceColor = isDark ? AppColors.surfaceDark : AppColors.surfaceLight;
    final textColor = isDark ? AppColors.textMainDark : AppColors.textMainLight;
    final subTextColor =
        isDark ? AppColors.textSubDark : AppColors.textSubLight;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;

    return Scaffold(
      backgroundColor: bgColor,
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        backgroundColor: surfaceColor,
        foregroundColor: textColor,
        elevation: 0,
        titleSpacing: 0,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: borderColor),
        ),
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: AppColors.primaryBrand.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppColors.primaryBrand.withValues(alpha: 0.45),
                ),
              ),
              child: const Icon(
                Icons.auto_awesome,
                size: 18,
                color: AppColors.primaryBrand,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Tara',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: textColor,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    'Your TalentBay Assistant',
                    style: TextStyle(
                      fontSize: 11,
                      color: subTextColor,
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
          ValueListenableBuilder<String?>(
            valueListenable: TaraVoiceService.speakingMessageIdNotifier,
            builder: (_, speakingId, _) {
              if (speakingId == null) return const SizedBox.shrink();
              return IconButton(
                tooltip: 'Stop Tara speaking',
                onPressed: () => TaraVoiceService.stop(),
                icon: const Icon(
                  Icons.stop_circle_outlined,
                  color: AppColors.error,
                ),
              );
            },
          ),
          ValueListenableBuilder<bool>(
            valueListenable: TaraVoiceService.voiceEnabledNotifier,
            builder: (_, voiceEnabled, _) {
              return IconButton(
                tooltip: voiceEnabled
                    ? 'Voice On (Tap to disable)'
                    : 'Voice Off (Tap to enable)',
                onPressed: () => TaraVoiceService.setVoiceEnabled(!voiceEnabled),
                icon: Icon(
                  voiceEnabled
                      ? Icons.volume_up_outlined
                      : Icons.volume_off_outlined,
                  color: voiceEnabled ? AppColors.primaryBrand : subTextColor,
                ),
              );
            },
          ),
          IconButton(
            tooltip: 'My Support Tickets',
            onPressed: _openMyTicketsSheet,
            icon: const Icon(Icons.confirmation_number_outlined),
          ),
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'replay_welcome') {
                TaraVoiceService.speakWelcome();
              } else if (value == 'clear') {
                ref.read(aiAssistantControllerProvider.notifier).clearChat();
              } else if (value == 'ticket') {
                _openCreateTicketSheet();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'replay_welcome',
                enabled: TaraVoiceService.voiceEnabledNotifier.value,
                child: const Row(
                  children: [
                    Icon(Icons.auto_awesome, size: 18),
                    SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Replay Welcome Message',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'ticket',
                child: Row(
                  children: [
                    Icon(Icons.report_problem_outlined, size: 18),
                    SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Report an Issue',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'clear',
                child: Row(
                  children: [
                    Icon(Icons.delete_outline, size: 18),
                    SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Clear Chat History',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          if (state.isLoadingHistory)
            const LinearProgressIndicator(
              minHeight: 2,
              color: AppColors.primaryBrand,
            ),
          if (state.errorMessage != null && state.errorMessage!.isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              color: AppColors.error.withValues(alpha: 0.12),
              child: Row(
                children: [
                  const Icon(Icons.error_outline, color: AppColors.error, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      state.errorMessage!,
                      style: const TextStyle(color: AppColors.error, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
              itemCount: state.messages.length + (state.isSending ? 1 : 0),
              itemBuilder: (context, index) {
                if (state.isSending && index == state.messages.length) {
                  return _TypingIndicatorBubble(
                    isDark: isDark,
                    surfaceColor: surfaceColor,
                    borderColor: borderColor,
                    subTextColor: subTextColor,
                  );
                }

                final msg = state.messages[index];
                return _MessageBubble(
                  message: msg,
                  isDark: isDark,
                  onTapJob: (jobId) {
                    if (jobId.isNotEmpty) {
                      context.push('/job/$jobId');
                    }
                  },
                  onTapAction: _handleActionLink,
                  onResolutionChoice: (solved) {
                    ref
                        .read(aiAssistantControllerProvider.notifier)
                        .markResolutionChoice(
                          msg.messageId,
                          solved ? 'solved' : 'ticket_requested',
                        );
                    if (!solved) {
                      _openCreateTicketSheet(
                        initialCategory: msg.suggestedTicketCategory,
                      );
                    }
                  },
                );
              },
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: surfaceColor,
              border: Border(top: BorderSide(color: borderColor)),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: 46,
                    child: ListView.separated(
                      key: const Key('ai_assistant_quick_actions_list'),
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      itemCount: kAssistantQuickActions.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, idx) {
                        final qa = kAssistantQuickActions[idx];
                        return ActionChip(
                          avatar: Icon(
                            qa.icon,
                            size: 15,
                            color: AppColors.primaryBrand,
                          ),
                          label: Text(
                            qa.label,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: textColor,
                            ),
                          ),
                          backgroundColor: bgColor,
                          side: BorderSide(color: borderColor),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          onPressed: state.isSending
                              ? null
                              : () {
                                  if (qa.id == 'report_issue') {
                                    _openCreateTicketSheet();
                                  } else {
                                    _sendText(qa.prompt, quickActionId: qa.id);
                                  }
                                },
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _inputController,
                            textInputAction: TextInputAction.send,
                            minLines: 1,
                            maxLines: 4,
                            style: TextStyle(color: textColor, fontSize: 14),
                            decoration: InputDecoration(
                              hintText: 'Ask about jobs, applications, CV, plans...',
                              hintStyle: TextStyle(
                                color: subTextColor,
                                fontSize: 13.5,
                              ),
                              filled: true,
                              fillColor: bgColor,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(color: borderColor),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(color: borderColor),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(
                                  color: AppColors.primaryBrand,
                                  width: 1.5,
                                ),
                              ),
                            ),
                            onSubmitted: state.isSending
                                ? null
                                : (val) => _sendText(val),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          height: 44,
                          width: 44,
                          child: IconButton.filled(
                            onPressed: state.isSending
                                ? null
                                : () => _sendText(_inputController.text),
                            style: IconButton.styleFrom(
                              backgroundColor: AppColors.primaryBrand,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            icon: const Icon(Icons.send_rounded, size: 20),
                            tooltip: 'Send message',
                          ),
                        ),
                      ],
                    ),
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

class _TypingIndicatorBubble extends StatelessWidget {
  final bool isDark;
  final Color surfaceColor;
  final Color borderColor;
  final Color subTextColor;

  const _TypingIndicatorBubble({
    required this.isDark,
    required this.surfaceColor,
    required this.borderColor,
    required this.subTextColor,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.primaryBrand,
              ),
            ),
            const SizedBox(width: 10),
            Text(
              'TalentBay AI is thinking...',
              style: TextStyle(fontSize: 12.5, color: subTextColor),
            ),
          ],
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final AiAssistantMessage message;
  final bool isDark;
  final ValueChanged<String> onTapJob;
  final ValueChanged<AssistantActionLink> onTapAction;
  final ValueChanged<bool> onResolutionChoice;

  const _MessageBubble({
    required this.message,
    required this.isDark,
    required this.onTapJob,
    required this.onTapAction,
    required this.onResolutionChoice,
  });

  @override
  Widget build(BuildContext context) {
    final isUser = message.isUser;
    final maxBubbleWidth = MediaQuery.of(context).size.width * 0.84;
    final assistantBg = isDark ? AppColors.cardDark : AppColors.surfaceLight;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final textColor =
        isUser ? Colors.white : (isDark ? AppColors.textMainDark : AppColors.textMainLight);
    final subColor = isUser
        ? Colors.white.withValues(alpha: 0.8)
        : (isDark ? AppColors.textSubDark : AppColors.textSubLight);
    final timeStr = DateFormat('hh:mm a').format(message.createdAt.toLocal());

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxBubbleWidth),
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isUser ? AppColors.primaryBrand : assistantBg,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(14),
              topRight: const Radius.circular(14),
              bottomLeft: Radius.circular(isUser ? 14 : 4),
              bottomRight: Radius.circular(isUser ? 4 : 14),
            ),
            border: isUser ? null : Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isUser)
                SelectableText(
                  message.text,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 13.5,
                    height: 1.4,
                  ),
                )
              else
                _MarkdownMessageText(
                  text: message.text,
                  baseStyle: TextStyle(
                    color: textColor,
                    fontSize: 13.5,
                    height: 1.4,
                  ),
                ),
              if (message.jobs.isNotEmpty) ...[
                const SizedBox(height: 10),
                ...message.jobs.map(
                  (job) => _EmbeddedJobCard(
                    job: job,
                    isDark: isDark,
                    onTap: () => onTapJob(job.jobId),
                  ),
                ),
              ],
              if (message.applications.isNotEmpty) ...[
                const SizedBox(height: 10),
                ...message.applications.map(
                  (app) => _EmbeddedApplicationCard(
                    app: app,
                    isDark: isDark,
                    onTap: () => onTapJob(app.jobId),
                  ),
                ),
              ],
              if (message.actions.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: message.actions
                      .map(
                        (act) => OutlinedButton(
                          onPressed: () => onTapAction(act),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.primaryBrand,
                            side: const BorderSide(color: AppColors.primaryBrand),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            visualDensity: VisualDensity.compact,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: Text(
                            act.label,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
              if (message.suggestResolutionCheck) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: (isDark ? Colors.black : Colors.grey.shade100)
                        .withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: borderColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        message.resolutionChoice == 'solved'
                            ? 'Glad that helped! Let me know if you need anything else.'
                            : message.resolutionChoice == 'ticket_requested'
                                ? 'You can track or submit another ticket anytime.'
                                : 'Did this resolve your issue?',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: textColor,
                        ),
                      ),
                      if (message.resolutionChoice == null) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            ElevatedButton(
                              onPressed: () => onResolutionChoice(true),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primaryBrand,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                              child: const Text(
                                'Yes, Solved',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                            OutlinedButton(
                              onPressed: () => onResolutionChoice(false),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.warning,
                                side: const BorderSide(color: AppColors.warning),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                              child: const Text(
                                'Talk to a Real Agent',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (!isUser)
                    ValueListenableBuilder<bool>(
                      valueListenable: TaraVoiceService.voiceEnabledNotifier,
                      builder: (_, voiceEnabled, _) {
                        return ValueListenableBuilder<String?>(
                          valueListenable:
                              TaraVoiceService.speakingMessageIdNotifier,
                          builder: (_, speakingId, _) {
                            final isThisPlaying =
                                speakingId == message.messageId;
                            return InkWell(
                              key: ValueKey(
                                  'tara_msg_voice_${message.messageId}'),
                              onTap: !voiceEnabled
                                  ? null
                                  : () {
                                      if (isThisPlaying) {
                                        TaraVoiceService.stop();
                                      } else {
                                        TaraVoiceService.speakMessage(
                                          messageId: message.messageId,
                                          text: message.text,
                                        );
                                      }
                                    },
                              borderRadius: BorderRadius.circular(6),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 2,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      isThisPlaying
                                          ? Icons.stop_circle_outlined
                                          : Icons.volume_up_outlined,
                                      size: 14,
                                      color: !voiceEnabled
                                          ? subColor.withValues(alpha: 0.45)
                                          : isThisPlaying
                                              ? AppColors.error
                                              : AppColors.primaryBrand,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      isThisPlaying ? 'Stop' : 'Listen',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: !voiceEnabled
                                            ? subColor.withValues(alpha: 0.45)
                                            : isThisPlaying
                                                ? AppColors.error
                                                : AppColors.primaryBrand,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        );
                      },
                    )
                  else
                    const SizedBox.shrink(),
                  Text(
                    timeStr,
                    style: TextStyle(fontSize: 10, color: subColor),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmbeddedJobCard extends StatelessWidget {
  final AssistantJobResult job;
  final bool isDark;
  final VoidCallback onTap;

  const _EmbeddedJobCard({
    required this.job,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = isDark ? AppColors.surfaceDark : Colors.grey.shade50;
    final border = isDark ? AppColors.borderDark : AppColors.borderLight;
    final text = isDark ? AppColors.textMainDark : AppColors.textMainLight;
    final sub = isDark ? AppColors.textSubDark : AppColors.textSubLight;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            job.title,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13.5,
              color: text,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${job.companyName} • ${job.location}',
            style: TextStyle(fontSize: 12, color: sub),
          ),
          const SizedBox(height: 4),
          Text(
            '${job.employmentType} • ${job.workMode} • ${job.salarySummary}',
            style: const TextStyle(
              fontSize: 11.5,
              color: AppColors.primaryBrand,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (job.matchReasons.isNotEmpty) ...[
            const SizedBox(height: 5),
            ...job.matchReasons.map(
              (r) => Text(
                '• $r',
                style: TextStyle(fontSize: 11.5, color: sub),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: onTap,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              icon: const Icon(Icons.open_in_new, size: 14),
              label: const Text('View Job Details', style: TextStyle(fontSize: 12)),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmbeddedApplicationCard extends StatelessWidget {
  final AssistantApplicationResult app;
  final bool isDark;
  final VoidCallback onTap;

  const _EmbeddedApplicationCard({
    required this.app,
    required this.isDark,
    required this.onTap,
  });

  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'hired':
        return AppColors.statusAccept;
      case 'shortlisted':
      case 'interviewing':
        return AppColors.primaryBrand;
      case 'rejected':
      case 'withdrawn':
        return AppColors.error;
      default:
        return AppColors.info;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bg = isDark ? AppColors.surfaceDark : Colors.grey.shade50;
    final border = isDark ? AppColors.borderDark : AppColors.borderLight;
    final text = isDark ? AppColors.textMainDark : AppColors.textMainLight;
    final sub = isDark ? AppColors.textSubDark : AppColors.textSubLight;
    final badgeColor = _statusColor(app.status);

    return InkWell(
      onTap: app.jobId.isNotEmpty ? onTap : null,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: border),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    app.jobTitle,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: text,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    app.appliedAt != null
                        ? '${app.companyName} • Applied ${DateFormat('dd MMM yyyy').format(app.appliedAt!.toLocal())}'
                        : app.companyName,
                    style: TextStyle(fontSize: 11.5, color: sub),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: badgeColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: badgeColor.withValues(alpha: 0.5)),
              ),
              child: Text(
                app.status.toUpperCase(),
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: badgeColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CreateSupportTicketSheet extends ConsumerStatefulWidget {
  final String? initialCategory;

  const _CreateSupportTicketSheet({this.initialCategory});

  @override
  ConsumerState<_CreateSupportTicketSheet> createState() =>
      _CreateSupportTicketSheetState();
}

class _CreateSupportTicketSheetState
    extends ConsumerState<_CreateSupportTicketSheet> {
  final _formKey = GlobalKey<FormState>();
  final _descriptionController = TextEditingController();
  String? _selectedCategory;
  String? _submitError;

  @override
  void initState() {
    super.initState();
    _selectedCategory = resolveIssueCategoryKey(widget.initialCategory);
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(aiAssistantControllerProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? AppColors.surfaceDark : AppColors.surfaceLight;
    final text = isDark ? AppColors.textMainDark : AppColors.textMainLight;
    final sub = isDark ? AppColors.textSubDark : AppColors.textSubLight;
    final border = isDark ? AppColors.borderDark : AppColors.borderLight;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      padding: EdgeInsets.fromLTRB(16, 16, 16, bottomInset + 20),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
        border: Border.all(color: border),
      ),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.support_agent, color: AppColors.primaryBrand),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Report an Issue',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: text,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: state.isSubmittingTicket
                        ? null
                        : () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Text(
                'Submit your issue directly to TalentBay Support. You can track status and replies under My Support Tickets.',
                style: TextStyle(fontSize: 12, color: sub),
              ),
              const SizedBox(height: 12),
              if (_submitError != null && _submitError!.isNotEmpty) ...[
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: AppColors.error.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    _submitError!,
                    style: const TextStyle(color: AppColors.error, fontSize: 12),
                  ),
                ),
              ],
              DropdownButtonFormField<String>(
                initialValue: _selectedCategory,
                isExpanded: true,
                hint: const Text('Select Issue Type'),
                decoration: const InputDecoration(
                  labelText: 'Issue Type *',
                ),
                items: kSupportTicketCategories.entries
                    .map(
                      (e) => DropdownMenuItem<String>(
                        value: e.key,
                        child: Text(
                          e.value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                validator: (val) => (val == null || val.trim().isEmpty)
                    ? 'Please select an issue type'
                    : null,
                onChanged: state.isSubmittingTicket
                    ? null
                    : (val) => setState(() => _selectedCategory = val),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _descriptionController,
                enabled: !state.isSubmittingTicket,
                minLines: 4,
                maxLines: 6,
                maxLength: 2000,
                decoration: const InputDecoration(
                  labelText: 'Issue Description *',
                  hintText:
                      'Explain the problem clearly (what happened, screen name, or error message)',
                  alignLabelWithHint: true,
                ),
                validator: (val) {
                  final trimmed = val?.trim() ?? '';
                  if (trimmed.isEmpty) {
                    return 'Please enter an issue description';
                  }
                  if (trimmed.length < 5) {
                    return 'Please provide at least 5 characters';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: state.isSubmittingTicket
                      ? null
                      : () async {
                          setState(() => _submitError = null);
                          if (!_formKey.currentState!.validate()) return;
                          final selectedKey = _selectedCategory ?? '';
                          final ticket = await ref
                              .read(aiAssistantControllerProvider.notifier)
                              .createSupportTicket(
                                category: selectedKey,
                                description: _descriptionController.text.trim(),
                              );
                          if (ticket != null && context.mounted) {
                            Navigator.of(context).pop(ticket);
                          } else if (mounted) {
                            setState(() {
                              _submitError = ref
                                      .read(aiAssistantControllerProvider)
                                      .errorMessage ??
                                  'Unable to submit support ticket. Please try again.';
                            });
                          }
                        },
                  child: state.isSubmittingTicket
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Submit Support Ticket'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MySupportTicketsSheet extends ConsumerWidget {
  final VoidCallback onNewTicket;

  const _MySupportTicketsSheet({required this.onNewTicket});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(aiAssistantControllerProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? AppColors.surfaceDark : AppColors.surfaceLight;
    final text = isDark ? AppColors.textMainDark : AppColors.textMainLight;
    final sub = isDark ? AppColors.textSubDark : AppColors.textSubLight;
    final border = isDark ? AppColors.borderDark : AppColors.borderLight;

    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.92,
      expand: false,
      builder: (_, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
            border: Border.all(color: border),
          ),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.confirmation_number_outlined,
                    color: AppColors.primaryBrand,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'My Support Tickets',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: text,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh Tickets',
                    onPressed: state.isLoadingTickets
                        ? null
                        : () => ref
                            .read(aiAssistantControllerProvider.notifier)
                            .loadMySupportTickets(),
                    icon: const Icon(Icons.refresh, size: 20),
                  ),
                  TextButton(
                    onPressed: onNewTicket,
                    child: const Text('+ New Ticket'),
                  ),
                ],
              ),
              const Divider(),
              if (state.isLoadingTickets)
                const Expanded(
                  child: Center(
                    child: CircularProgressIndicator(color: AppColors.primaryBrand),
                  ),
                )
              else if (state.tickets.isEmpty)
                Expanded(
                  child: Center(
                    child: Text(
                      'No support tickets yet.\nIf an issue persists, tap "+ New Ticket".',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: sub, fontSize: 13),
                    ),
                  ),
                )
              else
                Expanded(
                  child: ListView.separated(
                    controller: scrollController,
                    itemCount: state.tickets.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, idx) {
                      final t = state.tickets[idx];
                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${t.ticketRef} • ${t.categoryLabel}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.primaryBrand,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.primaryBrand
                                        .withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    t.status.toUpperCase(),
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.primaryBrand,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              DateFormat('dd MMM yyyy, hh:mm a')
                                  .format(t.createdAt.toLocal()),
                              style: TextStyle(fontSize: 11, color: sub),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              t.description.isNotEmpty
                                  ? t.description
                                  : t.subject,
                              style: TextStyle(fontSize: 12.5, color: text),
                            ),
                            if (t.replies.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              ...t.replies.map(
                                (r) => Container(
                                  width: double.infinity,
                                  margin: const EdgeInsets.only(top: 4),
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: AppColors.primaryBrand
                                        .withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        r.senderName,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: text,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        r.message,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: text,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _MarkdownMessageText extends StatelessWidget {
  const _MarkdownMessageText({
    required this.text,
    required this.baseStyle,
  });

  final String text;
  final TextStyle baseStyle;

  static final RegExp _inlineRx = RegExp(
    r'(\*\*[^*]+\*\*|__[^_]+__|`[^`]+`|\*[^*\n]+\*)',
  );
  static final RegExp _headingRx = RegExp(r'^(#{1,3})\s+(.+)$');
  static final RegExp _bulletRx = RegExp(r'^([-*•])\s+(.+)$');
  static final RegExp _numberedRx = RegExp(r'^(\d+\.)\s+(.+)$');

  List<InlineSpan> _parseInline(String line, TextStyle lineStyle) {
    final spans = <InlineSpan>[];
    var lastIndex = 0;
    for (final match in _inlineRx.allMatches(line)) {
      if (match.start > lastIndex) {
        spans.add(TextSpan(
          text: line.substring(lastIndex, match.start),
          style: lineStyle,
        ));
      }
      final token = match.group(0)!;
      if ((token.startsWith('**') && token.endsWith('**')) ||
          (token.startsWith('__') && token.endsWith('__'))) {
        spans.add(TextSpan(
          text: token.substring(2, token.length - 2),
          style: lineStyle.copyWith(fontWeight: FontWeight.w700),
        ));
      } else if (token.startsWith('`') && token.endsWith('`')) {
        spans.add(TextSpan(
          text: token.substring(1, token.length - 1),
          style: lineStyle.copyWith(
            fontFamily: 'monospace',
            fontSize: (lineStyle.fontSize ?? 13.5) - 1,
          ),
        ));
      } else if (token.startsWith('*') && token.endsWith('*')) {
        spans.add(TextSpan(
          text: token.substring(1, token.length - 1),
          style: lineStyle.copyWith(fontStyle: FontStyle.italic),
        ));
      } else {
        spans.add(TextSpan(text: token, style: lineStyle));
      }
      lastIndex = match.end;
    }
    if (lastIndex < line.length) {
      spans.add(TextSpan(
        text: line.substring(lastIndex),
        style: lineStyle,
      ));
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    final spans = <InlineSpan>[];

    for (var i = 0; i < lines.length; i++) {
      final trimmed = lines[i].trim();
      if (i > 0) {
        spans.add(const TextSpan(text: '\n'));
      }
      if (trimmed.isEmpty) {
        continue;
      }

      final heading = _headingRx.firstMatch(trimmed);
      if (heading != null) {
        final level = heading.group(1)!.length;
        final headingStyle = baseStyle.copyWith(
          fontWeight: FontWeight.w700,
          fontSize: (baseStyle.fontSize ?? 13.5) + (level == 1 ? 1.5 : 0.5),
        );
        spans.addAll(_parseInline(heading.group(2)!, headingStyle));
        continue;
      }

      final bullet = _bulletRx.firstMatch(trimmed);
      if (bullet != null) {
        spans.add(TextSpan(
          text: '• ',
          style: baseStyle.copyWith(fontWeight: FontWeight.w700),
        ));
        spans.addAll(_parseInline(bullet.group(2)!, baseStyle));
        continue;
      }

      final numbered = _numberedRx.firstMatch(trimmed);
      if (numbered != null) {
        spans.add(TextSpan(
          text: '${numbered.group(1)} ',
          style: baseStyle.copyWith(fontWeight: FontWeight.w700),
        ));
        spans.addAll(_parseInline(numbered.group(2)!, baseStyle));
        continue;
      }

      spans.addAll(_parseInline(trimmed, baseStyle));
    }

    return SelectableText.rich(
      TextSpan(style: baseStyle, children: spans),
    );
  }
}
