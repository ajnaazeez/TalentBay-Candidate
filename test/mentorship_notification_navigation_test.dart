import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:talentbay_candidate/features/auth/controllers/auth_controller.dart';
import 'package:talentbay_candidate/features/auth/models/candidate_model.dart';
import 'package:talentbay_candidate/features/candidate/controllers/candidate_controller.dart';
import 'package:talentbay_candidate/features/mentorship/controllers/mentorship_controller.dart';
import 'package:talentbay_candidate/features/mentorship/models/mentorship_models.dart';
import 'package:talentbay_candidate/features/mentorship/repositories/mentorship_repository.dart';
import 'package:talentbay_candidate/features/mentorship/views/mentorship_chat_screen.dart';
import 'package:talentbay_candidate/features/mentorship/views/mentorship_requests_screen.dart';
import 'package:talentbay_candidate/features/notifications/views/notification_screen.dart';
import 'package:talentbay_candidate/notification/models/notification_model.dart';
import 'package:talentbay_candidate/notification/notification_navigation.dart';
import 'package:talentbay_candidate/notification/notification_service.dart';
import 'package:talentbay_candidate/notification/providers/notification_provider.dart';
import 'package:talentbay_candidate/notification/repositories/notification_repository.dart';

class _FakeCandidateController extends CandidateController {
  final CandidateModel _candidate;
  _FakeCandidateController(this._candidate);

  @override
  Stream<CandidateModel?> build() => Stream.value(_candidate);
}

class _FakeNotificationRepository extends NotificationRepository {
  final List<NotificationModel> _items;
  final _ctrl = StreamController<List<NotificationModel>>.broadcast();
  final List<String> markedReadIds = [];
  final List<Map<String, String?>> markedMatchingCalls = [];

  _FakeNotificationRepository(List<NotificationModel> initial)
      : _items = List<NotificationModel>.from(initial);

  @override
  Stream<List<NotificationModel>> getUserNotifications(String userId) async* {
    yield List<NotificationModel>.unmodifiable(_items);
    yield* _ctrl.stream;
  }

  @override
  Future<void> updateNotificationStatus(
    String notificationId,
    String status,
  ) async {
    markedReadIds.add(notificationId);
    for (var i = 0; i < _items.length; i++) {
      if (_items[i].id == notificationId) {
        _items[i] = _items[i].copyWith(status: status);
      }
    }
    _ctrl.add(List<NotificationModel>.unmodifiable(_items));
  }

  @override
  Future<void> markMatchingNotificationsRead({
    required String userId,
    String? notificationId,
    String? chatId,
    String? requestId,
  }) async {
    markedMatchingCalls.add({
      'userId': userId,
      'notificationId': notificationId,
      'chatId': chatId,
      'requestId': requestId,
    });
  }
}

class _FakeMentorshipRepository implements MentorshipRepositoryBase {
  final List<MentorChatThreadModel> chats;
  final List<MentorshipRequestModel> requests;
  final Map<String, List<MentorChatMessageModel>> messagesByChat;

  _FakeMentorshipRepository({
    this.chats = const [],
    this.requests = const [],
    this.messagesByChat = const {},
  });

  @override
  Future<List<MentorPublicProfile>> fetchAvailableMentors() async => const [];

  @override
  Future<String?> fetchMentorAvatarUrl(String mentorId) async => null;

  @override
  Stream<List<MentorshipRequestModel>> watchCandidateRequests(
    String candidateId,
  ) =>
      Stream.value(requests);

  @override
  Future<String> submitMentorshipRequest({
    required String mentorId,
    required String candidateId,
    required String message,
    String? mentorshipGoals,
    List<String>? guidanceAreas,
  }) async =>
      buildMentorRequestId(mentorId, candidateId);

  @override
  Future<String?> respondToRequest({
    required String requestId,
    required MentorshipRequestStatus status,
  }) async =>
      buildMentorChatId(requestId);

  @override
  Future<void> updateCandidateMentorshipProfile({
    required bool openToMentorship,
    required String mentorshipGoals,
    required List<String> guidanceAreas,
  }) async {}

  @override
  Stream<List<MentorChatThreadModel>> watchCandidateChats(String candidateId) =>
      Stream.value(chats);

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
  Future<void> blockUser({
    required String chatId,
    required String userId,
  }) async {}

  @override
  Future<void> unblockUser({
    required String chatId,
    required String userId,
  }) async {}

