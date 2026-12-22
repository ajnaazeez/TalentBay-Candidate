import 'package:flutter/material.dart';

const String kAiAssistantWelcomeMessage =
    "Hi! I'm Tara, your TalentBay assistant. If you face any issues or need help with anything, I'm always here for you. How can I help you today?";

const String kTaraChatGreetingMessage =
    "Hi there! I'm Tara. Need any help? Just let me know. 😊";

class AssistantQuickAction {
  final String id;
  final String label;
  final String prompt;
  final IconData icon;

  const AssistantQuickAction({
    required this.id,
    required this.label,
    required this.prompt,
    required this.icon,
  });
}

const List<AssistantQuickAction> kAssistantQuickActions = [
  AssistantQuickAction(
    id: 'find_jobs',
    label: 'Find Jobs',
    prompt: 'Show me active Flutter and software jobs open for hiring.',
    icon: Icons.search,
  ),
  AssistantQuickAction(
    id: 'recommended_jobs',
    label: 'Recommended Jobs',
    prompt: 'Show personalized job recommendations based on my profile.',
    icon: Icons.auto_awesome,
  ),
  AssistantQuickAction(
    id: 'my_applications',
    label: 'My Applications',
    prompt: 'Show my submitted job applications.',
    icon: Icons.assignment_outlined,
  ),
  AssistantQuickAction(
    id: 'application_status',
    label: 'Application Status',
    prompt: 'What is the current status of my job applications?',
    icon: Icons.track_changes_outlined,
  ),
  AssistantQuickAction(
    id: 'ai_cv_help',
    label: 'AI CV Help',
    prompt: 'How do I complete my profile and generate an ATS AI CV?',
    icon: Icons.description_outlined,
  ),
  AssistantQuickAction(
    id: 'career_guidance',
    label: 'Career Guidance',
    prompt: 'Give me career guidance and skill recommendations for my profile.',
    icon: Icons.trending_up,
  ),
  AssistantQuickAction(
    id: 'subscription_help',
    label: 'Subscription Help',
    prompt: 'Show my subscription status, Premium plans, and payment help.',
    icon: Icons.workspace_premium_outlined,
  ),
  AssistantQuickAction(
    id: 'report_issue',
    label: 'Report an Issue',
    prompt: 'I need technical help or want to report an issue.',
    icon: Icons.support_agent,
  ),
];

const Map<String, String> kSupportTicketCategories = {
  'login_authentication': 'Login / Authentication',
  'profile': 'Profile',
  'job_search_recommendations': 'Job Search / Recommendations',
  'job_application': 'Job Application',
  'ai_assistant': 'Tara',
  'ai_cv': 'AI CV',
  'subscription_payment': 'Subscription / Payment',
  'ai_skill_assessment': 'AI Skill Assessment',
  'mentorship': 'Mentorship',
  'chat_messaging': 'Chat / Messaging',
  'technical_app_error': 'Technical / App Error',
  'other': 'Other',
};

String? resolveIssueCategoryKey(String? rawValue) {
  if (rawValue == null) return null;
  final trimmed = rawValue.trim();
  if (trimmed.isEmpty) return null;
  final lower = trimmed.toLowerCase();
  if (kSupportTicketCategories.containsKey(lower)) return lower;
  for (final entry in kSupportTicketCategories.entries) {
    if (entry.value.toLowerCase() == lower) {
      return entry.key;
    }
  }
  return null;
}

DateTime? _parseDate(dynamic val) {
  if (val == null) return null;
  if (val is DateTime) return val;
  if (val is int) {
    return DateTime.fromMillisecondsSinceEpoch(
      val > 100000000000 ? val : val * 1000,
    );
  }
  if (val is Map) {
    final sec = val['_seconds'] ?? val['seconds'];
    if (sec is int) {
      return DateTime.fromMillisecondsSinceEpoch(sec * 1000);
    }
  }
  if (val is String && val.trim().isNotEmpty) {
    return DateTime.tryParse(val.trim());
  }
  return null;
}

class AssistantJobResult {
  final String jobId;
  final String title;
  final String companyName;
  final String location;
  final String employmentType;
  final String workMode;
  final String experienceRange;
  final String salarySummary;
  final List<String> skills;
  final List<String> matchReasons;

  const AssistantJobResult({
    required this.jobId,
    required this.title,
    required this.companyName,
    required this.location,
    required this.employmentType,
    required this.workMode,
    required this.experienceRange,
    required this.salarySummary,
    this.skills = const [],
    this.matchReasons = const [],
  });

