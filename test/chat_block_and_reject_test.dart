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
import 'package:talentbay_candidate/features/home/views/invitations_screen.dart';
import 'package:talentbay_candidate/features/jobs/models/job_application_model.dart';
import 'package:talentbay_candidate/features/jobs/models/job_model.dart';
import 'package:talentbay_candidate/features/jobs/repositories/job_repository.dart';
import 'package:talentbay_candidate/features/jobs/views/job_details_screen.dart';
import 'package:talentbay_candidate/features/mentorship/controllers/mentorship_controller.dart';
import 'package:talentbay_candidate/features/mentorship/models/mentorship_models.dart';
import 'package:talentbay_candidate/features/mentorship/repositories/mentorship_repository.dart';
import 'package:talentbay_candidate/features/mentorship/views/mentor_details_screen.dart';
import 'package:talentbay_candidate/features/mentorship/views/mentorship_chat_screen.dart';
import 'package:talentbay_candidate/features/mentorship/views/mentorship_requests_screen.dart';

class _FakeCandidateController extends CandidateController {
  final CandidateModel _candidate;
  _FakeCandidateController(this._candidate);

  @override
  Stream<CandidateModel?> build() => Stream.value(_candidate);
}

class _MutableChatRepository implements ChatRepository {
  ChatModel _chat;
  final List<MessageModel> _messages;
  final _chatCtrl = StreamController<ChatModel?>.broadcast();
  final _msgsCtrl = StreamController<List<MessageModel>>.broadcast();
  final List<String> sentMessages = [];

  _MutableChatRepository({
    required ChatModel initialChat,
    required List<MessageModel> initialMessages,
  })  : _chat = initialChat,
        _messages = List<MessageModel>.from(initialMessages);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Stream<ChatModel?> watchChat(String chatId) async* {
    yield _chat;
    yield* _chatCtrl.stream;
  }

  @override
  Stream<List<MessageModel>> getMessages(String chatId) async* {
    yield List<MessageModel>.unmodifiable(_messages);
    yield* _msgsCtrl.stream;
  }

  @override
  Future<void> markAsRead(String chatId, String userId) async {}

  @override
  Future<void> blockUser({
    required String chatId,
    required String userId,
  }) async {
    final nextBlockedBy = <String>{..._chat.blockedBy, userId}.toList();
    _chat = ChatModel(
      id: _chat.id,
      jobId: _chat.jobId,
      candidateId: _chat.candidateId,
      recruiterId: _chat.recruiterId,
      lastMessage: _chat.lastMessage,
      lastMessageTime: _chat.lastMessageTime,
      participantIds: _chat.participantIds,
      blockedBy: nextBlockedBy,
      isBlocked: true,
      blockedAt: DateTime.now(),
    );
    _chatCtrl.add(_chat);
  }

  @override
  Future<void> unblockUser({
    required String chatId,
    required String userId,
  }) async {
    final nextBlockedBy = _chat.blockedBy.where((id) => id != userId).toList();
    _chat = ChatModel(
      id: _chat.id,
      jobId: _chat.jobId,
      candidateId: _chat.candidateId,
      recruiterId: _chat.recruiterId,
      lastMessage: _chat.lastMessage,
      lastMessageTime: _chat.lastMessageTime,
      participantIds: _chat.participantIds,
      blockedBy: nextBlockedBy,
      isBlocked: nextBlockedBy.isNotEmpty,
      blockedAt: nextBlockedBy.isEmpty ? null : _chat.blockedAt,
    );
    _chatCtrl.add(_chat);
  }

  @override
  Future<void> sendMessage({
    required String chatId,
    required String senderId,
    required String content,
    String? receiverId,
  }) async {
    if (_chat.hasAnyBlock) {
      throw StateError('Messaging is disabled because this conversation is blocked.');
    }
    sentMessages.add(content);
  }
}

class _MutableMentorshipRepository implements MentorshipRepositoryBase {
  List<MentorPublicProfile> mentors;
  List<MentorshipRequestModel> requests;
  MentorChatThreadModel? thread;
  final Map<String, List<MentorChatMessageModel>> messagesByChat;
  final _requestsCtrl = StreamController<List<MentorshipRequestModel>>.broadcast();
  final _chatsCtrl = StreamController<List<MentorChatThreadModel>>.broadcast();
  final _threadCtrl = StreamController<MentorChatThreadModel?>.broadcast();
  final _msgsCtrl = StreamController<List<MentorChatMessageModel>>.broadcast();
  String? lastRespondedStatus;
  int unblockCallCount = 0;

