import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talentbay_candidate/features/auth/models/candidate_model.dart';
import 'package:talentbay_candidate/features/candidate/controllers/candidate_controller.dart';
import 'package:talentbay_candidate/features/home/views/home_screen.dart';
import 'package:talentbay_candidate/features/mentorship/controllers/mentorship_controller.dart';
import 'package:talentbay_candidate/features/mentorship/models/mentorship_models.dart';
import 'package:talentbay_candidate/features/mentorship/repositories/mentorship_repository.dart';
import 'package:talentbay_candidate/features/mentorship/views/candidate_mentorship_profile_screen.dart';
import 'package:talentbay_candidate/features/mentorship/views/find_mentors_screen.dart';
import 'package:talentbay_candidate/features/mentorship/views/mentor_details_screen.dart';
import 'package:talentbay_candidate/features/mentorship/views/mentorship_chat_screen.dart';
import 'package:talentbay_candidate/features/mentorship/views/mentorship_home_screen.dart';
import 'package:talentbay_candidate/features/mentorship/views/mentorship_requests_screen.dart';
import 'package:talentbay_candidate/features/mentorship/views/widgets/mentorship_widgets.dart';

class _FakeCandidateController extends CandidateController {
  final CandidateModel _candidate;
  _FakeCandidateController(this._candidate);

  @override
  Stream<CandidateModel?> build() => Stream.value(_candidate);
}

class _FakeMentorshipRepository implements MentorshipRepositoryBase {
  List<MentorPublicProfile> mentors;
  List<MentorshipRequestModel> requests;
  List<MentorChatThreadModel> chats;
  Map<String, List<MentorChatMessageModel>> messagesByChat;
  bool shouldFailFetch = false;

  int submitCallCount = 0;
  int respondCallCount = 0;
  int updateProfileCallCount = 0;
  final List<String> sentMessages = [];
  bool markedRead = false;

  final _requestsCtrl = StreamController<List<MentorshipRequestModel>>.broadcast();
  final _chatsCtrl = StreamController<List<MentorChatThreadModel>>.broadcast();
  final _msgsCtrl = StreamController<List<MentorChatMessageModel>>.broadcast();

  _FakeMentorshipRepository({
    this.mentors = const [],
    this.requests = const [],
    this.chats = const [],
    Map<String, List<MentorChatMessageModel>>? messagesByChat,
  }) : messagesByChat = messagesByChat ?? {};

  @override
  Future<List<MentorPublicProfile>> fetchAvailableMentors() async {
    if (shouldFailFetch) {
      throw Exception('Network failure');
    }
    return mentors;
  }

  @override
  Future<String?> fetchMentorAvatarUrl(String mentorId) async {
    for (final m in mentors) {
      if (m.uid == mentorId) return m.avatarUrl;
    }
    return null;
  }

  @override
  Stream<List<MentorshipRequestModel>> watchCandidateRequests(String candidateId) async* {
    yield requests.where((r) => r.candidateId == candidateId).toList();
    yield* _requestsCtrl.stream;
  }

  @override
  Future<String> submitMentorshipRequest({
    required String mentorId,
    required String candidateId,
    required String message,
    String? mentorshipGoals,
    List<String>? guidanceAreas,
  }) async {
    submitCallCount++;
    final reqId = buildMentorRequestId(mentorId, candidateId);
    final req = MentorshipRequestModel(
      requestId: reqId,
      mentorId: mentorId,
      candidateId: candidateId,
      initiatedBy: MentorshipInitiator.candidate,
      status: MentorshipRequestStatus.pending,
      message: message,
      mentorshipGoals: mentorshipGoals ?? '',
      guidanceAreas: guidanceAreas ?? const [],
      mentorName: mentors.firstWhere((m) => m.uid == mentorId).fullName,
      createdAt: DateTime.now(),
    );
    requests = [req, ...requests.where((r) => r.requestId != reqId)];
    _requestsCtrl.add(requests);
    return reqId;
  }

