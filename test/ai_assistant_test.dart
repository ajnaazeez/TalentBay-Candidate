import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:talentbay_candidate/core/theme/app_theme.dart';
import 'package:talentbay_candidate/features/ai_assistant/models/ai_assistant_models.dart';
import 'package:talentbay_candidate/features/ai_assistant/services/ai_assistant_service.dart';
import 'package:talentbay_candidate/features/ai_assistant/services/tara_voice_service.dart';
import 'package:talentbay_candidate/features/ai_assistant/views/ai_assistant_screen.dart';

class FakeAiAssistantService extends AiAssistantService {
  List<AiAssistantMessage> historyToReturn;
  List<SupportTicketModel> ticketsToReturn;
  String? lastQuickActionId;
  String? lastMessageSent;
  String? lastTicketCategory;
  String? lastTicketDescription;
  int createTicketCallCount = 0;
  Completer<SupportTicketModel>? pendingTicketCompleter;
  bool shouldThrowOnSend = false;

  FakeAiAssistantService({
    this.historyToReturn = const [],
    this.ticketsToReturn = const [],
  });

  @override
  Future<List<AiAssistantMessage>> fetchHistory({int limit = 30}) async {
    return historyToReturn;
  }

  @override
  Future<({AiAssistantMessage userMessage, AiAssistantMessage assistantMessage})>
      sendMessage({
    required String message,
    String? quickActionId,
  }) async {
    lastMessageSent = message;
    lastQuickActionId = quickActionId;

    if (shouldThrowOnSend) {
      throw Exception('Simulated send failure');
    }

    final userMsg = AiAssistantMessage(
      messageId: 'u_${DateTime.now().microsecondsSinceEpoch}',
      sender: 'user',
      text: message,
      createdAt: DateTime(2026, 12, 20, 11, 0),
    );

    if (quickActionId == 'find_jobs' || message.toLowerCase().contains('flutter')) {
      return (
        userMessage: userMsg,
        assistantMessage: AiAssistantMessage(
          messageId: 'a_jobs',
          sender: 'assistant',
          text: 'Here is 1 active job matching your search.',
          intent: 'job_discovery',
          createdAt: DateTime(2026, 12, 20, 11, 1),
          jobs: const [
            AssistantJobResult(
              jobId: 'job_kochi_1',
              title: 'Flutter Developer',
              companyName: 'Kochi Tech Labs',
              location: 'Kochi, Kerala, India',
              employmentType: 'Full-Time',
              workMode: 'Hybrid',
              experienceRange: '1-3 yrs',
              salarySummary: '6 - 9 LPA (CTC)',
              skills: ['Flutter', 'Dart'],
              matchReasons: ['Matches your search keywords'],
            ),
          ],
        ),
      );
    }

    if (quickActionId == 'my_applications') {
      return (
        userMessage: userMsg,
        assistantMessage: AiAssistantMessage(
          messageId: 'a_apps',
          sender: 'assistant',
          text: 'You have 1 verified job application (1 shortlisted).',
          intent: 'application_tracking',
          createdAt: DateTime(2026, 12, 20, 11, 2),
          applications: [
            AssistantApplicationResult(
              applicationId: 'app_1',
              jobId: 'job_kochi_1',
              jobTitle: 'Flutter Developer',
              companyName: 'Kochi Tech Labs',
              status: 'shortlisted',
              appliedAt: DateTime(2026, 12, 15),
            ),
          ],
        ),
      );
    }

    return (
      userMessage: userMsg,
      assistantMessage: AiAssistantMessage(
        messageId: 'a_support',
        sender: 'assistant',
        text: 'Try verifying your network connection and resending OTP after 60s.',
        intent: 'technical_support',
        createdAt: DateTime(2026, 12, 20, 11, 3),
        suggestResolutionCheck: true,
        suggestedTicketCategory: 'Login / Authentication',
      ),
    );
  }

  @override
  Future<void> clearHistory() async {
    historyToReturn = const [];
  }

