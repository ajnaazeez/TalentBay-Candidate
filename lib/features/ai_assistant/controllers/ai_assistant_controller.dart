import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/ai_assistant_models.dart';
import '../services/ai_assistant_service.dart';

class AiAssistantState {
  final List<AiAssistantMessage> messages;
  final List<SupportTicketModel> tickets;
  final bool isLoadingHistory;
  final bool isSending;
  final bool isLoadingTickets;
  final bool isSubmittingTicket;
  final String? errorMessage;
  final bool initialized;

  const AiAssistantState({
    this.messages = const [],
    this.tickets = const [],
    this.isLoadingHistory = false,
    this.isSending = false,
    this.isLoadingTickets = false,
    this.isSubmittingTicket = false,
    this.errorMessage,
    this.initialized = false,
  });

  AiAssistantState copyWith({
    List<AiAssistantMessage>? messages,
    List<SupportTicketModel>? tickets,
    bool? isLoadingHistory,
    bool? isSending,
    bool? isLoadingTickets,
    bool? isSubmittingTicket,
    String? errorMessage,
    bool clearError = false,
    bool? initialized,
  }) {
    return AiAssistantState(
      messages: messages ?? this.messages,
      tickets: tickets ?? this.tickets,
      isLoadingHistory: isLoadingHistory ?? this.isLoadingHistory,
      isSending: isSending ?? this.isSending,
      isLoadingTickets: isLoadingTickets ?? this.isLoadingTickets,
      isSubmittingTicket: isSubmittingTicket ?? this.isSubmittingTicket,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      initialized: initialized ?? this.initialized,
    );
  }
}

final aiAssistantControllerProvider =
    NotifierProvider<AiAssistantController, AiAssistantState>(
  AiAssistantController.new,
);

class AiAssistantController extends Notifier<AiAssistantState> {
  AiAssistantService get _service => ref.read(aiAssistantServiceProvider);

  @override
  AiAssistantState build() {
    return AiAssistantState(
      messages: [AiAssistantMessage.welcome()],
    );
  }

  Future<void> initialize() async {
    if (state.initialized || state.isLoadingHistory) return;
    await loadHistory();
  }

  Future<void> loadHistory() async {
    state = state.copyWith(isLoadingHistory: true, clearError: true);
    try {
      final history = await _service.fetchHistory();
      final messages = history.isEmpty
          ? <AiAssistantMessage>[AiAssistantMessage.welcome()]
          : <AiAssistantMessage>[AiAssistantMessage.welcome(), ...history];
      state = state.copyWith(
        messages: messages,
        isLoadingHistory: false,
        initialized: true,
      );
    } on FirebaseFunctionsException catch (e) {
      state = state.copyWith(
        isLoadingHistory: false,
        initialized: true,
        errorMessage: e.message ?? 'Could not load previous chat history.',
      );
    } catch (_) {
      state = state.copyWith(
        isLoadingHistory: false,
        initialized: true,
        errorMessage: 'Could not load previous chat history.',
      );
    }
  }

  Future<void> sendMessage(
    String rawText, {
    String? quickActionId,
  }) async {
    final text = rawText.trim();
    if (text.isEmpty || state.isSending) return;

    final optimisticId = 'local_${DateTime.now().microsecondsSinceEpoch}';
    final optimisticUserMessage = AiAssistantMessage(
      messageId: optimisticId,
      sender: 'user',
      text: text,
      createdAt: DateTime.now(),
    );

    state = state.copyWith(
      messages: [...state.messages, optimisticUserMessage],
      isSending: true,
      clearError: true,
    );

    try {
      final result = await _service.sendMessage(
        message: text,
        quickActionId: quickActionId,
      );

      final updated = state.messages
          .map((m) => m.messageId == optimisticId ? result.userMessage : m)
          .toList()
        ..add(result.assistantMessage);

      state = state.copyWith(
        messages: updated,
        isSending: false,
      );
    } on FirebaseFunctionsException catch (e) {
      final friendly = e.code == 'unauthenticated'
          ? 'Please sign in again to continue using TalentBay AI Assistant.'
          : (e.message ?? 'Failed to get response. Please try again.');
      state = state.copyWith(
        isSending: false,
        errorMessage: friendly,
      );
    } catch (_) {
      state = state.copyWith(
        isSending: false,
        errorMessage: 'Network error. Please check your connection and try again.',
      );
    }
  }

  Future<void> clearChat() async {
    state = state.copyWith(isLoadingHistory: true, clearError: true);
    try {
      await _service.clearHistory();
      state = state.copyWith(
        messages: [AiAssistantMessage.welcome()],
        isLoadingHistory: false,
        initialized: true,
      );
    } catch (_) {
      state = state.copyWith(
        isLoadingHistory: false,
        errorMessage: 'Unable to clear chat history right now.',
      );
    }
  }

  void markResolutionChoice(String messageId, String choice) {
    final updated = state.messages
        .map(
          (m) => m.messageId == messageId
              ? m.copyWith(resolutionChoice: choice)
              : m,
        )
        .toList();
    state = state.copyWith(messages: updated);
  }

  String buildRecentConversationSummary() {
    final recent = state.messages
        .where((m) => m.messageId != 'welcome_local')
        .toList();
    final tail = recent.length > 6 ? recent.sublist(recent.length - 6) : recent;
    return tail
        .map((m) => '${m.isUser ? "Candidate" : "Assistant"}: ${m.text}')
        .join('\n');
  }

  Future<SupportTicketModel?> createSupportTicket({
    required String category,
    String? subject,
    required String description,
  }) async {
    if (state.isSubmittingTicket) return null;
    state = state.copyWith(isSubmittingTicket: true, clearError: true);
    try {
      final ticket = await _service.createSupportTicket(
        category: category,
        subject: subject,
        description: description,
        conversationSummary: buildRecentConversationSummary(),
      );

      final confirmationMessage = AiAssistantMessage(
        messageId: 'ticket_confirm_${DateTime.now().microsecondsSinceEpoch}',
        sender: 'assistant',
        text:
            'Support ticket ${ticket.ticketRef} has been created under "${ticket.categoryLabel}". You can track its status and replies anytime under My Support Tickets.',
        intent: 'technical_support',
        createdAt: DateTime.now(),
        actions: const [
          AssistantActionLink(
            type: 'my_tickets',
            label: 'View My Support Tickets',
          ),
        ],
      );

      state = state.copyWith(
        isSubmittingTicket: false,
        tickets: [ticket, ...state.tickets],
        messages: [...state.messages, confirmationMessage],
      );
      return ticket;
    } on FirebaseFunctionsException catch (e) {
      state = state.copyWith(
        isSubmittingTicket: false,
        errorMessage: e.message ?? 'Could not submit support ticket.',
      );
      return null;
    } catch (_) {
      state = state.copyWith(
        isSubmittingTicket: false,
        errorMessage: 'Could not submit support ticket. Please try again.',
      );
      return null;
    }
  }

  Future<void> loadMySupportTickets() async {
    state = state.copyWith(isLoadingTickets: true, clearError: true);
    try {
      final list = await _service.fetchMySupportTickets();
      state = state.copyWith(tickets: list, isLoadingTickets: false);
    } on FirebaseFunctionsException catch (e) {
      state = state.copyWith(
        isLoadingTickets: false,
        errorMessage: e.message ?? 'Unable to load support tickets.',
      );
    } catch (_) {
      state = state.copyWith(
        isLoadingTickets: false,
        errorMessage: 'Unable to load support tickets.',
      );
    }
  }
}
