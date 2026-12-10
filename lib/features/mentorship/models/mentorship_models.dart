import 'package:cloud_firestore/cloud_firestore.dart';

String buildMentorRequestId(String mentorId, String candidateId) {
  return 'req_m:${mentorId.trim()}:c:${candidateId.trim()}';
}

String buildMentorChatId(String requestId) {
  return 'mchat_${requestId.trim()}';
}

DateTime? parseMentorshipDate(dynamic val) {
  if (val == null) return null;
  if (val is Timestamp) return val.toDate();
  if (val is DateTime) return val;
  if (val is int) {
    return DateTime.fromMillisecondsSinceEpoch(
      val > 100000000000 ? val : val * 1000,
    );
  }
  if (val is Map) {
    final sec = val['_seconds'] ?? val['seconds'];
    final nano = val['_nanoseconds'] ?? val['nanoseconds'] ?? 0;
    if (sec is int) {
      return DateTime.fromMillisecondsSinceEpoch(
        sec * 1000 + (nano is int ? (nano / 1000000).round() : 0),
      );
    }
  }
  if (val is String) {
    return DateTime.tryParse(val.trim());
  }
  return null;
}

List<String> _parseStringList(dynamic val) {
  if (val is! List) return const [];
  return val
      .where((e) => e != null && e.toString().trim().isNotEmpty)
      .map((e) => e.toString().trim())
      .toList();
}

enum MentorshipRequestStatus {
  pending,
  accepted,
  declined,
  cancelled;

  static MentorshipRequestStatus fromString(dynamic val) {
    switch (val?.toString().trim().toLowerCase()) {
      case 'accepted':
        return MentorshipRequestStatus.accepted;
      case 'declined':
      case 'rejected':
        return MentorshipRequestStatus.declined;
      case 'cancelled':
        return MentorshipRequestStatus.cancelled;
      default:
        return MentorshipRequestStatus.pending;
    }
  }

  String get label {
    switch (this) {
      case MentorshipRequestStatus.pending:
        return 'Pending';
      case MentorshipRequestStatus.accepted:
        return 'Accepted';
      case MentorshipRequestStatus.declined:
        return 'Declined';
      case MentorshipRequestStatus.cancelled:
        return 'Cancelled';
    }
  }
}

enum MentorshipInitiator {
  candidate,
  mentor;

  static MentorshipInitiator fromString(dynamic val) {
    return val?.toString().trim().toLowerCase() == 'candidate'
        ? MentorshipInitiator.candidate
        : MentorshipInitiator.mentor;
  }
}

/// Strictly public representation of a TalentBay Mentor (/mentors/{uid}).
/// Private fields (email, phone, billing) are intentionally excluded.
class MentorPublicProfile {
  final String uid;
  final String fullName;
  final String jobTitle;
  final String company;
  final int experienceYears;
  final List<String> expertiseAreas;
  final List<String> languages;
  final String bio;
  final String? avatarUrl;
  final String? linkedInUrl;
  final bool isAvailable;
  final bool isEligible;
  final DateTime? updatedAt;

  const MentorPublicProfile({
    required this.uid,
    required this.fullName,
    required this.jobTitle,
    required this.company,
    required this.experienceYears,
    required this.expertiseAreas,
    required this.languages,
    required this.bio,
    this.avatarUrl,
    this.linkedInUrl,
    required this.isAvailable,
    this.isEligible = true,
    this.updatedAt,
  });

  String get headline {
    if (jobTitle.isNotEmpty && company.isNotEmpty) {
      return '$jobTitle at $company';
    }
    return jobTitle.isNotEmpty ? jobTitle : company;
  }