  factory AssistantJobResult.fromMap(Map<String, dynamic> map) {
    return AssistantJobResult(
      jobId: (map['jobId'] ?? '').toString(),
      title: (map['title'] ?? 'Open Role').toString(),
      companyName: (map['companyName'] ?? 'Hiring Company').toString(),
      location: (map['location'] ?? 'Location flexible').toString(),
      employmentType: (map['employmentType'] ?? 'Full-Time').toString(),
      workMode: (map['workMode'] ?? 'Onsite').toString(),
      experienceRange: (map['experienceRange'] ?? 'Any experience').toString(),
      salarySummary: (map['salarySummary'] ?? 'Not specified').toString(),
      skills: (map['skills'] is List)
          ? (map['skills'] as List).map((e) => e.toString()).toList()
          : const [],
      matchReasons: (map['matchReasons'] is List)
          ? (map['matchReasons'] as List).map((e) => e.toString()).toList()
          : const [],
    );
  }
}

class AssistantApplicationResult {
  final String applicationId;
  final String jobId;
  final String jobTitle;
  final String companyName;
  final String status;
  final DateTime? appliedAt;

  const AssistantApplicationResult({
    required this.applicationId,
    required this.jobId,
    required this.jobTitle,
    required this.companyName,
    required this.status,
    this.appliedAt,
  });

  factory AssistantApplicationResult.fromMap(Map<String, dynamic> map) {
    return AssistantApplicationResult(
      applicationId: (map['applicationId'] ?? '').toString(),
      jobId: (map['jobId'] ?? '').toString(),
      jobTitle: (map['jobTitle'] ?? 'Job Application').toString(),
      companyName: (map['companyName'] ?? 'Company').toString(),
      status: (map['status'] ?? 'applied').toString(),
      appliedAt: _parseDate(map['appliedAt']),
    );
  }
}

class AssistantActionLink {
  final String type;
  final String label;
  final String? route;
  final String? jobId;

  const AssistantActionLink({
    required this.type,
    required this.label,
    this.route,
    this.jobId,
  });

  factory AssistantActionLink.fromMap(Map<String, dynamic> map) {
    return AssistantActionLink(
      type: (map['type'] ?? 'route').toString(),
      label: (map['label'] ?? 'Open').toString(),
      route: map['route']?.toString(),
      jobId: map['jobId']?.toString(),
    );
  }
}

class AiAssistantMessage {
  final String messageId;
  final String sender; // 'user' | 'assistant'
  final String text;
  final String intent;
  final DateTime createdAt;
  final List<AssistantJobResult> jobs;
  final List<AssistantApplicationResult> applications;
  final List<AssistantActionLink> actions;
  final bool suggestResolutionCheck;
  final String? suggestedTicketCategory;
  final bool isError;
  final String? resolutionChoice; // null | 'solved' | 'ticket_requested'

  const AiAssistantMessage({
    required this.messageId,
    required this.sender,
    required this.text,
    this.intent = 'general',
    required this.createdAt,
    this.jobs = const [],
    this.applications = const [],
    this.actions = const [],
    this.suggestResolutionCheck = false,
    this.suggestedTicketCategory,
    this.isError = false,
    this.resolutionChoice,
  });

  bool get isUser => sender == 'user';

  factory AiAssistantMessage.welcome() {
    return AiAssistantMessage(
      messageId: 'welcome_local',
      sender: 'assistant',
      text: kAiAssistantWelcomeMessage,
      intent: 'general',
      createdAt: DateTime.now(),
    );
  }

  factory AiAssistantMessage.fromMap(Map<String, dynamic> map) {
    final rawJobs = map['jobs'] is List ? map['jobs'] as List : const [];
    final rawApps =
        map['applications'] is List ? map['applications'] as List : const [];
    final rawActions =
        map['actions'] is List ? map['actions'] as List : const [];

    return AiAssistantMessage(
      messageId: (map['messageId'] ?? '').toString(),
      sender: (map['sender'] ?? 'assistant').toString(),
      text: (map['text'] ?? '').toString(),
      intent: (map['intent'] ?? 'general').toString(),
      createdAt: _parseDate(map['createdAt']) ?? DateTime.now(),
      jobs: rawJobs
          .whereType<Map>()
          .map((m) => AssistantJobResult.fromMap(Map<String, dynamic>.from(m)))
          .toList(),
      applications: rawApps
          .whereType<Map>()
          .map(
            (m) => AssistantApplicationResult.fromMap(
              Map<String, dynamic>.from(m),
            ),
          )
          .toList(),
      actions: rawActions
          .whereType<Map>()
          .map((m) => AssistantActionLink.fromMap(Map<String, dynamic>.from(m)))
          .toList(),
      suggestResolutionCheck: map['suggestResolutionCheck'] == true,
      suggestedTicketCategory: map['suggestedTicketCategory']?.toString(),
    );
  }