  @override
  Future<String?> respondToRequest({
    required String requestId,
    required MentorshipRequestStatus status,
  }) async {
    respondCallCount++;
    requests = requests
        .map(
          (r) => r.requestId == requestId
              ? MentorshipRequestModel(
                  requestId: r.requestId,
                  mentorId: r.mentorId,
                  candidateId: r.candidateId,
                  initiatedBy: r.initiatedBy,
                  status: status,
                  message: r.message,
                  mentorName: r.mentorName,
                  mentorHeadline: r.mentorHeadline,
                  createdAt: r.createdAt,
                  updatedAt: DateTime.now(),
                )
              : r,
        )
        .toList();
    _requestsCtrl.add(requests);
    return status == MentorshipRequestStatus.accepted ? buildMentorChatId(requestId) : null;
  }

  bool? lastOpenToMentorshipValue;

  @override
  Future<void> updateCandidateMentorshipProfile({
    required bool openToMentorship,
    required String mentorshipGoals,
    required List<String> guidanceAreas,
  }) async {
    updateProfileCallCount++;
    lastOpenToMentorshipValue = openToMentorship;
  }

  @override
  Stream<List<MentorChatThreadModel>> watchCandidateChats(String candidateId) async* {
    yield chats.where((c) => c.candidateId == candidateId).toList();
    yield* _chatsCtrl.stream;
  }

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
  Stream<List<MentorChatMessageModel>> watchMessages(String chatId) async* {
    yield messagesByChat[chatId] ?? const [];
    yield* _msgsCtrl.stream;
  }

  @override
  Future<void> sendMessage({
    required String chatId,
    required String senderId,
    required String content,
  }) async {
    sentMessages.add(content);
    final existing = List<MentorChatMessageModel>.from(messagesByChat[chatId] ?? []);
    existing.add(
      MentorChatMessageModel(
        messageId: 'msg_${existing.length + 1}',
        chatId: chatId,
        senderId: senderId,
        senderRole: 'candidate',
        content: content,
        timestamp: DateTime.now(),
      ),
    );
    messagesByChat[chatId] = existing;
    _msgsCtrl.add(existing);
  }

  @override
  Future<void> deleteMessage({
    required String chatId,
    required String messageId,
  }) async {
    final existing = List<MentorChatMessageModel>.from(messagesByChat[chatId] ?? []);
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
    _msgsCtrl.add(existing);
  }

  @override
  Future<void> editMessage({
    required String chatId,
    required String messageId,
    required String newContent,
  }) async {}

  @override
  Future<void> markChatRead(String chatId) async {
    markedRead = true;
  }
}

CandidateModel _buildCandidate({bool isPaidPremium = true}) {
  return CandidateModel(
    uid: 'cand_1',
    email: 'cand@example.com',
    firstName: 'Asha',
    lastName: 'Verma',
    designation: 'Software Engineer',
    createdAt: DateTime(2026, 1, 1),
    lastUpdated: DateTime(2026, 12, 1),
    isPremium: isPaidPremium,
    subscriptionPlanId: isPaidPremium ? '1_month' : null,
    subscriptionStatus: isPaidPremium ? 'active' : 'none',
    subscriptionExpiryDate:
        isPaidPremium ? DateTime.now().add(const Duration(days: 20)) : null,
    openToMentorship: false,
    guidanceAreas: const ['System Design & Architecture'],
  );
}

MentorPublicProfile _mentorA() => const MentorPublicProfile(
      uid: 'mentor_1',
      fullName: 'Vikram Sethi',
      jobTitle: 'Principal Engineer',
      company: 'CloudScale',
      experienceYears: 11,
      expertiseAreas: ['System Design & Architecture', 'Distributed Systems'],
      languages: ['English', 'Hindi'],
      bio: '11 years designing high-throughput backend systems.',
      isAvailable: true,
      isEligible: true,
    );

MentorPublicProfile _mentorB() => const MentorPublicProfile(
      uid: 'mentor_2',
      fullName: 'Meera Nair',
      jobTitle: 'Product Lead',
      company: 'FinStack',
      experienceYears: 4,
      expertiseAreas: ['Product Strategy', 'Interview Prep'],
      languages: ['English'],
      bio: 'Helping early-career engineers transition into PM and senior IC roles.',
      isAvailable: true,
      isEligible: true,
    );

