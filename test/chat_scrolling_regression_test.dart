import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talentbay_candidate/core/utils/encryption_helper.dart';
import 'package:talentbay_candidate/features/auth/models/candidate_model.dart';
import 'package:talentbay_candidate/features/candidate/controllers/candidate_controller.dart';
import 'package:talentbay_candidate/features/chat/models/chat_model.dart';
import 'package:talentbay_candidate/features/chat/repositories/chat_repository.dart';
import 'package:talentbay_candidate/features/chat/views/chat_screen.dart';
import 'package:talentbay_candidate/features/mentorship/controllers/mentorship_controller.dart';
import 'package:talentbay_candidate/features/mentorship/models/mentorship_models.dart';
import 'package:talentbay_candidate/features/mentorship/repositories/mentorship_repository.dart';
import 'package:talentbay_candidate/features/mentorship/views/mentorship_chat_screen.dart';

class _FakeCandidateController extends CandidateController {
  final CandidateModel _candidate;
  _FakeCandidateController(this._candidate);

  @override
  Stream<CandidateModel?> build() => Stream.value(_candidate);
}

class _StreamingChatRepository implements ChatRepository {
  final List<MessageModel> _messages;
  final StreamController<List<MessageModel>> _ctrl =
      StreamController<List<MessageModel>>.broadcast();
  int getMessagesCallCount = 0;

  _StreamingChatRepository(List<MessageModel> initial)
      : _messages = List<MessageModel>.from(initial);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Stream<ChatModel?> watchChat(String chatId) => Stream.value(null);

  @override
  Stream<List<MessageModel>> getMessages(String chatId) async* {
    getMessagesCallCount++;
    // Newest first (matches ChatRepository.getMessages)
    final sorted = List<MessageModel>.from(_messages)
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    yield sorted;
    yield* _ctrl.stream;
  }

  @override
  Future<void> markAsRead(String chatId, String userId) async {}

  void emitIncoming(MessageModel message) {
    _messages.add(message);
    final sorted = List<MessageModel>.from(_messages)
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    _ctrl.add(sorted);
  }
}

class _StreamingMentorshipRepository implements MentorshipRepositoryBase {
  final MentorChatThreadModel thread;
  final List<MentorChatMessageModel> _messages;
  final StreamController<List<MentorChatMessageModel>> _ctrl =
      StreamController<List<MentorChatMessageModel>>.broadcast();
  int watchMessagesCallCount = 0;

  _StreamingMentorshipRepository({
    required this.thread,
    required List<MentorChatMessageModel> initialMessages,
  }) : _messages = List<MentorChatMessageModel>.from(initialMessages);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<String?> fetchMentorAvatarUrl(String mentorId) async => null;

  @override
  Future<MentorChatThreadModel?> getChatById(String chatId) async => thread;

  @override
  Stream<MentorChatThreadModel?> watchChatById(String chatId) =>
      Stream.value(thread);

  @override
  Stream<List<MentorChatMessageModel>> watchMessages(String chatId) async* {
    watchMessagesCallCount++;
    yield List<MentorChatMessageModel>.unmodifiable(_messages);
    yield* _ctrl.stream;
  }

  @override
  Future<void> sendMessage({
    required String chatId,
    required String senderId,
    required String content,
  }) async {
    _messages.add(
      MentorChatMessageModel(
        messageId: 'mm_${_messages.length + 1}',
        chatId: chatId,
        senderId: senderId,
        senderRole: 'candidate',
        content: content,
        timestamp: DateTime.now(),
      ),
    );
    _ctrl.add(List<MentorChatMessageModel>.unmodifiable(_messages));
  }

  @override
  Future<void> markChatRead(String chatId) async {}

  void emitIncoming(MentorChatMessageModel message) {
    _messages.add(message);
    _ctrl.add(List<MentorChatMessageModel>.unmodifiable(_messages));
  }
}

CandidateModel _buildPremiumCandidate() => CandidateModel(
      uid: 'cand_1',
      email: 'cand@example.com',
      firstName: 'Asha',
      lastName: 'Verma',
      createdAt: DateTime(2026, 1, 1),
      lastUpdated: DateTime(2026, 12, 1),
      isPremium: true,
      subscriptionPlanId: '1_month',
      subscriptionStatus: 'active',
      subscriptionExpiryDate: DateTime.now().add(const Duration(days: 20)),
    );