  AiAssistantMessage copyWith({
    String? resolutionChoice,
    bool? isError,
    String? text,
  }) {
    return AiAssistantMessage(
      messageId: messageId,
      sender: sender,
      text: text ?? this.text,
      intent: intent,
      createdAt: createdAt,
      jobs: jobs,
      applications: applications,
      actions: actions,
      suggestResolutionCheck: suggestResolutionCheck,
      suggestedTicketCategory: suggestedTicketCategory,
      isError: isError ?? this.isError,
      resolutionChoice: resolutionChoice ?? this.resolutionChoice,
    );
  }
}

class SupportTicketReply {
  final String replyId;
  final String senderRole;
  final String senderName;
  final String message;
  final DateTime createdAt;

  const SupportTicketReply({
    required this.replyId,
    required this.senderRole,
    required this.senderName,
    required this.message,
    required this.createdAt,
  });

  factory SupportTicketReply.fromMap(Map<String, dynamic> map) {
    return SupportTicketReply(
      replyId: (map['replyId'] ?? '').toString(),
      senderRole: (map['senderRole'] ?? 'support').toString(),
      senderName: (map['senderName'] ?? 'TalentBay Support').toString(),
      message: (map['message'] ?? '').toString(),
      createdAt: _parseDate(map['createdAt']) ?? DateTime.now(),
    );
  }
}

class SupportTicketModel {
  final String ticketId;
  final String ticketRef;
  final String uid;
  final String role;
  final String platform;
  final String category;
  final String subject;
  final String description;
  final String conversationSummary;
  final String status;
  final List<SupportTicketReply> replies;
  final DateTime createdAt;
  final DateTime updatedAt;

  const SupportTicketModel({
    required this.ticketId,
    required this.ticketRef,
    required this.uid,
    required this.role,
    required this.platform,
    required this.category,
    required this.subject,
    required this.description,
    required this.conversationSummary,
    required this.status,
    this.replies = const [],
    required this.createdAt,
    required this.updatedAt,
  });

  String get categoryLabel {
    final key = resolveIssueCategoryKey(category);
    if (key != null) return kSupportTicketCategories[key]!;
    if (category.trim().isNotEmpty) return category;
    return 'Other';
  }

  factory SupportTicketModel.fromMap(Map<String, dynamic> map) {
    final combinedReplies = <Map<String, dynamic>>[];
    final rawReplies = map['replies'] is List ? map['replies'] as List : const [];
    final rawAdminReplies =
        map['adminReplies'] is List ? map['adminReplies'] as List : const [];
    for (final item in [...rawReplies, ...rawAdminReplies]) {
      if (item is Map) {
        combinedReplies.add(Map<String, dynamic>.from(item));
      }
    }

    final rawCategory =
        (map['issueCategory'] ?? map['category'] ?? 'other').toString();
    final descriptionText = (map['description'] ?? '').toString().trim();
    final summaryText = (map['conversationSummary'] ?? '').toString().trim();

    return SupportTicketModel(
      ticketId: (map['ticketId'] ?? '').toString(),
      ticketRef: (map['ticketRef'] ?? map['ticketId'] ?? '').toString(),
      uid: (map['uid'] ?? '').toString(),
      role: (map['role'] ?? 'candidate').toString(),
      platform: (map['platform'] ?? 'Candidate App').toString(),
      category: rawCategory,
      subject: (map['subject'] ?? rawCategory).toString(),
      description: descriptionText.isNotEmpty ? descriptionText : summaryText,
      conversationSummary: summaryText,
      status: (map['status'] ?? 'open').toString(),
      replies: combinedReplies.map(SupportTicketReply.fromMap).toList(),
      createdAt: _parseDate(map['createdAt']) ?? DateTime.now(),
      updatedAt: _parseDate(map['updatedAt']) ?? DateTime.now(),
    );
  }
}