  _MutableMentorshipRepository({
    this.mentors = const [],
    this.requests = const [],
    this.thread,
    Map<String, List<MentorChatMessageModel>>? messagesByChat,
  }) : messagesByChat = messagesByChat ?? {};

  @override
  Future<List<MentorPublicProfile>> fetchAvailableMentors() async => mentors;

  @override
  Future<String?> fetchMentorAvatarUrl(String mentorId) async => null;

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
    if (thread != null && thread!.hasAnyBlock) {
      throw StateError('Blocked mentor');
    }
    return buildMentorRequestId(mentorId, candidateId);
  }

  @override
  Future<String?> respondToRequest({
    required String requestId,
    required MentorshipRequestStatus status,
  }) async {
    lastRespondedStatus = status.name;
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
    return null;
  }

  @override
  Future<void> updateCandidateMentorshipProfile({
    required bool openToMentorship,
    required String mentorshipGoals,
    required List<String> guidanceAreas,
  }) async {}

  @override
  Stream<List<MentorChatThreadModel>> watchCandidateChats(String candidateId) async* {
    yield thread != null ? [thread!] : const [];
    yield* _chatsCtrl.stream;
  }

  @override
  Future<MentorChatThreadModel?> getChatById(String chatId) async => thread;

  @override
  Stream<MentorChatThreadModel?> watchChatById(String chatId) async* {
    yield thread;
    yield* _threadCtrl.stream;
  }

  @override
  Stream<List<MentorChatMessageModel>> watchMessages(String chatId) async* {
    yield messagesByChat[chatId] ?? const [];
    yield* _msgsCtrl.stream;
  }

  @override
  Future<void> blockUser({
    required String chatId,
    required String userId,
  }) async {
    if (thread == null) return;
    final nextBlockedBy = <String>{...thread!.blockedBy, userId}.toList();
    thread = MentorChatThreadModel(
      chatId: thread!.chatId,
      requestId: thread!.requestId,
      mentorId: thread!.mentorId,
      candidateId: thread!.candidateId,
      participantIds: thread!.participantIds,
      mentorName: thread!.mentorName,
      mentorHeadline: thread!.mentorHeadline,
      candidateName: thread!.candidateName,
      blockedBy: nextBlockedBy,
      isBlocked: true,
      blockedAt: DateTime.now(),
    );
    _threadCtrl.add(thread);
    _chatsCtrl.add([thread!]);
  }

  @override
  Future<void> unblockUser({
    required String chatId,
    required String userId,
  }) async {
    unblockCallCount++;
    if (thread == null) return;
    final nextBlockedBy = thread!.blockedBy.where((id) => id != userId).toList();
    thread = MentorChatThreadModel(
      chatId: thread!.chatId,
      requestId: thread!.requestId,
      mentorId: thread!.mentorId,
      candidateId: thread!.candidateId,
      participantIds: thread!.participantIds,
      mentorName: thread!.mentorName,
      mentorHeadline: thread!.mentorHeadline,
      candidateName: thread!.candidateName,
      blockedBy: nextBlockedBy,
      isBlocked: nextBlockedBy.isNotEmpty,
      blockedAt: nextBlockedBy.isEmpty ? null : thread!.blockedAt,
    );
    _threadCtrl.add(thread);
    _chatsCtrl.add([thread!]);
  }

  @override
  Future<void> sendMessage({
    required String chatId,
    required String senderId,
    required String content,
  }) async {
    if (thread != null && thread!.hasAnyBlock) {
      throw StateError('This mentorship conversation is blocked.');
    }
  }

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

class _MutableJobRepository implements JobRepository {
  JobApplicationModel _invite;
  final JobModel _job;
  final _appsCtrl = StreamController<List<JobApplicationModel>>.broadcast();
  final _singleAppCtrl = StreamController<JobApplicationModel?>.broadcast();
  final List<String> rejectedIds = [];

