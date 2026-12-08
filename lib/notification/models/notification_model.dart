import 'package:cloud_firestore/cloud_firestore.dart';
import '../../features/mentorship/models/mentorship_models.dart';

class NotificationModel {
  final String id;
  final String userId;
  final String title;
  final String message;
  final String jobId;
  final String status;
  final String actionStatus;
  final String type;
  final String chatId;
  final String requestId;
  final String mentorId;
  final String companyLogoUrl;
  final DateTime createdAt;

  NotificationModel({
    required this.id,
    required this.userId,
    required this.title,
    required this.message,
    required this.jobId,
    required this.status,
    required this.actionStatus,
    this.type = 'general',
    this.chatId = '',
    this.requestId = '',
    this.mentorId = '',
    this.companyLogoUrl = '',
    required this.createdAt,
  });

  bool get isUnread => status.trim().toLowerCase() != 'read';

  Map<String, dynamic> toNavigationData() => {
        'notificationId': id,
        'userId': userId,
        'title': title,
        'type': type,
        'chatId': chatId,
        'requestId': requestId,
        'jobId': jobId,
        'mentorId': mentorId,
      };

  static String _resolveStatus(Map<String, dynamic> map) {
    final rawStatus = map['status']?.toString().trim() ?? '';
    if (rawStatus.isNotEmpty) {
      if (rawStatus.toLowerCase() == 'read') return 'Read';
      if (rawStatus.toLowerCase() == 'unread') return 'Unread';
      return rawStatus;
    }
    if (map['isRead'] == true || map['read'] == true) {
      return 'Read';
    }
    return 'Unread';
  }

  factory NotificationModel.fromMap(
    Map<String, dynamic> map,
    String documentId,
  ) {
    final resolvedMessage = (map['message'] ?? map['body'] ?? map['content'] ?? '')
        .toString();
    final resolvedRequestId = (map['requestId'] ?? map['payloadId'] ?? '')
        .toString()
        .trim();

    return NotificationModel(
      id: documentId,
      userId: map['userId']?.toString() ?? '',
      title: map['title']?.toString() ?? '',
      message: resolvedMessage,
      jobId: map['jobId']?.toString() ?? '',
      status: _resolveStatus(map),
      actionStatus: map['action_status']?.toString() ?? 'Pending',
      type: map['type']?.toString() ?? 'general',
      chatId: map['chatId']?.toString().trim() ?? '',
      requestId: resolvedRequestId,
      mentorId: map['mentorId']?.toString().trim() ?? '',
      companyLogoUrl: map['companyLogoUrl']?.toString() ?? '',
      createdAt: parseMentorshipDate(map['createdAt'] ?? map['timestamp']) ??
          DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'userId': userId,
      'title': title,
      'message': message,
      'jobId': jobId,
      'status': status,
      'isRead': !isUnread,
      'read': !isUnread,
      'action_status': actionStatus,
      'type': type,
      'chatId': chatId,
      if (requestId.isNotEmpty) 'requestId': requestId,
      if (mentorId.isNotEmpty) 'mentorId': mentorId,
      'companyLogoUrl': companyLogoUrl,
      'createdAt': Timestamp.fromDate(createdAt),
    };
  }

  NotificationModel copyWith({
    String? id,
    String? userId,
    String? title,
    String? message,
    String? jobId,
    String? status,
    String? actionStatus,
    String? type,
    String? chatId,
    String? requestId,
    String? mentorId,
    String? companyLogoUrl,
    DateTime? createdAt,
  }) {
    return NotificationModel(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      title: title ?? this.title,
      message: message ?? this.message,
      jobId: jobId ?? this.jobId,
      status: status ?? this.status,
      actionStatus: actionStatus ?? this.actionStatus,
      type: type ?? this.type,
      chatId: chatId ?? this.chatId,
      requestId: requestId ?? this.requestId,
      mentorId: mentorId ?? this.mentorId,
      companyLogoUrl: companyLogoUrl ?? this.companyLogoUrl,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