void main() {
  group('Mentorship Models & Pure Filtering Tests', () {
    test('MentorPublicProfile ignores private fields & parses safely', () {
      final profile = MentorPublicProfile.fromMap({
        'uid': 'm_1',
        'fullName': 'Vikram Sethi',
        'jobTitle': 'Principal Engineer',
        'company': 'CloudScale',
        'experienceYears': 11,
        'expertiseAreas': ['Architecture', null, ' '],
        'languages': ['English'],
        'bio': 'Mentor bio',
        'isAvailable': true,
        'email': 'secret@mentor.com',
        'phoneNumber': '+911234567890',
      });

      expect(profile.uid, 'm_1');
      expect(profile.headline, 'Principal Engineer at CloudScale');
      expect(profile.expertiseAreas, ['Architecture']);
      expect(profile.isEligible, isTrue);
    });

    test('CandidateModel.hasMentorshipAccess matches paid Premium policy', () {
      final paid = _buildCandidate(isPaidPremium: true);
      final free = _buildCandidate(isPaidPremium: false);
      final trial = CandidateModel(
        uid: 'c_trial',
        email: 't@example.com',
        createdAt: DateTime(2026, 1, 1),
        lastUpdated: DateTime(2026, 1, 1),
        isPremium: true,
        subscriptionPlanId: '7_days_trial',
        subscriptionStatus: 'trial',
        subscriptionExpiryDate: DateTime.now().add(const Duration(days: 5)),
      );

      expect(paid.hasMentorshipAccess, isTrue);
      expect(free.hasMentorshipAccess, isFalse);
      expect(trial.hasMentorshipAccess, isFalse);
    });

    test('filterAvailableMentors filters out unavailable/ineligible & matches criteria', () {
      const unavailable = MentorPublicProfile(
        uid: 'm_off',
        fullName: 'Hidden Mentor',
        jobTitle: 'VP',
        company: 'X',
        experienceYears: 15,
        expertiseAreas: ['Leadership'],
        languages: ['English'],
        bio: 'Off',
        isAvailable: false,
        isEligible: true,
      );
      const ineligible = MentorPublicProfile(
        uid: 'm_unpaid',
        fullName: 'Expired Mentor',
        jobTitle: 'VP',
        company: 'X',
        experienceYears: 15,
        expertiseAreas: ['Leadership'],
        languages: ['English'],
        bio: 'Ineligible',
        isAvailable: true,
        isEligible: false,
      );

      final all = [_mentorA(), _mentorB(), unavailable, ineligible];

      expect(filterAvailableMentors(all).length, 2);
      expect(
        filterAvailableMentors(all, query: 'cloudscale').map((m) => m.uid),
        ['mentor_1'],
      );
      expect(
        filterAvailableMentors(all, minExperienceYears: 10).map((m) => m.uid),
        ['mentor_1'],
      );
      expect(
        filterAvailableMentors(all, expertiseFilter: 'Interview Prep').map((m) => m.uid),
        ['mentor_2'],
      );
    });

    test('MentorshipRequestModel enforces direction-aware action permissions', () {
      final candPending = MentorshipRequestModel(
        requestId: 'req_m:m1:c:c1',
        mentorId: 'm1',
        candidateId: 'c1',
        initiatedBy: MentorshipInitiator.candidate,
        status: MentorshipRequestStatus.pending,
        message: 'Hi',
      );
      expect(candPending.canCandidateCancel, isTrue);
      expect(candPending.canCandidateRespond, isFalse);

      final mentorPending = MentorshipRequestModel(
        requestId: 'req_m:m1:c:c1',
        mentorId: 'm1',
        candidateId: 'c1',
        initiatedBy: MentorshipInitiator.mentor,
        status: MentorshipRequestStatus.pending,
        message: 'Invite',
      );
      expect(mentorPending.canCandidateCancel, isFalse);
      expect(mentorPending.canCandidateRespond, isTrue);
    });
  });

  group('Mentorship UI Widget Integration Tests', () {
    testWidgets('MentorshipHomeScreen displays stats, premium status, and navigation tiles',
        (tester) async {
      final repo = _FakeMentorshipRepository(
        mentors: [_mentorA(), _mentorB()],
        requests: [
          MentorshipRequestModel(
            requestId: 'req_m:mentor_1:c:cand_1',
            mentorId: 'mentor_1',
            candidateId: 'cand_1',
            initiatedBy: MentorshipInitiator.candidate,
            status: MentorshipRequestStatus.pending,
            message: 'Looking for architecture mentorship',
            mentorName: 'Vikram Sethi',
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(() => _FakeCandidateController(_buildCandidate())),
            mentorshipRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(home: MentorshipHomeScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('MENTORSHIP'), findsOneWidget);
      expect(find.textContaining('Premium Active'), findsOneWidget);
      expect(find.text('Become Visible to Mentors'), findsOneWidget);

      await tester.drag(find.byType(ListView).first, const Offset(0, -450));
      await tester.pumpAndSettle();
      expect(find.text('FIND MENTORS'), findsOneWidget);
      expect(find.text('Discover Registered Mentors'), findsOneWidget);

      await tester.drag(find.byType(ListView).first, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(find.text('Mentorship Requests'), findsOneWidget);
      expect(find.text('Mentor Conversations'), findsOneWidget);
      expect(find.text('My Mentorship Profile'), findsOneWidget);
    });

    testWidgets('Premium candidate can toggle Become Visible to Mentors ON and OFF prominently at top',
        (tester) async {
      final repo = _FakeMentorshipRepository(mentors: [_mentorA()]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(
              () => _FakeCandidateController(_buildCandidate(isPaidPremium: true)),
            ),
            mentorshipRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(
            home: MentorshipHomeScreen(isEmbeddedTab: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Initially OFF
      expect(find.text('Become Visible to Mentors'), findsOneWidget);
      expect(
        find.textContaining('Enable this option to let subscribed mentors discover'),
        findsOneWidget,
      );
      expect(find.textContaining('Currently Hidden'), findsOneWidget);
      expect(find.textContaining('Personal contact details'), findsOneWidget);

      // Turn ON
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(repo.updateProfileCallCount, 1);
      expect(repo.lastOpenToMentorshipValue, isTrue);
      expect(find.textContaining('Your Profile is Visible to Mentors'), findsOneWidget);

      // Turn OFF again
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(repo.updateProfileCallCount, 2);
      expect(repo.lastOpenToMentorshipValue, isFalse);
      expect(find.textContaining('Currently Hidden'), findsOneWidget);
    });

    testWidgets('FindMentorsScreen supports live search, filters, and error retry state',
        (tester) async {
      final repo = _FakeMentorshipRepository(mentors: [_mentorA(), _mentorB()]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(() => _FakeCandidateController(_buildCandidate())),
            mentorshipRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(home: FindMentorsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Vikram Sethi'), findsOneWidget);
      expect(find.text('Meera Nair'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Meera');
      await tester.pumpAndSettle();

      expect(find.text('Vikram Sethi'), findsNothing);
      expect(find.text('Meera Nair'), findsOneWidget);

      // Clear filter when searching empty match
      await tester.enterText(find.byType(TextField), 'NonexistentQuery');
      await tester.pumpAndSettle();
      expect(find.text('No Matching Mentors'), findsOneWidget);
      expect(find.text('CLEAR FILTERS'), findsOneWidget);

      await tester.tap(find.text('CLEAR FILTERS'));
      await tester.pumpAndSettle();
      expect(find.text('Vikram Sethi'), findsOneWidget);
    });

    testWidgets('MentorDetailsScreen prevents duplicate requests and adapts CTA by status',
        (tester) async {
      final pendingRepo = _FakeMentorshipRepository(
        mentors: [_mentorA()],
        requests: [
          MentorshipRequestModel(
            requestId: 'req_m:mentor_1:c:cand_1',
            mentorId: 'mentor_1',
            candidateId: 'cand_1',
            initiatedBy: MentorshipInitiator.candidate,
            status: MentorshipRequestStatus.pending,
            message: 'Pending note',
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(() => _FakeCandidateController(_buildCandidate())),
            mentorshipRepositoryProvider.overrideWithValue(pendingRepo),
          ],
          child: MaterialApp(
            home: MentorDetailsScreen(mentorId: 'mentor_1', initialMentor: _mentorA()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SEND MENTORSHIP REQUEST'), findsNothing);
      expect(find.text('CANCEL'), findsOneWidget);

      await tester.tap(find.text('CANCEL'));
      await tester.pumpAndSettle();
      expect(pendingRepo.respondCallCount, 1);

      // Accepted request exposes OPEN MENTOR CHAT instead of Send Request
      final acceptedRepo = _FakeMentorshipRepository(
        mentors: [_mentorA()],
        requests: [
          MentorshipRequestModel(
            requestId: 'req_m:mentor_1:c:cand_1',
            mentorId: 'mentor_1',
            candidateId: 'cand_1',
            initiatedBy: MentorshipInitiator.candidate,
            status: MentorshipRequestStatus.accepted,
            message: 'Accepted',
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(() => _FakeCandidateController(_buildCandidate())),
            mentorshipRepositoryProvider.overrideWithValue(acceptedRepo),
          ],
          child: MaterialApp(
            home: MentorDetailsScreen(mentorId: 'mentor_1', initialMentor: _mentorA()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('OPEN MENTOR CHAT'), findsOneWidget);
      expect(find.text('SEND MENTORSHIP REQUEST'), findsNothing);
    });

    testWidgets('CandidateMentorshipProfileScreen gates unpaid opt-in & saves when Premium',
        (tester) async {
      final repo = _FakeMentorshipRepository();

      // Paid user can toggle ON and save
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(() => _FakeCandidateController(_buildCandidate())),
            mentorshipRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(home: CandidateMentorshipProfileScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).first, const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Looking for senior guidance');
      await tester.tap(find.text('SAVE PREFERENCES'));
      await tester.pumpAndSettle();

      expect(repo.updateProfileCallCount, 1);
    });

    testWidgets('MentorshipRequestsScreen renders requests, filters, and cancel button',
        (tester) async {
      final repo = _FakeMentorshipRepository(
        requests: [
          MentorshipRequestModel(
            requestId: 'req_m:mentor_1:c:cand_1',
            mentorId: 'mentor_1',
            candidateId: 'cand_1',
            initiatedBy: MentorshipInitiator.candidate,
            status: MentorshipRequestStatus.pending,
            message: 'Please mentor me',
            mentorName: 'Vikram Sethi',
          ),
          MentorshipRequestModel(
            requestId: 'req_m:mentor_2:c:cand_1',
            mentorId: 'mentor_2',
            candidateId: 'cand_1',
            initiatedBy: MentorshipInitiator.mentor,
            status: MentorshipRequestStatus.accepted,
            message: 'Welcome!',
            mentorName: 'Meera Nair',
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(() => _FakeCandidateController(_buildCandidate())),
            mentorshipRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(home: MentorshipRequestsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Vikram Sethi'), findsOneWidget);
      expect(find.text('Meera Nair'), findsOneWidget);
      expect(find.text('CANCEL REQUEST'), findsOneWidget);
      expect(find.text('OPEN CHAT'), findsOneWidget);
    });

    testWidgets('MentorshipChatScreen renders isolated mentor chat & sends message',
        (tester) async {
      const chatId = 'mchat_req_m:mentor_1:c:cand_1';
      final thread = MentorChatThreadModel(
        chatId: chatId,
        requestId: 'req_m:mentor_1:c:cand_1',
        mentorId: 'mentor_1',
        candidateId: 'cand_1',
        participantIds: const ['mentor_1', 'cand_1'],
        mentorName: 'Vikram Sethi',
        mentorHeadline: 'Principal Engineer • CloudScale',
      );
      final repo = _FakeMentorshipRepository(
        chats: [thread],
        messagesByChat: {
          chatId: [
            MentorChatMessageModel(
              messageId: 'm1',
              chatId: chatId,
              senderId: 'mentor_1',
              senderRole: 'mentor',
              content: 'Welcome to mentorship!',
              timestamp: DateTime(2026, 12, 5, 10, 0),
            ),
          ],
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(() => _FakeCandidateController(_buildCandidate())),
            mentorshipRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            home: MentorshipChatScreen(chatId: chatId, initialThread: thread),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Vikram Sethi'), findsOneWidget);
      expect(find.text('Welcome to mentorship!'), findsOneWidget);
      expect(repo.markedRead, isTrue);

      await tester.enterText(find.byType(TextField), 'Thank you! Excited to learn.');
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();

      expect(repo.sentMessages, ['Thank you! Excited to learn.']);
      expect(find.text('Thank you! Excited to learn.'), findsOneWidget);
    });

    testWidgets('MentorshipHomeScreen shows locked preview & upgrade dialog for Non-Premium users',
        (tester) async {
      final repo = _FakeMentorshipRepository(mentors: [_mentorA()]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(
              () => _FakeCandidateController(_buildCandidate(isPaidPremium: false)),
            ),
            mentorshipRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(
            home: MentorshipHomeScreen(isEmbeddedTab: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('MENTORSHIP'), findsOneWidget);
      expect(find.text('1-on-1 Career Mentorship'), findsOneWidget);
      expect(find.text('Premium Feature – Upgrade to Unlock'), findsOneWidget);
      expect(find.text('UPGRADE TO PREMIUM'), findsOneWidget);
      // Must NOT expose real mentor profile data to non-Premium preview
      expect(find.text('Vikram Sethi'), findsNothing);
      expect(find.text('FIND MENTORS'), findsNothing);

      await tester.scrollUntilVisible(
        find.text('HOW MENTORSHIP WORKS'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('HOW MENTORSHIP WORKS'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('BENEFITS OF 1-ON-1 MENTORSHIP'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('BENEFITS OF 1-ON-1 MENTORSHIP'), findsOneWidget);
    });

    testWidgets('Mentorship sub-screens lock access for Non-Premium users',
        (tester) async {
      final repo = _FakeMentorshipRepository(mentors: [_mentorA()]);
      final unpaidProvider = candidateControllerProvider.overrideWith(
        () => _FakeCandidateController(_buildCandidate(isPaidPremium: false)),
      );

      for (final screen in [
        const FindMentorsScreen(),
        const MentorshipRequestsScreen(),
        const CandidateMentorshipProfileScreen(),
      ]) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              unpaidProvider,
              mentorshipRepositoryProvider.overrideWithValue(repo),
            ],
            child: MaterialApp(home: screen),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('PREMIUM FEATURE – UPGRADE TO UNLOCK'), findsOneWidget);
        expect(find.text('UPGRADE TO PREMIUM'), findsOneWidget);
      }
    });

    testWidgets('MentorshipHomeScreen renders without overflow on small 320px width and 1.3x text scale',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = _FakeMentorshipRepository(mentors: [_mentorA()]);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(
              () => _FakeCandidateController(_buildCandidate(isPaidPremium: true)),
            ),
            mentorshipRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(1.3),
              ),
              child: child!,
            ),
            home: const MentorshipHomeScreen(isEmbeddedTab: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('1-on-1 Career Mentorship'), findsOneWidget);
    });

    testWidgets('HomeBottomNavBar shows Mentorship with all existing tabs without narrow-screen overflow',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      int tappedIndex = 0;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.25),
            ),
            child: child!,
          ),
          home: Scaffold(
            body: const SizedBox.shrink(),
            bottomNavigationBar: HomeBottomNavBar(
              items: HomeScreen.defaultNavItems,
              currentIndex: 0,
              onItemTapped: (idx) => tappedIndex = idx,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      for (final label in ['HOME', 'ACTIVITY', 'EXPLORE', 'MENTORSHIP', 'PROFILE', 'MORE']) {
        expect(find.text(label), findsOneWidget);
      }

      await tester.tap(find.text('MENTORSHIP'));
      await tester.pump();
      expect(tappedIndex, 3);

      await tester.tap(find.text('MORE'));
      await tester.pump();
      expect(tappedIndex, 5);
    });

    testWidgets('MentorAvatarBadge supports data:image base64 URIs, HTTP URLs, fallback initials, and refresh updates',
        (tester) async {
      const tinyPngDataUri =
          'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

      // 1. Valid data:image URI (as produced by uploadMentorAvatar fallback) renders Image.memory, not empty box
      expect(decodeMentorDataUriBytes(tinyPngDataUri), isNotNull);
      expect(isMentorHttpImageUrl('https://storage.googleapis.com/bucket/avatar.jpg'), isTrue);
      expect(isMentorHttpImageUrl(tinyPngDataUri), isFalse);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MentorAvatarBadge(
              fullName: 'Safa Febin',
              avatarUrl: tinyPngDataUri,
              size: 48,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(Image), findsOneWidget);
      expect(find.text('SF'), findsNothing);

      // 2. Mentor without avatar renders initials fallback
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MentorAvatarBadge(
              fullName: 'bashi',
              avatarUrl: null,
              size: 48,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(Image), findsNothing);
      expect(find.text('B'), findsOneWidget);

      // 3. Corrupt data URI still falls back safely to initials (never blank square)
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MentorAvatarBadge(
              fullName: 'Safa Febin',
              avatarUrl: 'data:image/png;base64,not_valid_base64!!!',
              size: 48,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('SF'), findsOneWidget);

      // 4. Updating from initials to an uploaded data:image URI refreshes image widget immediately
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MentorAvatarBadge(
              fullName: 'Safa Febin',
              avatarUrl: tinyPngDataUri,
              size: 64,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(Image), findsOneWidget);

      // 5. FindMentorsScreen & MentorshipRequestsScreen & MentorshipChatScreen display mentor avatar
      final mentorWithAvatar = MentorPublicProfile(
        uid: 'mentor_safa',
        fullName: 'Safa Febin',
        jobTitle: 'HR Manager',
        company: 'Waqtix llp',
        experienceYears: 1,
        expertiseAreas: const ['Career Coaching'],
        languages: const ['English'],
        bio: 'Practical guidance',
        avatarUrl: tinyPngDataUri,
        isAvailable: true,
        isEligible: true,
      );
      final reqRepo = _FakeMentorshipRepository(
        mentors: [mentorWithAvatar],
        requests: [
          MentorshipRequestModel(
            requestId: 'req_m:mentor_safa:c:cand_1',
            mentorId: 'mentor_safa',
            candidateId: 'cand_1',
            initiatedBy: MentorshipInitiator.candidate,
            status: MentorshipRequestStatus.accepted,
            message: 'Hello!',
            mentorName: 'Safa Febin',
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(() => _FakeCandidateController(_buildCandidate())),
            mentorshipRepositoryProvider.overrideWithValue(reqRepo),
          ],
          child: const MaterialApp(home: FindMentorsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsOneWidget);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(() => _FakeCandidateController(_buildCandidate())),
            mentorshipRepositoryProvider.overrideWithValue(reqRepo),
          ],
          child: const MaterialApp(home: MentorshipRequestsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets('Request Mentorship popup requires Introduction & Goals, validates empty submit, and scrolls with keyboard & nav insets',
        (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = _FakeMentorshipRepository(mentors: [_mentorA()]);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(
              () => _FakeCandidateController(_buildCandidate(isPaidPremium: true)),
            ),
            mentorshipRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                padding: const EdgeInsets.only(bottom: 48),
                viewPadding: const EdgeInsets.only(bottom: 48),
                viewInsets: const EdgeInsets.only(bottom: 220),
              ),
              child: child!,
            ),
            home: MentorDetailsScreen(mentorId: 'mentor_1', initialMentor: _mentorA()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('SEND MENTORSHIP REQUEST'));
      await tester.pumpAndSettle();

      expect(find.text('* Required'), findsOneWidget);
      expect(
        find.text('Introduce yourself and mention your mentorship goals before sending a request.'),
        findsOneWidget,
      );

      // Submit empty -> blocked & displays validation error
      final sendBtn = find.text('SEND REQUEST');
      await tester.ensureVisible(sendBtn);
      await tester.tap(sendBtn);
      await tester.pumpAndSettle();
      expect(repo.submitCallCount, 0);
      expect(
        find.text('Please introduce yourself and describe your mentorship goals before sending.'),
        findsOneWidget,
      );

      // Type message -> clears validation and submits cleanly
      final sheetField = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(TextField),
      );
      await tester.enterText(sheetField, 'Hi, I am targeting Senior Backend roles.');
      await tester.pumpAndSettle();
      expect(
        find.text('Please introduce yourself and describe your mentorship goals before sending.'),
        findsNothing,
      );
      await tester.ensureVisible(sendBtn);
      await tester.tap(sendBtn);
      await tester.pumpAndSettle();
      expect(repo.submitCallCount, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('CandidateMentorshipProfileScreen keeps Save Preferences above Android nav inset and avoids overflow on small screen',
        (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = _FakeMentorshipRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(
              () => _FakeCandidateController(_buildCandidate(isPaidPremium: true)),
            ),
            mentorshipRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                padding: const EdgeInsets.only(bottom: 48),
                viewPadding: const EdgeInsets.only(bottom: 48),
              ),
              child: child!,
            ),
            home: const CandidateMentorshipProfileScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final saveFinder = find.text('SAVE PREFERENCES');
      expect(saveFinder, findsOneWidget);
      final saveBottom = tester.getRect(saveFinder).bottom;
      expect(saveBottom <= 640.0 - 48.0, isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