void main() {
  testWidgets(
      'MentorshipChatScreen opens at latest message, scrolls up smoothly, and preserves position on incoming messages',
      (tester) async {
    const chatId = 'mchat_req_m:mentor_1:c:cand_1';
    final thread = const MentorChatThreadModel(
      chatId: chatId,
      requestId: 'req_m:mentor_1:c:cand_1',
      mentorId: 'mentor_1',
      candidateId: 'cand_1',
      participantIds: ['mentor_1', 'cand_1'],
      mentorName: 'Safa Febin',
    );
    final initial = [
      for (var i = 1; i <= 50; i++)
        MentorChatMessageModel(
          messageId: 'mm_$i',
          chatId: chatId,
          senderId: i.isEven ? 'cand_1' : 'mentor_1',
          senderRole: i.isEven ? 'candidate' : 'mentor',
          content: 'Mentor history item #$i',
          timestamp: DateTime(2026, 12, 9, 9, i),
          isRead: true,
        ),
    ];

    final repo = _StreamingMentorshipRepository(
      thread: thread,
      initialMessages: initial,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          candidateControllerProvider.overrideWith(
            () => _FakeCandidateController(_buildPremiumCandidate()),
          ),
          mentorshipRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          home: MentorshipChatScreen(chatId: chatId, initialThread: thread),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Opens at latest message (bottom) and creates stream only once
    expect(find.text('Mentor history item #50'), findsOneWidget);
    expect(repo.watchMessagesCallCount, 1);

    // 2. Scroll upward to older messages cleanly without resets or spinner flashes
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Mentor history item #1'),
      300,
      scrollable: scrollable,
    );
    await tester.pumpAndSettle();
    expect(find.text('Mentor history item #1'), findsOneWidget);

    final scrollPosition = tester.state<ScrollableState>(scrollable).position;
    final offsetBeforeIncoming = scrollPosition.pixels;
    expect(offsetBeforeIncoming, greaterThan(300));

    // 3. New incoming message arrives while reading history -> MUST NOT yank scroll back to bottom
    repo.emitIncoming(
      MentorChatMessageModel(
        messageId: 'mm_51',
        chatId: chatId,
        senderId: 'mentor_1',
        senderRole: 'mentor',
        content: 'New mentor reply #51',
        timestamp: DateTime(2026, 12, 9, 10, 0),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Mentor history item #1'), findsOneWidget);
    expect(scrollPosition.pixels, greaterThan(300));
    expect(find.text('New messages'), findsOneWidget);
    expect(repo.watchMessagesCallCount, 1);

    // 4. Tap "New messages" pill -> smoothly jumps back to latest message (#51)
    await tester.tap(find.text('New messages'));
    await tester.pumpAndSettle();
    expect(find.text('New mentor reply #51'), findsOneWidget);
    expect(scrollPosition.pixels, closeTo(0, 2));
  });

  testWidgets(
      'ChatScreen scrolls upward smoothly without resubscribing stream and preserves position on incoming message',
      (tester) async {
    final initial = [
      for (var i = 1; i <= 50; i++)
        MessageModel(
          id: 'c_$i',
          senderId: i.isEven ? 'cand_1' : 'rec_1',
          content: EncryptionHelper.encryptMessage('Recruiter history item #$i'),
          timestamp: DateTime(2026, 12, 9, 9, i),
          isRead: true,
        ),
    ];

    final repo = _StreamingChatRepository(initial);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          candidateControllerProvider.overrideWith(
            () => _FakeCandidateController(_buildPremiumCandidate()),
          ),
          chatRepositoryProvider.overrideWithValue(repo),
        ],
        child: const MaterialApp(
          home: ChatScreen(
            chatId: 'chat_1',
            jobTitle: 'Flutter Dev',
            companyName: 'Waqtix',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Recruiter history item #50'), findsOneWidget);
    expect(repo.getMessagesCallCount, 1);

    // Scroll upward past offset > 100 (scroll-to-bottom button appears without stream reset)
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Recruiter history item #1'),
      300,
      scrollable: scrollable,
    );
    await tester.pumpAndSettle();

    expect(find.text('Recruiter history item #1'), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
    expect(repo.getMessagesCallCount, 1);

    final scrollPosition = tester.state<ScrollableState>(scrollable).position;
    expect(scrollPosition.pixels, greaterThan(300));

    // Incoming recruiter message arrives while user reads old messages
    repo.emitIncoming(
      MessageModel(
        id: 'c_51',
        senderId: 'rec_1',
        content: EncryptionHelper.encryptMessage('Incoming recruiter message #51'),
        timestamp: DateTime(2026, 12, 9, 10, 0),
      ),
    );
    await tester.pumpAndSettle();

    // User's view stays on older message and stream did NOT resubscribe
    expect(find.text('Recruiter history item #1'), findsOneWidget);
    expect(scrollPosition.pixels, greaterThan(300));
    expect(repo.getMessagesCallCount, 1);

    // Tap scroll-to-bottom button -> jumps cleanly to latest message
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down));
    await tester.pumpAndSettle();
    expect(find.text('Incoming recruiter message #51'), findsOneWidget);
    expect(scrollPosition.pixels, closeTo(0, 2));
  });
}
