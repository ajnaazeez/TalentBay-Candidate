import '../features/mentorship/models/mentorship_models.dart';

enum NotificationRouteKind {
  mentorChat,
  mentorshipRequests,
  jobInvitation,
  jobDetails,
  recruiterChat,
  none,
}

class NotificationNavigationTarget {
  final NotificationRouteKind kind;
  final String? routePath;
  final String chatId;
  final String requestId;
  final String jobId;
  final String mentorId;
  final String notificationId;
  final String normalizedType;

  const NotificationNavigationTarget({
    required this.kind,
    this.routePath,
    this.chatId = '',
    this.requestId = '',
    this.jobId = '',
    this.mentorId = '',
    this.notificationId = '',
    this.normalizedType = '',
  });

  bool get isMentorship =>
      kind == NotificationRouteKind.mentorChat ||
      kind == NotificationRouteKind.mentorshipRequests;
}

String _firstNonEmpty(Iterable<dynamic> values) {
  for (final val in values) {
    final s = val?.toString().trim() ?? '';
    if (s.isNotEmpty) return s;
  }
  return '';
}

/// Resolves both FCM push notification `data` payloads and Firestore
/// `notifications` documents into an exact, null-safe navigation target.
NotificationNavigationTarget resolveNotificationTarget({
  required Map<String, dynamic> data,
  String? currentUserId,
}) {
  final normalizedType = (data['type'] ?? '').toString().trim().toLowerCase();
  final normalizedTitle = (data['title'] ?? '').toString().trim().toLowerCase();

  final notificationId = _firstNonEmpty([
    data['notificationId'],
    data['id'],
  ]);
  final jobId = _firstNonEmpty([data['jobId']]);
  final mentorId = _firstNonEmpty([data['mentorId']]);
  final candidateId = _firstNonEmpty([
    data['candidateId'],
    data['userId'],
    currentUserId,
  ]);

  final rawChatId = _firstNonEmpty([data['chatId']]);
  final rawRequestId = _firstNonEmpty([
    data['requestId'],
    data['payloadId'],
  ]);

  final resolvedRequestId = rawRequestId.isNotEmpty
      ? rawRequestId
      : (rawChatId.startsWith('mchat_') && rawChatId.length > 6
          ? rawChatId.substring(6).trim()
          : (mentorId.isNotEmpty && candidateId.isNotEmpty
              ? buildMentorRequestId(mentorId, candidateId)
              : ''));

  final resolvedChatId = rawChatId.isNotEmpty
      ? rawChatId
      : (resolvedRequestId.isNotEmpty
          ? buildMentorChatId(resolvedRequestId)
          : '');

  // Preserve recruiter chat notification type
  if (normalizedType == 'chat_message') {
    return NotificationNavigationTarget(
      kind: NotificationRouteKind.recruiterChat,
      chatId: rawChatId,
      jobId: jobId,
      notificationId: notificationId,
      normalizedType: normalizedType,
    );
  }

  final isTitleFallbackAllowed =
      normalizedType.isEmpty || normalizedType == 'general';

  // 1 & 2. Mentor Message or Mentorship Request Accepted -> Direct Mentor Chat
  final isMentorMessage = normalizedType == 'mentor_message' ||
      normalizedType == 'mentor_chat_message' ||
      (isTitleFallbackAllowed && normalizedTitle.startsWith('mentor message'));

  final isMentorshipAccepted = normalizedType == 'mentorship_accepted' ||
      (isTitleFallbackAllowed &&
          (normalizedTitle.contains('mentorship request accepted') ||
              normalizedTitle.contains('mentorship invitation accepted')));

  if (isMentorMessage || isMentorshipAccepted) {
    if (resolvedChatId.isNotEmpty) {
      return NotificationNavigationTarget(
        kind: NotificationRouteKind.mentorChat,
        routePath: '/mentorship/chat/${Uri.encodeComponent(resolvedChatId)}',
        chatId: resolvedChatId,
        requestId: resolvedRequestId,
        mentorId: mentorId,
        notificationId: notificationId,
        normalizedType: normalizedType,
      );
    }
    if (resolvedRequestId.isNotEmpty) {
      return NotificationNavigationTarget(
        kind: NotificationRouteKind.mentorshipRequests,
        routePath:
            '/mentorship/requests?requestId=${Uri.encodeComponent(resolvedRequestId)}',
        requestId: resolvedRequestId,
        mentorId: mentorId,
        notificationId: notificationId,
        normalizedType: normalizedType,
      );
    }
    // Safe fallback directly to mentor conversations list (never generic /mentorship home)
    return NotificationNavigationTarget(
      kind: NotificationRouteKind.mentorChat,
      routePath: '/mentorship/chats',
      mentorId: mentorId,
      notificationId: notificationId,
      normalizedType: normalizedType,
    );
  }

  // 3. Mentorship Request / Invitation / Declined / General Mentorship Updates
  final isMentorshipRequest = normalizedType == 'mentorship_request' ||
      normalizedType == 'mentorship_declined' ||
      normalizedType.startsWith('mentorship_') ||
      (isTitleFallbackAllowed &&
          (normalizedTitle.contains('mentorship request') ||
              normalizedTitle.contains('mentorship invitation')));

  if (isMentorshipRequest) {
    final route = resolvedRequestId.isNotEmpty
        ? '/mentorship/requests?requestId=${Uri.encodeComponent(resolvedRequestId)}'
        : '/mentorship/requests';
    return NotificationNavigationTarget(
      kind: NotificationRouteKind.mentorshipRequests,
      routePath: route,
      chatId: resolvedChatId,
      requestId: resolvedRequestId,
      mentorId: mentorId,
      notificationId: notificationId,
      normalizedType: normalizedType,
    );
  }

  // Preserve existing Job Invitation & Job Match navigation
  if (normalizedType == 'job_invitation') {
    return NotificationNavigationTarget(
      kind: NotificationRouteKind.jobInvitation,
      routePath: '/invitations',
      jobId: jobId,
      notificationId: notificationId,
      normalizedType: normalizedType,
    );
  }

  if (normalizedType == 'job_match' && jobId.isNotEmpty) {
    return NotificationNavigationTarget(
      kind: NotificationRouteKind.jobDetails,
      routePath: '/job/${Uri.encodeComponent(jobId)}',
      jobId: jobId,
      notificationId: notificationId,
      normalizedType: normalizedType,
    );
  }

  if (jobId.isNotEmpty) {
    return NotificationNavigationTarget(
      kind: NotificationRouteKind.jobDetails,
      routePath: '/job/${Uri.encodeComponent(jobId)}',
      jobId: jobId,
      notificationId: notificationId,
      normalizedType: normalizedType,
    );
  }

  return NotificationNavigationTarget(
    kind: NotificationRouteKind.none,
    chatId: resolvedChatId,
    requestId: resolvedRequestId,
    jobId: jobId,
    mentorId: mentorId,
    notificationId: notificationId,
    normalizedType: normalizedType,
  );
}