  _MutableJobRepository({
    required JobApplicationModel invite,
    required JobModel job,
  })  : _invite = invite,
        _job = job;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Stream<List<JobApplicationModel>> getInvites(String candidateId) async* {
    yield _invite.applicationStatus == 'invited' ? [_invite] : const [];
    yield* _appsCtrl.stream;
  }

  @override
  Stream<List<JobApplicationModel>> getCandidateApplications(String candidateId) =>
      Stream.value([_invite]);

  @override
  Stream<List<JobModel>> getJobsStream() => Stream.value([_job]);

  @override
  Stream<JobApplicationModel?> getApplicationStatus(String jobId, String candidateId) async* {
    yield _invite;
    yield* _singleAppCtrl.stream;
  }

  @override
  Future<JobModel?> getJob(String jobId) async => _job;

  @override
  Future<void> declineInvitation(String applicationId) async {
    rejectedIds.add(applicationId);
    _invite = _invite.copyWith(applicationStatus: 'rejected');
    _appsCtrl.add(const []);
    _singleAppCtrl.add(_invite);
  }

  @override
  Future<void> rejectInvitation(String applicationId) =>
      declineInvitation(applicationId);
}

CandidateModel _buildPremiumCandidate() => CandidateModel(
      uid: 'cand_1',
      email: 'cand@example.com',
      firstName: 'Asha',
      lastName: 'Verma',
      designation: 'Flutter Engineer',
      createdAt: DateTime(2026, 1, 1),
      lastUpdated: DateTime(2026, 12, 1),
      isPremium: true,
      subscriptionPlanId: '1_month',
      subscriptionStatus: 'active',
      subscriptionExpiryDate: DateTime.now().add(const Duration(days: 20)),
    );

JobModel _buildJob() => JobModel(
      jobId: 'job_1',
      companyId: 'comp_1',
      recruiterId: 'rec_1',
      roleId: 'role_1',
      roleName: 'Mobile Developer',
      designationId: 'desig_1',
      designationName: 'Senior Engineer',
      experienceLevel: 'Mid-Level',
      employmentType: 'Full-Time',
      workMode: 'Remote',
      jobLocation: JobLocation(city: 'Bengaluru', state: 'KA', country: 'India'),
      vacancies: 1,
      experienceRequired: JobExperienceRequired(minYears: 2, maxYears: 5),
      salary: JobSalary(min: 1000000, max: 1500000, currency: 'INR', type: 'CTC'),
      skillsRequired: const ['Flutter'],
      mustHaveSkills: const ['Dart'],
      niceToHaveSkills: const [],
      jobDescription: 'Build mobile apps.',
      responsibilities: const ['Write Flutter code'],
      requirements: const ['3 years Dart'],
      interviewProcess: const ['Tech Round'],
      status: 'active',
      visibility: 'public',
      postedAt: DateTime(2026, 12, 1),
      expiresAt: DateTime(2027, 1, 1),
      companyName: 'WaqtiX LLP',
    );

