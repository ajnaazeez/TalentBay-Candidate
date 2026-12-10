import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talentbay_candidate/features/assessment/models/assessment_model.dart';
import 'package:talentbay_candidate/features/assessment/repositories/assessment_repository.dart';
import 'package:talentbay_candidate/features/auth/models/candidate_model.dart';
import 'package:talentbay_candidate/features/candidate/controllers/ai_cv_controller.dart';
import 'package:talentbay_candidate/features/candidate/controllers/candidate_controller.dart';
import 'package:talentbay_candidate/features/candidate/models/profile_sections.dart';
import 'package:talentbay_candidate/features/candidate/repositories/candidate_repository.dart';
import 'package:talentbay_candidate/features/candidate/views/profile_screen.dart';
import 'package:talentbay_candidate/features/chat/models/chat_model.dart';
import 'package:talentbay_candidate/features/chat/repositories/chat_repository.dart';
import 'package:talentbay_candidate/features/chat/views/chat_screen.dart';
import 'package:talentbay_candidate/features/jobs/models/job_application_model.dart';
import 'package:talentbay_candidate/features/jobs/repositories/job_repository.dart';
import 'package:talentbay_candidate/features/mentorship/controllers/mentorship_controller.dart';
import 'package:talentbay_candidate/features/mentorship/models/mentorship_models.dart';
import 'package:talentbay_candidate/features/mentorship/repositories/mentorship_repository.dart';
import 'package:talentbay_candidate/features/mentorship/views/mentorship_chat_screen.dart';
import 'package:talentbay_candidate/core/utils/encryption_helper.dart';

class _FakeCandidateController extends CandidateController {
  CandidateModel _candidate;
  final StreamController<CandidateModel?> _ctrl =
      StreamController<CandidateModel?>.broadcast();
  final List<Map<String, dynamic>> updates = [];

  _FakeCandidateController(this._candidate);

  @override
  Stream<CandidateModel?> build() async* {
    yield _candidate;
    yield* _ctrl.stream;
  }

  @override
  Future<void> updateProfileFields(
    String uid,
    Map<String, dynamic> fields, {
    CandidateModel? updatedCandidate,
  }) async {
    updates.add(fields);
    if (updatedCandidate != null) {
      _candidate = updatedCandidate;
      _ctrl.add(_candidate);
    }
  }
}

class _FakeAiCvController extends AiCvController {
  @override
  AiCvState build() => const AiCvState();

  @override
  Future<void> loadLatestCv(String candidateId) async {}
}

class _FakeCandidateRepository implements CandidateRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<void> updateCandidateFields(
    String uid,
    Map<String, dynamic> fields, {
    CandidateModel? updatedCandidate,
  }) async {}
}

class _FakeJobRepository implements JobRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Stream<List<JobApplicationModel>> getCandidateApplications(String candidateId) =>
      Stream.value(const []);
}

class _FakeAssessmentRepository implements AssessmentRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Stream<List<AssessmentResult>> getCandidateAssessments(String candidateId) =>
      Stream.value(const []);
}

class _FakeChatRepository implements ChatRepository {
  final List<MessageModel> _messages;
  final StreamController<List<MessageModel>> _ctrl =
      StreamController<List<MessageModel>>.broadcast();
  final List<String> deletedMessageIds = [];

  _FakeChatRepository(List<MessageModel> initial)
      : _messages = List<MessageModel>.from(initial);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Stream<ChatModel?> watchChat(String chatId) => Stream.value(null);

  @override
  Stream<List<MessageModel>> getMessages(String chatId) async* {
    yield List<MessageModel>.unmodifiable(_messages);
    yield* _ctrl.stream;
  }

  @override
  Future<void> markAsRead(String chatId, String userId) async {}