  @override
  Future<SupportTicketModel> createSupportTicket({
    required String category,
    String? subject,
    required String description,
    String? conversationSummary,
  }) async {
    createTicketCallCount += 1;
    lastTicketCategory = category;
    lastTicketDescription = description;
    if (pendingTicketCompleter != null) {
      return pendingTicketCompleter!.future;
    }

    final created = SupportTicketModel(
      ticketId: 't_1',
      ticketRef: 'TB-20261220-AB12CD',
      uid: 'cand_1',
      role: 'candidate',
      platform: 'Candidate App',
      category: category,
      subject: kSupportTicketCategories[category] ?? category,
      description: description,
      conversationSummary: conversationSummary ?? '',
      status: 'open',
      replies: [
        SupportTicketReply(
          replyId: 'r_1',
          senderRole: 'support',
          senderName: 'TalentBay Admin',
          message: 'We are reviewing your OTP issue.',
          createdAt: DateTime(2026, 12, 20, 12, 0),
        ),
      ],
      createdAt: DateTime(2026, 12, 20, 11, 30),
      updatedAt: DateTime(2026, 12, 20, 11, 30),
    );
    ticketsToReturn = [created, ...ticketsToReturn];
    return created;
  }

  @override
  Future<List<SupportTicketModel>> fetchMySupportTickets() async {
    return ticketsToReturn;
  }
}

Widget _buildTestRouterApp(FakeAiAssistantService fakeService) {
  final router = GoRouter(
    initialLocation: '/ai-assistant',
    routes: [
      GoRoute(
        path: '/ai-assistant',
        builder: (_, _) => const AiAssistantScreen(),
      ),
      GoRoute(
        path: '/job/:jobId',
        builder: (_, state) => Scaffold(
          body: Center(
            child: Text('Job Details Screen: ${state.pathParameters['jobId']}'),
          ),
        ),
      ),
    ],
  );

  return ProviderScope(
    overrides: [
      aiAssistantServiceProvider.overrideWithValue(fakeService),
    ],
    child: MaterialApp.router(
      theme: AppTheme.darkTheme,
      routerConfig: router,
    ),
  );
}

