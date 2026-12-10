import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../../core/utils/encryption_helper.dart';

class MessageModel {
  final String id;
  final String senderId;
  final String content; // Stored encrypted
  final DateTime timestamp;
  final bool isRead;
  final bool isDeleted;
  final DateTime? deletedAt;
  final String? deletedBy;

  MessageModel({
    required this.id,
    required this.senderId,
    required this.content,
    required this.timestamp,
    this.isRead = false,
    this.isDeleted = false,
    this.deletedAt,
    this.deletedBy,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'senderId': senderId,
      'content': content,
      'timestamp': Timestamp.fromDate(timestamp),
      'isRead': isRead,
      if (isDeleted) 'isDeleted': true,
      if (deletedAt != null) 'deletedAt': Timestamp.fromDate(deletedAt!),
      if (deletedBy != null) 'deletedBy': deletedBy,
    };
  }

  factory MessageModel.fromMap(Map<String, dynamic> map) {
    final deleted =
        map['isDeleted'] == true || map['deletedForEveryone'] == true;
    return MessageModel(
      id: map['id'] ?? '',
      senderId: map['senderId'] ?? '',
      content: map['content'] ?? '',
      timestamp: (map['timestamp'] as Timestamp?)?.toDate() ?? DateTime.now(),
      isRead: map['isRead'] ?? false,
      isDeleted: deleted,
      deletedAt: (map['deletedAt'] as Timestamp?)?.toDate(),
      deletedBy: map['deletedBy']?.toString(),
    );
  }

  // Helper to get decrypted content
  String get decryptedContent {
    if (isDeleted) return 'This message was deleted';
    return EncryptionHelper.decryptMessage(content);
  }

  String displayContentFor({required bool isMe}) {
    if (isDeleted) {
      return isMe ? 'You deleted this message' : 'This message was deleted';
    }
    return decryptedContent;
  }
}

class ChatModel {
  final String id;
  final String jobId;
  final String candidateId;
  final String recruiterId;
  final String lastMessage; // Stored encrypted
  final DateTime lastMessageTime;
  final List<String> participantIds;
  final List<String> blockedBy;
  final bool isBlocked;
  final DateTime? blockedAt;

  ChatModel({
    required this.id,
    required this.jobId,
    required this.candidateId,
    required this.recruiterId,
    required this.lastMessage,
    required this.lastMessageTime,
    required this.participantIds,
    this.blockedBy = const [],
    this.isBlocked = false,
    this.blockedAt,
  });

  bool get hasAnyBlock => isBlocked || blockedBy.isNotEmpty;

  bool isBlockedBy(String uid) =>
      uid.trim().isNotEmpty && blockedBy.contains(uid.trim());

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'jobId': jobId,
      'candidateId': candidateId,
      'recruiterId': recruiterId,
      'lastMessage': lastMessage,
      'lastMessageTime': Timestamp.fromDate(lastMessageTime),
      'participantIds': participantIds,
      if (blockedBy.isNotEmpty) 'blockedBy': blockedBy,
      if (hasAnyBlock) 'isBlocked': true,
      if (blockedAt != null) 'blockedAt': Timestamp.fromDate(blockedAt!),
    };
  }

  factory ChatModel.fromMap(Map<String, dynamic> map, String docId) {
    final parsedBlockedBy = (map['blockedBy'] is List)
        ? (map['blockedBy'] as List)
              .where((e) => e != null && e.toString().trim().isNotEmpty)
              .map((e) => e.toString().trim())
              .toList()
        : const <String>[];
    final explicitBlocked = map['isBlocked'] == true;
    return ChatModel(
      id: docId,
      jobId: map['jobId'] ?? '',
      candidateId: map['candidateId'] ?? '',
      recruiterId: map['recruiterId'] ?? '',
      lastMessage: map['lastMessage'] ?? '',
      lastMessageTime:
          (map['lastMessageTime'] as Timestamp?)?.toDate() ?? DateTime.now(),
      participantIds: List<String>.from(map['participantIds'] ?? []),
      blockedBy: parsedBlockedBy,
      isBlocked: explicitBlocked || parsedBlockedBy.isNotEmpty,
      blockedAt: (map['blockedAt'] as Timestamp?)?.toDate(),
    );
  }

  String get decryptedLastMessage =>
      EncryptionHelper.decryptMessage(lastMessage);
}