  @override
  Future<void> editMessage({
    required String chatId,
    required String messageId,
    required String newContent,
  }) async {
    for (var i = 0; i < _messages.length; i++) {
      if (_messages[i].id == messageId) {
        _messages[i] = MessageModel(
          id: _messages[i].id,
          senderId: _messages[i].senderId,
          content: EncryptionHelper.encryptMessage(newContent),
          timestamp: _messages[i].timestamp,
          isRead: _messages[i].isRead,
        );
      }
    }
    _ctrl.add(List<MessageModel>.unmodifiable(_messages));
  }

  @override
  Future<void> deleteMessage({
    required String chatId,
    required String messageId,
    String? deletedBy,
  }) async {
    deletedMessageIds.add(messageId);
    for (var i = 0; i < _messages.length; i++) {
      if (_messages[i].id == messageId) {
        _messages[i] = MessageModel(
          id: _messages[i].id,
          senderId: _messages[i].senderId,
          content: EncryptionHelper.encryptMessage('This message was deleted'),
          timestamp: _messages[i].timestamp,
          isRead: _messages[i].isRead,
          isDeleted: true,
          deletedBy: deletedBy,
        );
      }
    }
    _ctrl.add(List<MessageModel>.unmodifiable(_messages));
  }
}

class _FakeMentorshipRepository implements MentorshipRepositoryBase {
  final List<MentorChatThreadModel> chats;
  final Map<String, List<MentorChatMessageModel>> messagesByChat;
  final StreamController<List<MentorChatMessageModel>> _msgsCtrl =
      StreamController<List<MentorChatMessageModel>>.broadcast();
  final List<String> deletedMessageIds = [];

  _FakeMentorshipRepository({
    this.chats = const [],
    Map<String, List<MentorChatMessageModel>>? messagesByChat,
  }) : messagesByChat = messagesByChat ?? {};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<String?> fetchMentorAvatarUrl(String mentorId) async => null;

  @override
  Future<MentorChatThreadModel?> getChatById(String chatId) async {
    for (final c in chats) {
      if (c.chatId == chatId) return c;
    }
    return null;
  }

  @override
  Stream<MentorChatThreadModel?> watchChatById(String chatId) async* {
    yield await getChatById(chatId);
  }

  @override
  Stream<List<MentorChatMessageModel>> watchMessages(String chatId) async* {
    yield List<MentorChatMessageModel>.unmodifiable(messagesByChat[chatId] ?? []);
    yield* _msgsCtrl.stream;
  }

  @override
  Future<void> deleteMessage({
    required String chatId,
    required String messageId,
  }) async {
    deletedMessageIds.add(messageId);
    final existing =
        List<MentorChatMessageModel>.from(messagesByChat[chatId] ?? []);
    for (var i = 0; i < existing.length; i++) {
      if (existing[i].messageId == messageId) {
        existing[i] = MentorChatMessageModel(
          messageId: existing[i].messageId,
          chatId: existing[i].chatId,
          senderId: existing[i].senderId,
          senderRole: existing[i].senderRole,
          content: kDeletedMentorMessageMarker,
          timestamp: existing[i].timestamp,
          isRead: existing[i].isRead,
          isEdited: true,
          isDeleted: true,
        );
      }
    }
    messagesByChat[chatId] = existing;
    _msgsCtrl.add(List<MentorChatMessageModel>.unmodifiable(existing));
  }

  @override
  Future<void> editMessage({
    required String chatId,
    required String messageId,
    required String newContent,
  }) async {
    final existing =
        List<MentorChatMessageModel>.from(messagesByChat[chatId] ?? []);
    for (var i = 0; i < existing.length; i++) {
      if (existing[i].messageId == messageId) {
        existing[i] = MentorChatMessageModel(
          messageId: existing[i].messageId,
          chatId: existing[i].chatId,
          senderId: existing[i].senderId,
          senderRole: existing[i].senderRole,
          content: newContent,
          timestamp: existing[i].timestamp,
          isRead: existing[i].isRead,
          isEdited: true,
          isDeleted: existing[i].isDeleted,
        );
      }
    }
    messagesByChat[chatId] = existing;
    _msgsCtrl.add(List<MentorChatMessageModel>.unmodifiable(existing));
  }