void main() {
  test('contains exact 12 standardized Issue Type options', () {
    expect(kSupportTicketCategories.values.toList(), const [
      'Login / Authentication',
      'Profile',
      'Job Search / Recommendations',
      'Job Application',
      'Tara',
      'AI CV',
      'Subscription / Payment',
      'AI Skill Assessment',
      'Mentorship',
      'Chat / Messaging',
      'Technical / App Error',
      'Other',
    ]);
  });

  testWidgets('displays welcome message and quick actions without overflow on narrow mobile', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final fakeService = FakeAiAssistantService();
    await tester.pumpWidget(_buildTestRouterApp(fakeService));
    await tester.pumpAndSettle();

    expect(find.text('Tara'), findsOneWidget);
    expect(find.text(kAiAssistantWelcomeMessage), findsOneWidget);
    expect(find.text('Find Jobs'), findsOneWidget);
    expect(find.text('Recommended Jobs'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('My Applications'),
      200.0,
      scrollable: find.descendant(
        of: find.byKey(const Key('ai_assistant_quick_actions_list')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('My Applications'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sends job query, renders job card, and navigates to job details on tap', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final fakeService = FakeAiAssistantService();
    await tester.pumpWidget(_buildTestRouterApp(fakeService));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField),
      'Show me Flutter developer jobs near Kochi',
    );
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();

    expect(find.text('Flutter Developer'), findsOneWidget);
    expect(find.textContaining('Kochi Tech Labs'), findsOneWidget);
    expect(find.text('View Job Details'), findsOneWidget);

    await tester.tap(find.text('View Job Details'));
    await tester.pumpAndSettle();

    expect(find.text('Job Details Screen: job_kochi_1'), findsOneWidget);
  });

  testWidgets('handles application quick action and displays application status badge', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final fakeService = FakeAiAssistantService();
    await tester.pumpWidget(_buildTestRouterApp(fakeService));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('My Applications'),
      200.0,
      scrollable: find.descendant(
        of: find.byKey(const Key('ai_assistant_quick_actions_list')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('My Applications'));
    await tester.pumpAndSettle();

    expect(fakeService.lastQuickActionId, 'my_applications');
    expect(find.text('SHORTLISTED'), findsOneWidget);
    expect(find.text('Flutter Developer'), findsOneWidget);
  });

  testWidgets('Report an Issue quick action opens structured form, validates mandatory fields, prevents duplicate submit, and shows replies', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final fakeService = FakeAiAssistantService();
    await tester.pumpWidget(_buildTestRouterApp(fakeService));
    await tester.pumpAndSettle();

    // Scroll horizontal quick-action bar until 'Report an Issue' is visible and tap it directly
    await tester.scrollUntilVisible(
      find.text('Report an Issue'),
      200.0,
      scrollable: find.descendant(
        of: find.byKey(const Key('ai_assistant_quick_actions_list')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Report an Issue'));
    await tester.pumpAndSettle();

    expect(find.text('Report an Issue'), findsWidgets);
    expect(find.text('Issue Type *'), findsOneWidget);
    expect(find.text('Issue Description *'), findsOneWidget);

    // Submitting empty form fails validation without calling service
    await tester.tap(find.text('Submit Support Ticket'));
    await tester.pumpAndSettle();

    expect(find.text('Please select an issue type'), findsOneWidget);
    expect(find.text('Please enter an issue description'), findsOneWidget);
    expect(fakeService.createTicketCallCount, 0);

    // Select Issue Type from dropdown
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Subscription / Payment').last);
    await tester.pumpAndSettle();

    // Empty/whitespace description still blocked
    final descField = find.descendant(
      of: find.byType(Form),
      matching: find.byType(TextFormField),
    );
    await tester.enterText(descField, '   ');
    await tester.tap(find.text('Submit Support Ticket'));
    await tester.pumpAndSettle();
    expect(find.text('Please enter an issue description'), findsOneWidget);
    expect(fakeService.createTicketCallCount, 0);

    // Enter valid description and hold submission with Completer to test duplicate submit block
    final completer = Completer<SupportTicketModel>();
    fakeService.pendingTicketCompleter = completer;

    await tester.enterText(
      descField,
      'Razorpay debited amount but Premium is still not unlocked.',
    );
    await tester.tap(find.text('Submit Support Ticket'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsWidgets);
    await tester.tap(find.byType(ElevatedButton).last, warnIfMissed: false);
    await tester.pump();

    expect(fakeService.createTicketCallCount, 1);

    completer.complete(
      SupportTicketModel(
        ticketId: 't_sub_1',
        ticketRef: 'TB-20261220-SUB001',
        uid: 'cand_1',
        role: 'candidate',
        platform: 'Candidate App',
        category: 'Subscription / Payment',
        subject: 'Subscription / Payment',
        description: 'Razorpay debited amount but Premium is still not unlocked.',
        conversationSummary: '',
        status: 'open',
        replies: [
          SupportTicketReply(
            replyId: 'adm_1',
            senderRole: 'support',
            senderName: 'TalentBay Admin',
            message: 'We have verified your payment and restored access.',
            createdAt: DateTime(2026, 12, 20, 12, 15),
          ),
        ],
        createdAt: DateTime(2026, 12, 20, 12, 0),
        updatedAt: DateTime(2026, 12, 20, 12, 15),
      ),
    );
    fakeService.ticketsToReturn = [await completer.future];
    await tester.pumpAndSettle();

    expect(fakeService.lastTicketCategory, 'subscription_payment');
    expect(find.textContaining('TB-20261220-SUB001'), findsAtLeastNWidgets(1));

    await tester.tap(find.byTooltip('My Support Tickets'));
    await tester.pumpAndSettle();

    expect(
      find.text('Razorpay debited amount but Premium is still not unlocked.'),
      findsOneWidget,
    );
    expect(
      find.text('We have verified your payment and restored access.'),
      findsOneWidget,
    );
  });

  test('TaraVoiceService uses sweet female voice settings, plays once for first visit, and skips returning users', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});

    final methodCalls = <MethodCall>[];
    bool channelReturn = true;
    const channel = MethodChannel('com.talentbay.candidate/tara_voice');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      methodCalls.add(call);
      return channelReturn;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    // If native channel returns false (e.g. no female voice available), do not mark welcomed
    channelReturn = false;
    final failed = await TaraVoiceService.triggerOneTimeWelcome('uid_tara_1');
    expect(failed, isFalse);
    expect(await TaraVoiceService.hasWelcomed('uid_tara_1'), isFalse);

    // First valid playback marks welcomed and uses faster female speech settings
    channelReturn = true;
    final firstSpoken = await TaraVoiceService.triggerOneTimeWelcome('uid_tara_1');
    expect(firstSpoken, isTrue);
    expect(await TaraVoiceService.hasWelcomed('uid_tara_1'), isTrue);
    expect(methodCalls.length, 2);

    final args = Map<String, dynamic>.from(methodCalls.last.arguments as Map);
    expect(args['text'], kTaraFirstWelcomeText);
    expect(args['voiceGender'], 'female');
    expect(args['rate'], 1.11);
    expect(args['pitch'], 1.02);
    expect(args['volume'], 0.92);

    // Returning user does not trigger legacy one-time welcome voice again
    final secondTrigger = await TaraVoiceService.triggerOneTimeWelcome('uid_tara_1');
    expect(secondTrigger, isFalse);
    expect(methodCalls.length, 2);

    // Returning screen open triggers automatic welcome voice when opened again
    final openAgain = await TaraVoiceService.triggerWelcomeOnScreenOpen('uid_tara_1');
    expect(openAgain, isTrue);
    expect(methodCalls.length, 4);
    await TaraVoiceService.stop();
    await TaraVoiceService.setVoiceEnabled(true, 'uid_tara_1');

    // Disabling voice stops speaking immediately and blocks playback until re-enabled
    await TaraVoiceService.speakMessage(
      messageId: 'ai_msg_1',
      text: 'Here are **3 matching Flutter jobs** near Kochi.',
      explicitUid: 'uid_tara_1',
    );
    expect(TaraVoiceService.speakingMessageIdNotifier.value, 'ai_msg_1');
    final lastSpokenArgs =
        Map<String, dynamic>.from(methodCalls.last.arguments as Map);
    expect(
      lastSpokenArgs['text'],
      'Here are 3 matching Flutter jobs near Kochi.',
    );

    await TaraVoiceService.setVoiceEnabled(false, 'uid_tara_1');
    expect(TaraVoiceService.speakingMessageIdNotifier.value, isNull);
    expect(methodCalls.last.method, 'stop');

    final countWhenMuted = methodCalls.length;
    final blockedSpeak = await TaraVoiceService.speakMessage(
      messageId: 'ai_msg_2',
      text: 'Should not speak while voice is off.',
      explicitUid: 'uid_tara_1',
    );
    expect(blockedSpeak, isFalse);
    expect(methodCalls.length, countWhenMuted);

    await TaraVoiceService.setVoiceEnabled(true, 'uid_tara_1');
  });

  testWidgets('Per-message Listen speaks actual AI response, Stop halts playback, Voice toggle disables playback, and Replay Welcome works explicitly', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() async {
      await TaraVoiceService.stop();
      await TaraVoiceService.setVoiceEnabled(true);
      tester.view.reset();
    });

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final calls = <MethodCall>[];
    const channel = MethodChannel('com.talentbay.candidate/tara_voice');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final fakeService = FakeAiAssistantService();
    await tester.pumpWidget(_buildTestRouterApp(fakeService));
    await tester.pumpAndSettle();

    // Send a query so a dynamic AI response appears in chat
    await tester.enterText(
      find.byType(TextField),
      'Show me Flutter developer jobs near Kochi',
    );
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();

    // Tap the voice icon specifically on the dynamic AI response ('a_jobs')
    final responseVoiceBtn = find.byKey(const ValueKey('tara_msg_voice_a_jobs'));
    expect(responseVoiceBtn, findsOneWidget);
    await tester.tap(responseVoiceBtn);
    await tester.pumpAndSettle();

    final spokenArgs = Map<String, dynamic>.from(calls.last.arguments as Map);
    expect(spokenArgs['text'], 'Here is 1 active job matching your search.');
    expect(spokenArgs['text'] != kTaraFirstWelcomeText, isTrue);

    // Header Stop button appears while speaking and stops playback immediately
    expect(find.byTooltip('Stop Tara speaking'), findsOneWidget);
    await tester.tap(find.byTooltip('Stop Tara speaking'));
    await tester.pumpAndSettle();
    expect(calls.last.method, 'stop');
    expect(find.byTooltip('Stop Tara speaking'), findsNothing);

    // Disable Voice via header toggle: tapping message Listen does NOT trigger TTS
    await tester.tap(find.byTooltip('Voice On (Tap to disable)'));
    await tester.pumpAndSettle();
    final callCountMuted = calls.length;
    await tester.tap(responseVoiceBtn);
    await tester.pumpAndSettle();
    expect(calls.length, callCountMuted);

    // Re-enable Voice via header toggle and trigger Replay Welcome explicitly from menu
    await tester.tap(find.byTooltip('Voice Off (Tap to enable)'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Replay Welcome Message'));
    await tester.pumpAndSettle();

    final welcomeArgs = Map<String, dynamic>.from(calls.last.arguments as Map);
    expect(welcomeArgs['text'], kTaraFirstWelcomeText);
    expect(welcomeArgs['voiceGender'], 'female');
    expect(welcomeArgs['rate'], 1.11);
    expect(welcomeArgs['pitch'], 1.02);
    expect(welcomeArgs['volume'], 0.92);
  });
}