  factory MentorPublicProfile.fromMap(Map<String, dynamic> map, {String? uid}) {
    final expRaw = map['experienceYears'];
    final exp = expRaw is num ? expRaw.toInt() : int.tryParse('$expRaw') ?? 0;
    return MentorPublicProfile(
      uid: (uid != null && uid.isNotEmpty) ? uid : (map['uid']?.toString() ?? ''),
      fullName: (map['fullName']?.toString().trim().isNotEmpty ?? false)
          ? map['fullName'].toString().trim()
          : 'TalentBay Mentor',
      jobTitle: map['jobTitle']?.toString().trim() ?? '',
      company: map['company']?.toString().trim() ?? '',
      experienceYears: exp < 0 ? 0 : exp,
      expertiseAreas: _parseStringList(map['expertiseAreas']),
      languages: _parseStringList(map['languages']),
      bio: map['bio']?.toString().trim() ?? '',
      avatarUrl: map['avatarUrl']?.toString().trim().isNotEmpty == true
          ? map['avatarUrl'].toString().trim()
          : (map['photoUrl']?.toString().trim().isNotEmpty == true
              ? map['photoUrl'].toString().trim()
              : null),
      linkedInUrl: map['linkedInUrl']?.toString().trim().isNotEmpty == true
          ? map['linkedInUrl'].toString().trim()
          : null,
      isAvailable: map['isAvailable'] == true,
      isEligible: map['isEligible'] != false,
      updatedAt: parseMentorshipDate(map['updatedAt'] ?? map['createdAt']),
    );
  }
}

class MentorshipRequestModel {
  final String requestId;
  final String mentorId;
  final String candidateId;
  final MentorshipInitiator initiatedBy;
  final MentorshipRequestStatus status;
  final String message;
  final String mentorshipGoals;
  final List<String> guidanceAreas;
  final String candidateName;
  final String candidateHeadline;
  final List<String> candidateSkills;
  final String mentorName;
  final String mentorHeadline;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? respondedAt;

  const MentorshipRequestModel({
    required this.requestId,
    required this.mentorId,
    required this.candidateId,
    required this.initiatedBy,
    required this.status,
    required this.message,
    this.mentorshipGoals = '',
    this.guidanceAreas = const [],
    this.candidateName = '',
    this.candidateHeadline = '',
    this.candidateSkills = const [],
    this.mentorName = '',
    this.mentorHeadline = '',
    this.createdAt,
    this.updatedAt,
    this.respondedAt,
  });

  bool get isPending => status == MentorshipRequestStatus.pending;
  bool get isAccepted => status == MentorshipRequestStatus.accepted;
  bool get isOutgoingFromCandidate => initiatedBy == MentorshipInitiator.candidate;
  bool get isIncomingForCandidate => initiatedBy == MentorshipInitiator.mentor;

  bool get canCandidateCancel => isPending && isOutgoingFromCandidate;
  bool get canCandidateRespond => isPending && isIncomingForCandidate;
  String get chatId => buildMentorChatId(requestId);

  factory MentorshipRequestModel.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    final resolvedId = (map['requestId']?.toString().trim().isNotEmpty ?? false)
        ? map['requestId'].toString().trim()
        : (docId ?? '');
    return MentorshipRequestModel(
      requestId: resolvedId,
      mentorId: map['mentorId']?.toString().trim() ?? '',
      candidateId: map['candidateId']?.toString().trim() ?? '',
      initiatedBy: MentorshipInitiator.fromString(map['initiatedBy']),
      status: MentorshipRequestStatus.fromString(map['status']),
      message: map['message']?.toString() ?? '',
      mentorshipGoals: map['mentorshipGoals']?.toString() ?? '',
      guidanceAreas: _parseStringList(map['guidanceAreas']),
      candidateName: map['candidateName']?.toString() ?? '',
      candidateHeadline: map['candidateHeadline']?.toString() ?? '',
      candidateSkills: _parseStringList(map['candidateSkills']),
      mentorName: map['mentorName']?.toString() ?? '',
      mentorHeadline: map['mentorHeadline']?.toString() ?? '',
      createdAt: parseMentorshipDate(map['createdAt']),
      updatedAt: parseMentorshipDate(map['updatedAt']),
      respondedAt: parseMentorshipDate(map['respondedAt']),
    );
  }
}

class MentorChatThreadModel {
  final String chatId;
  final String requestId;
  final String mentorId;
  final String candidateId;
  final List<String> participantIds;
  final String mentorName;
  final String mentorHeadline;
  final String candidateName;
  final String candidateHeadline;
  final String lastMessage;
  final DateTime? lastMessageTime;
  final String lastMessageSenderId;
  final int unreadCountMentor;
  final int unreadCountCandidate;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final List<String> blockedBy;
  final bool isBlocked;
  final DateTime? blockedAt;