  @override
  Future<void> markChatRead(String chatId) async {}
}

CandidateModel _buildProfileCandidate() {
  return CandidateModel(
    uid: 'cand_1',
    email: 'cand@example.com',
    firstName: 'Asha',
    lastName: 'Verma',
    designation: 'Software Engineer',
    createdAt: DateTime(2026, 1, 1),
    lastUpdated: DateTime(2026, 12, 1),
    isPremium: true,
    subscriptionPlanId: '1_month',
    subscriptionStatus: 'active',
    subscriptionExpiryDate: DateTime.now().add(const Duration(days: 20)),
    workExperience: [
      WorkExperience(
        id: 'exp_1',
        companyName: 'Acme Corp',
        jobTitle: 'Backend Developer',
        startDate: DateTime(2023, 1, 1),
        isCurrent: true,
        description: 'Built backend APIs.',
      ),
    ],
    education: [
      Education(
        id: 'edu_1',
        institution: 'IIT Madras',
        degree: 'B.Tech Computer Science',
        fieldOfStudy: 'CS',
        startYear: 2018,
        endYear: 2022,
      ),
    ],
    projects: [
      Project(
        id: 'proj_1',
        title: 'Realtime Job Matcher',
        role: 'Lead Developer',
        description: 'Built matching pipeline.',
        technologies: const ['Flutter', 'Firebase'],
      ),
    ],
  );
}