  @override
  Stream<List<MentorChatMessageModel>> watchMessages(String chatId) =>
      Stream.value(messagesByChat[chatId] ?? const []);

  @override
  Future<void> sendMessage({
    required String chatId,
    required String senderId,
    required String content,
  }) async {}

  @override
  Future<void> deleteMessage({
    required String chatId,
    required String messageId,
  }) async {}

  @override
  Future<void> editMessage({
    required String chatId,
    required String messageId,
    required String newContent,
  }) async {}

  @override
  Future<void> markChatRead(String chatId) async {}
}

CandidateModel _buildCandidate() => CandidateModel(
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
    );

void main() {
  group('Notification Navigation Resolver', () {
    test('routes mentor_message directly to mentor chat (never mentorship home)', () {
      const chatId = 'mchat_req_m:mentor_1:c:cand_1';
      final target = resolveNotificationTarget(
        data: {
          'type': 'mentor_message',
          'chatId': chatId,
          'mentorId': 'mentor_1',
          'title': 'Mentor Message from Safa Febin',
        },
        currentUserId: 'cand_1',
      );

      expect(target.kind, NotificationRouteKind.mentorChat);
      expect(target.chatId, chatId);
      expect(
        target.routePath,
        '/mentorship/chat/${Uri.encodeComponent(chatId)}',
      );
      expect(target.routePath, isNot('/mentorship'));
    });

    test('derives chatId from requestId or mentorId when chatId is missing', () {
      final fromRequest = resolveNotificationTarget(
        data: {
          'type': 'mentor_message',
          'requestId': 'req_m:mentor_1:c:cand_1',
        },
      );
      expect(
        fromRequest.chatId,
        'mchat_req_m:mentor_1:c:cand_1',
      );

      final fromMentor = resolveNotificationTarget(
        data: {
          'type': 'mentorship_accepted',
          'mentorId': 'mentor_2',
        },
        currentUserId: 'cand_1',
      );
      expect(
        fromMentor.chatId,
        'mchat_req_m:mentor_2:c:cand_1',
      );
      expect(
        fromMentor.routePath,
        '/mentorship/chat/${Uri.encodeComponent('mchat_req_m:mentor_2:c:cand_1')}',
      );
    });

    test('falls back safely to mentor chats list when all chat/request IDs are missing', () {
      final target = resolveNotificationTarget(
        data: {'type': 'mentor_message'},
      );
      expect(target.kind, NotificationRouteKind.mentorChat);
      expect(target.routePath, '/mentorship/chats');
    });

    test('supports legacy title-based mentor message notifications', () {
      final target = resolveNotificationTarget(
        data: {
          'type': 'general',
          'title': 'Mentor Message from Safa Febin',
          'chatId': 'mchat_req_m:safa:c:cand_1',
        },
      );
      expect(target.kind, NotificationRouteKind.mentorChat);
      expect(
        target.routePath,
        '/mentorship/chat/${Uri.encodeComponent('mchat_req_m:safa:c:cand_1')}',
      );
    });

    test('routes mentorship_request & mentorship_declined to requests with requestId', () {
      final reqTarget = resolveNotificationTarget(
        data: {
          'type': 'mentorship_request',
          'payloadId': 'req_m:mentor_3:c:cand_1',
        },
      );
      expect(reqTarget.kind, NotificationRouteKind.mentorshipRequests);
      expect(
        reqTarget.routePath,
        '/mentorship/requests?requestId=${Uri.encodeComponent('req_m:mentor_3:c:cand_1')}',
      );

      final decTarget = resolveNotificationTarget(
        data: {'type': 'mentorship_declined'},
      );
      expect(decTarget.kind, NotificationRouteKind.mentorshipRequests);
      expect(decTarget.routePath, '/mentorship/requests');
    });

    test('preserves existing job_invitation, job_match, recruiter chat, and jobId fallback', () {
      expect(
        resolveNotificationTarget(data: {'type': 'job_invitation'}).routePath,
        '/invitations',
      );
      expect(
        resolveNotificationTarget(data: {'type': 'job_match', 'jobId': 'job_99'})
            .routePath,
        '/job/job_99',
      );
      expect(
        resolveNotificationTarget(
          data: {'type': 'chat_message', 'chatId': 'c1', 'jobId': 'job_99'},
        ).kind,
        NotificationRouteKind.recruiterChat,
      );
      expect(
        resolveNotificationTarget(data: {'jobId': 'job_77'}).routePath,
        '/job/job_77',
      );
    });
  });

  group('NotificationModel Compatibility', () {
    test('parses mentorship fields, boolean read fallback, and timestamp fallback', () {
      final unreadDoc = NotificationModel.fromMap({
        'userId': 'cand_1',
        'type': 'mentor_message',
        'title': 'Mentor Message from Safa Febin',
        'body': 'Jan 1st',
        'chatId': 'mchat_req_m:safa:c:cand_1',
        'payloadId': 'req_m:safa:c:cand_1',
        'mentorId': 'safa',
        'isRead': false,
        'timestamp': DateTime(2026, 12, 8, 10, 0),
      }, 'notif_1');

      expect(unreadDoc.isUnread, isTrue);
      expect(unreadDoc.status, 'Unread');
      expect(unreadDoc.message, 'Jan 1st');
      expect(unreadDoc.requestId, 'req_m:safa:c:cand_1');
      expect(unreadDoc.mentorId, 'safa');

      final readDoc = NotificationModel.fromMap({
        'userId': 'cand_1',
        'isRead': true,
      }, 'notif_2');
      expect(readDoc.isUnread, isFalse);
      expect(readDoc.status, 'Read');
    });
  });

  group('NotificationService Push Tap & Deduplication', () {
    testWidgets('navigates cleanly on push click, marks read, and deduplicates repeat taps',
        (tester) async {
      final notifRepo = _FakeNotificationRepository(const []);
      final router = GoRouter(
        initialLocation: '/home',
        routes: [
          GoRoute(path: '/home', builder: (_, _) => const Text('HOME')),
          GoRoute(
            path: '/mentorship/chat/:chatId',
            builder: (_, state) => Text('CHAT:${state.pathParameters['chatId']}'),
          ),
          GoRoute(
            path: '/mentorship/requests',
            builder: (_, state) =>
                Text('REQUESTS:${state.uri.queryParameters['requestId'] ?? ''}'),
          ),
          GoRoute(path: '/invitations', builder: (_, _) => const Text('INVITES')),
          GoRoute(
            path: '/job/:jobId',
            builder: (_, state) => Text('JOB:${state.pathParameters['jobId']}'),
          ),
        ],
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      final service = NotificationService(
        router,
        notificationRepository: notifRepo,
        currentUserIdProvider: () => 'cand_1',
      );

      const chatId = 'mchat_req_m:safa:c:cand_1';
      await service.handleNotificationData({
        'type': 'mentor_message',
        'chatId': chatId,
        'notificationId': 'n_msg_1',
      }, messageId: 'fcm_1');
      await tester.pumpAndSettle();

      expect(find.text('CHAT:$chatId'), findsOneWidget);
      expect(notifRepo.markedMatchingCalls.length, 1);
      expect(notifRepo.markedMatchingCalls.first['notificationId'], 'n_msg_1');
      expect(notifRepo.markedMatchingCalls.first['chatId'], chatId);

      // Duplicate messageId should be ignored (no duplicate navigation or DB write)
      final dupResult = await service.handleNotificationData({
        'type': 'mentor_message',
        'chatId': chatId,
        'notificationId': 'n_msg_1',
      }, messageId: 'fcm_1');
      await tester.pumpAndSettle();
      expect(dupResult, isNull);
      expect(notifRepo.markedMatchingCalls.length, 1);

      // Mentorship request notification navigates to requests with requestId
      await service.handleNotificationData({
        'type': 'mentorship_request',
        'requestId': 'req_m:m2:c:cand_1',
      }, messageId: 'fcm_2');
      await tester.pumpAndSettle();
      expect(find.text('REQUESTS:req_m:m2:c:cand_1'), findsOneWidget);

      // Job match still navigates properly
      await service.handleNotificationData({
        'type': 'job_match',
        'jobId': 'job_42',
      }, messageId: 'fcm_3');
      await tester.pumpAndSettle();
      expect(find.text('JOB:job_42'), findsOneWidget);
    });
  });

  group('In-App NotificationScreen & MentorshipChatScreen Integration', () {
    testWidgets('tapping mentor message opens exact chat, shows latest messages & marks notification read',
        (tester) async {
      const chatId = 'mchat_req_m:safa:c:cand_1';
      const reqId = 'req_m:bashi:c:cand_1';

      final notifRepo = _FakeNotificationRepository([
        NotificationModel(
          id: 'n1',
          userId: 'cand_1',
          title: 'Mentor Message from Safa Febin',
          message: 'Latest reply from mentor',
          jobId: '',
          status: 'Unread',
          actionStatus: 'Pending',
          type: 'mentor_message',
          chatId: chatId,
          mentorId: 'safa',
          createdAt: DateTime(2026, 12, 8, 14, 0),
        ),
        NotificationModel(
          id: 'n2',
          userId: 'cand_1',
          title: 'New Mentorship Invitation',
          message: 'bashi invited you to connect for mentorship.',
          jobId: '',
          status: 'Unread',
          actionStatus: 'Pending',
          type: 'mentorship_request',
          requestId: reqId,
          mentorId: 'bashi',
          createdAt: DateTime(2026, 12, 8, 13, 0),
        ),
      ]);

      final mentorshipRepo = _FakeMentorshipRepository(
        chats: [
          const MentorChatThreadModel(
            chatId: chatId,
            requestId: 'req_m:safa:c:cand_1',
            mentorId: 'safa',
            candidateId: 'cand_1',
            participantIds: ['safa', 'cand_1'],
            mentorName: 'Safa Febin',
            mentorHeadline: 'HR Manager at Waqtix llp',
          ),
        ],
        requests: [
          MentorshipRequestModel(
            requestId: reqId,
            mentorId: 'bashi',
            candidateId: 'cand_1',
            initiatedBy: MentorshipInitiator.mentor,
            status: MentorshipRequestStatus.pending,
            message: 'Happy to mentor you on Flutter!',
            mentorName: 'bashi',
          ),
        ],
        messagesByChat: {
          chatId: [
            for (var i = 1; i <= 18; i++)
              MentorChatMessageModel(
                messageId: 'msg_$i',
                chatId: chatId,
                senderId: 'safa',
                senderRole: 'mentor',
                content: i == 18 ? 'Latest unread mentor message' : 'Earlier message $i',
                timestamp: DateTime(2026, 12, 8, 10, i),
                isRead: i < 18,
              ),
          ],
        },
      );

      final router = GoRouter(
        initialLocation: '/notifications',
        routes: [
          GoRoute(
            path: '/notifications',
            builder: (_, _) => const NotificationScreen(),
          ),
          GoRoute(
            path: '/mentorship/chat/:chatId',
            builder: (_, state) => MentorshipChatScreen(
              chatId: state.pathParameters['chatId'] ?? '',
            ),
          ),
          GoRoute(
            path: '/mentorship/requests',
            builder: (_, state) => MentorshipRequestsScreen(
              initialRequestId: state.uri.queryParameters['requestId'],
            ),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notificationRepositoryProvider.overrideWithValue(notifRepo),
            userNotificationsProvider.overrideWith(
              (ref) => notifRepo.getUserNotifications('cand_1'),
            ),
            candidateControllerProvider.overrideWith(
              () => _FakeCandidateController(_buildCandidate()),
            ),
            mentorshipRepositoryProvider.overrideWithValue(mentorshipRepo),
            authStateChangesProvider.overrideWith((_) => Stream.value(null)),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      // Tap "Mentor Message from Safa Febin"
      await tester.tap(find.text('Mentor Message from Safa Febin'));
      await tester.pumpAndSettle();

      expect(notifRepo.markedReadIds, contains('n1'));
      expect(find.text('Safa Febin'), findsOneWidget);
      expect(find.text('Latest unread mentor message'), findsOneWidget);

      // Go back and tap "New Mentorship Invitation"
      router.pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('New Mentorship Invitation'));
      await tester.pumpAndSettle();

      expect(notifRepo.markedReadIds, contains('n2'));
      expect(find.text('MENTORSHIP REQUESTS'), findsOneWidget);
      expect(find.text('Happy to mentor you on Flutter!'), findsOneWidget);
    });

    testWidgets('MentorshipChatScreen handles empty/invalid chatId safely',
        (tester) async {
      final repo = _FakeMentorshipRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(
              () => _FakeCandidateController(_buildCandidate()),
            ),
            mentorshipRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(
            home: MentorshipChatScreen(chatId: ''),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('This mentorship conversation could not be found.'),
        findsOneWidget,
      );
    });
  });
}