void main() {
  testWidgets(
    'Recruiter ChatScreen supports Block & Unblock while preserving history and without Accept/Reject banner',
    (tester) async {
      final candidate = _buildPremiumCandidate();
      final repo = _MutableChatRepository(
        initialChat: ChatModel(
          id: 'chat_1',
          jobId: 'job_1',
          candidateId: candidate.uid,
          recruiterId: 'rec_1',
          lastMessage: EncryptionHelper.encryptMessage('Hello from recruiter'),
          lastMessageTime: DateTime(2026, 12, 8, 10, 0),
          participantIds: [candidate.uid, 'rec_1'],
        ),
        initialMessages: [
          MessageModel(
            id: 'msg_1',
            senderId: 'rec_1',
            content: EncryptionHelper.encryptMessage('Hello from recruiter'),
            timestamp: DateTime(2026, 12, 8, 10, 0),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(
              () => _FakeCandidateController(candidate),
            ),
            chatRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(
            home: ChatScreen(
              chatId: 'chat_1',
              jobTitle: 'Mobile Developer',
              companyName: 'WaqtiX LLP',
              recipientName: 'Safa Recruiter',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // History visible, composer active, no Accept/Reject UI on regular recruiter chat
      expect(find.text('Hello from recruiter'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('REJECT'), findsNothing);

      // Open overflow menu -> Block User
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      expect(find.text('Block User'), findsOneWidget);
      await tester.tap(find.text('Block User'));
      await tester.pumpAndSettle();

      // Confirm dialog -> Block
      expect(find.text('Block user?'), findsOneWidget);
      await tester.tap(find.text('Block'));
      await tester.pumpAndSettle();

      // Blocked banner appears, composer disappears, history stays visible
      expect(find.text('You blocked this user. Unblock to send messages.'), findsOneWidget);
      expect(find.text('UNBLOCK'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Hello from recruiter'), findsOneWidget);

      // Wait for SnackBar toast to clear, then Unblock from banner
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.text('UNBLOCK'));
      await tester.pumpAndSettle();
      expect(find.text('Unblock user?'), findsOneWidget);
      await tester.tap(find.text('Unblock'));
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('You blocked this user. Unblock to send messages.'), findsNothing);
    },
  );

  testWidgets(
    'Recruiter ChatScreen disables composer when blocked by recruiter without offering Unblock',
    (tester) async {
      final candidate = _buildPremiumCandidate();
      final repo = _MutableChatRepository(
        initialChat: ChatModel(
          id: 'chat_2',
          jobId: 'job_1',
          candidateId: candidate.uid,
          recruiterId: 'rec_1',
          lastMessage: '',
          lastMessageTime: DateTime(2026, 12, 8, 10, 0),
          participantIds: [candidate.uid, 'rec_1'],
          blockedBy: const ['rec_1'],
          isBlocked: true,
        ),
        initialMessages: [
          MessageModel(
            id: 'msg_1',
            senderId: 'rec_1',
            content: EncryptionHelper.encryptMessage('Prior discussion'),
            timestamp: DateTime(2026, 12, 8, 10, 0),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(
              () => _FakeCandidateController(candidate),
            ),
            chatRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(
            home: ChatScreen(
              chatId: 'chat_2',
              jobTitle: 'Mobile Developer',
              companyName: 'WaqtiX LLP',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Prior discussion'), findsOneWidget);
      expect(find.text('You have been blocked. Messaging is disabled.'), findsOneWidget);
      expect(find.text('UNBLOCK'), findsNothing);
      expect(find.byType(TextField), findsNothing);
    },
  );

  testWidgets(
    'MentorshipChatScreen blocks & unblocks mentor cleanly while preserving history',
    (tester) async {
      final candidate = _buildPremiumCandidate();
      const chatId = 'mchat_req_m:m_1:c:cand_1';
      final repo = _MutableMentorshipRepository(
        thread: MentorChatThreadModel(
          chatId: chatId,
          requestId: 'req_m:m_1:c:cand_1',
          mentorId: 'm_1',
          candidateId: candidate.uid,
          participantIds: ['m_1', candidate.uid],
          mentorName: 'Anita Rao',
        ),
        messagesByChat: {
          chatId: [
            MentorChatMessageModel(
              messageId: 'mm_1',
              chatId: chatId,
              senderId: 'm_1',
              senderRole: 'mentor',
              content: 'Welcome to mentorship!',
              timestamp: DateTime(2026, 12, 8, 9, 0),
            ),
          ],
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(
              () => _FakeCandidateController(candidate),
            ),
            mentorshipRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(
            home: MentorshipChatScreen(chatId: chatId),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Welcome to mentorship!'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Block User'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Block'));
      await tester.pumpAndSettle();

      expect(
        find.text('You blocked this mentor. Unblock to message or send mentorship requests.'),
        findsOneWidget,
      );
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Welcome to mentorship!'), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.text('UNBLOCK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unblock'));
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsOneWidget);
    },
  );

  testWidgets(
    'MentorDetailsScreen hides Send Request when mentor is blocked and allows Unblock',
    (tester) async {
      final candidate = _buildPremiumCandidate();
      const chatId = 'mchat_req_m:m_1:c:cand_1';
      final mentor = MentorPublicProfile(
        uid: 'm_1',
        fullName: 'Anita Rao',
        jobTitle: 'Staff Engineer',
        company: 'Acme',
        experienceYears: 8,
        expertiseAreas: const ['Architecture'],
        languages: const ['English'],
        bio: 'Helping engineers grow.',
        isAvailable: true,
      );
      final repo = _MutableMentorshipRepository(
        mentors: [mentor],
        thread: MentorChatThreadModel(
          chatId: chatId,
          requestId: 'req_m:m_1:c:cand_1',
          mentorId: 'm_1',
          candidateId: candidate.uid,
          participantIds: ['m_1', candidate.uid],
          mentorName: 'Anita Rao',
          blockedBy: [candidate.uid],
          isBlocked: true,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(
              () => _FakeCandidateController(candidate),
            ),
            mentorshipRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            home: MentorDetailsScreen(mentorId: 'm_1', initialMentor: mentor),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SEND MENTORSHIP REQUEST'), findsNothing);
      expect(
        find.text('You blocked this mentor. Unblock to send requests.'),
        findsOneWidget,
      );
      expect(find.text('UNBLOCK MENTOR'), findsOneWidget);

      await tester.tap(find.text('UNBLOCK MENTOR'));
      await tester.pumpAndSettle();
      expect(repo.unblockCallCount, 1);
      expect(find.text('SEND MENTORSHIP REQUEST'), findsOneWidget);
    },
  );

  testWidgets(
    'MentorshipRequestsScreen exposes REJECT button on pending mentor invite and updates status',
    (tester) async {
      final candidate = _buildPremiumCandidate();
      final repo = _MutableMentorshipRepository(
        requests: [
          MentorshipRequestModel(
            requestId: 'req_m:m_1:c:cand_1',
            mentorId: 'm_1',
            candidateId: candidate.uid,
            initiatedBy: MentorshipInitiator.mentor,
            status: MentorshipRequestStatus.pending,
            message: 'Happy to guide you on Flutter architecture.',
            mentorName: 'Anita Rao',
            mentorHeadline: 'Staff Engineer at Acme',
            createdAt: DateTime(2026, 12, 8),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(
              () => _FakeCandidateController(candidate),
            ),
            mentorshipRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(
            home: MentorshipRequestsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ACCEPT'), findsOneWidget);
      expect(find.text('REJECT'), findsOneWidget);

      await tester.tap(find.text('REJECT'));
      await tester.pumpAndSettle();

      expect(repo.lastRespondedStatus, 'declined');
      // Pending filter should now exclude the rejected invite
      expect(find.text('REJECT'), findsNothing);
    },
  );

  testWidgets(
    'InvitationsScreen and JobDetailsScreen support REJECT on pending Recruiter invitations',
    (tester) async {
      final candidate = _buildPremiumCandidate();
      final job = _buildJob();
      final invite = JobApplicationModel(
        applicationId: 'app_inv_1',
        jobId: job.jobId,
        companyId: job.companyId,
        candidateId: candidate.uid,
        resumeUrl: 'https://example.com/cv.pdf',
        coverLetter: '',
        applicationStatus: 'invited',
        appliedAt: DateTime(2026, 12, 8),
        source: 'invitation',
      );
      final jobRepo = _MutableJobRepository(invite: invite, job: job);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(
              () => _FakeCandidateController(candidate),
            ),
            jobRepositoryProvider.overrideWithValue(jobRepo),
          ],
          child: const MaterialApp(home: InvitationsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('REJECT'), findsOneWidget);
      await tester.tap(find.text('REJECT'));
      await tester.pumpAndSettle();

      expect(jobRepo.rejectedIds, contains('app_inv_1'));
      expect(find.text('NO INVITATIONS YET'), findsOneWidget);

      // Verify JobDetailsScreen also shows REJECT when applicationStatus == 'invited'
      final jobRepo2 = _MutableJobRepository(invite: invite, job: job);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            candidateControllerProvider.overrideWith(
              () => _FakeCandidateController(candidate),
            ),
            jobRepositoryProvider.overrideWithValue(jobRepo2),
          ],
          child: MaterialApp(
            home: JobDetailsScreen(jobId: job.jobId, job: job),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ACCEPT & APPLY'), findsOneWidget);
      expect(find.text('REJECT'), findsOneWidget);

      await tester.tap(find.text('REJECT'));
      await tester.pumpAndSettle();
      expect(jobRepo2.rejectedIds, contains('app_inv_1'));
      expect(find.text('REJECT'), findsNothing);
    },
  );
}