void main() {
  group('Profile Entry Delete Options', () {
    testWidgets(
        'Employment Details, Education, and Projects support deleting existing entries with confirmation',
        (tester) async {
      final controller = _FakeCandidateController(_buildProfileCandidate());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(() => controller),
            candidateRepositoryProvider.overrideWithValue(_FakeCandidateRepository()),
            jobRepositoryProvider.overrideWithValue(_FakeJobRepository()),
            assessmentRepositoryProvider
                .overrideWithValue(_FakeAssessmentRepository()),
            aiCvControllerProvider.overrideWith(() => _FakeAiCvController()),
          ],
          child: const MaterialApp(home: ProfileScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Delete Employment Details entry
      await tester.scrollUntilVisible(
        find.text('BACKEND DEVELOPER'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('BACKEND DEVELOPER'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.delete_outline).first);
      await tester.pumpAndSettle();
      expect(find.text('Delete Experience'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(find.text('BACKEND DEVELOPER'), findsNothing);
      expect(find.text('No work experience added yet'), findsOneWidget);
      expect(controller.updates.last['workExperience'], isEmpty);

      // 2. Delete Educational Details entry
      await tester.scrollUntilVisible(
        find.text('B.TECH COMPUTER SCIENCE'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('B.TECH COMPUTER SCIENCE'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.delete_outline).first);
      await tester.pumpAndSettle();
      expect(find.text('Delete Education'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(find.text('B.TECH COMPUTER SCIENCE'), findsNothing);
      expect(find.text('No education added yet'), findsOneWidget);
      expect(controller.updates.last['education'], isEmpty);

      // 3. Delete Projects entry
      await tester.scrollUntilVisible(
        find.text('REALTIME JOB MATCHER'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('REALTIME JOB MATCHER'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.delete_outline).first);
      await tester.pumpAndSettle();
      expect(find.text('Delete Project'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(find.text('REALTIME JOB MATCHER'), findsNothing);
      expect(find.text('No projects added yet'), findsOneWidget);
      expect(controller.updates.last['projects'], isEmpty);
    });
  });

  group('Chat Delete for Everyone', () {
    testWidgets('Recruiter Chat supports WhatsApp-style Delete for Everyone',
        (tester) async {
      final repo = _FakeChatRepository([
        MessageModel(
          id: 'm1',
          senderId: 'cand_1',
          content: EncryptionHelper.encryptMessage('Hello Recruiter!'),
          timestamp: DateTime(2026, 12, 9, 10, 0),
        ),
        MessageModel(
          id: 'm2',
          senderId: 'rec_1',
          content: EncryptionHelper.encryptMessage('Earlier deleted msg'),
          timestamp: DateTime(2026, 12, 9, 9, 55),
          isDeleted: true,
        ),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(
              () => _FakeCandidateController(_buildProfileCandidate()),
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

      expect(find.text('Hello Recruiter!'), findsOneWidget);
      expect(find.text('This message was deleted'), findsOneWidget);

      await tester.longPress(find.text('Hello Recruiter!'));
      await tester.pumpAndSettle();
      expect(find.text('Delete for Everyone'), findsOneWidget);

      await tester.tap(find.text('Delete for Everyone'));
      await tester.pumpAndSettle();
      expect(find.text('Delete message?'), findsOneWidget);

      await tester.tap(find.text('Delete for Everyone'));
      await tester.pumpAndSettle();

      expect(repo.deletedMessageIds, ['m1']);
      expect(find.text('Hello Recruiter!'), findsNothing);
      expect(find.text('You deleted this message'), findsOneWidget);
    });

    testWidgets('Mentorship Chat supports WhatsApp-style Delete for Everyone',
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
      final repo = _FakeMentorshipRepository(
        chats: [thread],
        messagesByChat: {
          chatId: [
            MentorChatMessageModel(
              messageId: 'mm_1',
              chatId: chatId,
              senderId: 'cand_1',
              senderRole: 'candidate',
              content: 'Can we review my architecture?',
              timestamp: DateTime(2026, 12, 9, 10, 0),
            ),
            MentorChatMessageModel(
              messageId: 'mm_2',
              chatId: chatId,
              senderId: 'mentor_1',
              senderRole: 'mentor',
              content: kDeletedMentorMessageMarker,
              timestamp: DateTime(2026, 12, 9, 10, 5),
              isEdited: true,
              isDeleted: true,
            ),
          ],
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(
              () => _FakeCandidateController(_buildProfileCandidate()),
            ),
            mentorshipRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            home: MentorshipChatScreen(chatId: chatId, initialThread: thread),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Can we review my architecture?'), findsOneWidget);
      expect(find.text('This message was deleted'), findsOneWidget);

      await tester.longPress(find.text('Can we review my architecture?'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete for Everyone'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete for Everyone'));
      await tester.pumpAndSettle();

      expect(repo.deletedMessageIds, ['mm_1']);
      expect(find.text('Can we review my architecture?'), findsNothing);
      expect(find.text('You deleted this message'), findsOneWidget);
    });

    testWidgets(
        'Mentorship Chat shows Edit Message for multiple eligible accounts and preserves Delete for Everyone',
        (tester) async {
      for (final accountUid in ['cand_account_a', 'cand_account_b']) {
        final chatId = 'mchat_req_m:mentor_1:c:$accountUid';
        final thread = MentorChatThreadModel(
          chatId: chatId,
          requestId: 'req_m:mentor_1:c:$accountUid',
          mentorId: 'mentor_1',
          candidateId: accountUid,
          participantIds: ['mentor_1', accountUid],
          mentorName: 'Safa Febin',
        );
        final candidate = CandidateModel(
          uid: accountUid,
          email: '$accountUid@example.com',
          firstName: 'Candidate',
          lastName: accountUid,
          designation: 'Developer',
          createdAt: DateTime(2026, 1, 1),
          lastUpdated: DateTime(2026, 12, 1),
          isPremium: true,
          subscriptionPlanId: '1_month',
          subscriptionStatus: 'active',
          subscriptionExpiryDate: DateTime.now().add(const Duration(days: 20)),
        );
        final repo = _FakeMentorshipRepository(
          chats: [thread],
          messagesByChat: {
            chatId: [
              MentorChatMessageModel(
                messageId: 'mm_own',
                chatId: chatId,
                senderId: accountUid,
                senderRole: 'candidate',
                content: 'Initial typo message from $accountUid',
                timestamp: DateTime(2026, 12, 9, 10, 0),
              ),
              MentorChatMessageModel(
                messageId: 'mm_other',
                chatId: chatId,
                senderId: 'mentor_1',
                senderRole: 'mentor',
                content: 'Mentor reply stays non-editable by candidate',
                timestamp: DateTime(2026, 12, 9, 10, 5),
              ),
            ],
          },
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.pumpWidget(
          ProviderScope(
            key: ValueKey('scope_$accountUid'),
            overrides: [
              candidateControllerProvider.overrideWith(
                () => _FakeCandidateController(candidate),
              ),
              mentorshipRepositoryProvider.overrideWithValue(repo),
            ],
            child: MaterialApp(
              home: MentorshipChatScreen(chatId: chatId, initialThread: thread),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Long pressing mentor's message does NOT show Edit Message / Delete for Everyone
        await tester.longPress(
          find.text('Mentor reply stays non-editable by candidate'),
        );
        await tester.pumpAndSettle();
        expect(find.text('Edit Message'), findsNothing);
        expect(find.text('Delete for Everyone'), findsNothing);

        // Long pressing own sent message shows BOTH Edit Message & Delete for Everyone
        await tester.longPress(find.text('Initial typo message from $accountUid'));
        await tester.pumpAndSettle();
        expect(find.text('Edit Message'), findsOneWidget);
        expect(find.text('Delete for Everyone'), findsOneWidget);

        await tester.tap(find.text('Edit Message'));
        await tester.pumpAndSettle();
        expect(find.widgetWithText(AlertDialog, 'Edit Message'), findsOneWidget);

        await tester.enterText(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          ),
          'Edited cleanly by $accountUid',
        );
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        expect(find.text('Edited cleanly by $accountUid'), findsOneWidget);
        expect(find.textContaining('Edited ·'), findsOneWidget);
      }
    });

    testWidgets(
        'Recruiter ChatScreen supports Edit Message across free and paid accounts',
        (tester) async {
      for (final isPremiumAccount in [false, true]) {
        final accountUid =
            isPremiumAccount ? 'rec_chat_paid_user' : 'rec_chat_free_user';
        final candidate = CandidateModel(
          uid: accountUid,
          email: '$accountUid@example.com',
          firstName: 'User',
          lastName: isPremiumAccount ? 'Paid' : 'Free',
          designation: 'Engineer',
          createdAt: DateTime(2026, 1, 1),
          lastUpdated: DateTime(2026, 12, 1),
          isPremium: isPremiumAccount,
          subscriptionPlanId: isPremiumAccount ? '1_month' : null,
          subscriptionStatus: isPremiumAccount ? 'active' : 'none',
          subscriptionExpiryDate: isPremiumAccount
              ? DateTime.now().add(const Duration(days: 20))
              : null,
        );
        final repo = _FakeChatRepository([
          MessageModel(
            id: 'm1',
            senderId: accountUid,
            content: EncryptionHelper.encryptMessage('Original $accountUid'),
            timestamp: DateTime(2026, 12, 9, 11, 0),
          ),
        ]);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.pumpWidget(
          ProviderScope(
            key: ValueKey('rec_scope_$accountUid'),
            overrides: [
              candidateControllerProvider.overrideWith(
                () => _FakeCandidateController(candidate),
              ),
              chatRepositoryProvider.overrideWithValue(repo),
            ],
            child: const MaterialApp(
              home: ChatScreen(
                chatId: 'chat_edit_test',
                jobTitle: 'Engineer',
                companyName: 'WaqtiX',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.longPress(find.text('Original $accountUid'));
        await tester.pumpAndSettle();
        expect(find.text('Edit Message'), findsOneWidget);
        expect(find.text('Delete for Everyone'), findsOneWidget);

        await tester.tap(find.text('Edit Message'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          ),
          'Updated $accountUid',
        );
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        expect(find.text('Updated $accountUid'), findsOneWidget);
      }
    });
  });
}