  const MentorChatThreadModel({
    required this.chatId,
    required this.requestId,
    required this.mentorId,
    required this.candidateId,
    required this.participantIds,
    this.mentorName = 'Mentor',
    this.mentorHeadline = '',
    this.candidateName = '',
    this.candidateHeadline = '',
    this.lastMessage = '',
    this.lastMessageTime,
    this.lastMessageSenderId = '',
    this.unreadCountMentor = 0,
    this.unreadCountCandidate = 0,
    this.createdAt,
    this.updatedAt,
    this.blockedBy = const [],
    this.isBlocked = false,
    this.blockedAt,
  });

  bool get hasAnyBlock => isBlocked || blockedBy.isNotEmpty;

  bool isBlockedBy(String uid) =>
      uid.trim().isNotEmpty && blockedBy.contains(uid.trim());

  factory MentorChatThreadModel.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    final parsedBlockedBy = _parseStringList(map['blockedBy']);
    final explicitBlocked = map['isBlocked'] == true;
    return MentorChatThreadModel(
      chatId: (map['chatId']?.toString().trim().isNotEmpty ?? false)
          ? map['chatId'].toString().trim()
          : (docId ?? ''),
      requestId: map['requestId']?.toString().trim() ?? '',
      mentorId: map['mentorId']?.toString().trim() ?? '',
      candidateId: map['candidateId']?.toString().trim() ?? '',
      participantIds: _parseStringList(map['participantIds']),
      mentorName: (map['mentorName']?.toString().trim().isNotEmpty ?? false)
          ? map['mentorName'].toString().trim()
          : 'TalentBay Mentor',
      mentorHeadline: map['mentorHeadline']?.toString().trim() ?? '',
      candidateName: map['candidateName']?.toString().trim() ?? '',
      candidateHeadline: map['candidateHeadline']?.toString().trim() ?? '',
      lastMessage: map['lastMessage']?.toString() ?? '',
      lastMessageTime: parseMentorshipDate(map['lastMessageTime'] ?? map['updatedAt']),
      lastMessageSenderId: map['lastMessageSenderId']?.toString() ?? '',
      unreadCountMentor: (map['unreadCountMentor'] is num)
          ? (map['unreadCountMentor'] as num).toInt()
          : 0,
      unreadCountCandidate: (map['unreadCountCandidate'] is num)
          ? (map['unreadCountCandidate'] as num).toInt()
          : 0,
      createdAt: parseMentorshipDate(map['createdAt']),
      updatedAt: parseMentorshipDate(map['updatedAt']),
      blockedBy: parsedBlockedBy,
      isBlocked: explicitBlocked || parsedBlockedBy.isNotEmpty,
      blockedAt: parseMentorshipDate(map['blockedAt']),
    );
  }
}

const String kDeletedMentorMessageMarker = '🚫 This message was deleted';

class MentorChatMessageModel {
  final String messageId;
  final String chatId;
  final String senderId;
  final String senderRole; // 'mentor' | 'candidate'
  final String content;
  final DateTime? timestamp;
  final bool isRead;
  final bool isEdited;
  final bool isDeleted;

  const MentorChatMessageModel({
    required this.messageId,
    required this.chatId,
    required this.senderId,
    required this.senderRole,
    required this.content,
    this.timestamp,
    this.isRead = false,
    this.isEdited = false,
    this.isDeleted = false,
  });

  bool get deleted =>
      isDeleted ||
      content.trim() == kDeletedMentorMessageMarker ||
      content.trim() == 'This message was deleted';

  String displayContentFor({required bool isMine}) {
    if (deleted) {
      return isMine ? 'You deleted this message' : 'This message was deleted';
    }
    return content;
  }

  factory MentorChatMessageModel.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    final content = map['content']?.toString() ?? '';
    final isDeleted = map['isDeleted'] == true ||
        map['deletedForEveryone'] == true ||
        content.trim() == kDeletedMentorMessageMarker ||
        content.trim() == 'This message was deleted';
    return MentorChatMessageModel(
      messageId: (map['messageId']?.toString().trim().isNotEmpty ?? false)
          ? map['messageId'].toString().trim()
          : (docId ?? ''),
      chatId: map['chatId']?.toString().trim() ?? '',
      senderId: map['senderId']?.toString().trim() ?? '',
      senderRole: map['senderRole']?.toString().trim() ?? 'candidate',
      content: content,
      timestamp: parseMentorshipDate(map['timestamp']),
      isRead: map['isRead'] == true,
      isEdited: map['isEdited'] == true,
      isDeleted: isDeleted,
    );
  }
}
