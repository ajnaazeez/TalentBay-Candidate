import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import '../../notification/models/notification_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final notificationRepositoryProvider = Provider(
  (ref) => NotificationRepository(),
);

class NotificationRepository {
  final FirebaseFirestore? _injectedFirestore;
  final String _collectionName = 'notifications';

  NotificationRepository({FirebaseFirestore? firestore})
      : _injectedFirestore = firestore;

  FirebaseFirestore? get _firestoreOrNull {
    if (_injectedFirestore != null) return _injectedFirestore;
    if (Firebase.apps.isEmpty) return null;
    return FirebaseFirestore.instance;
  }

  FirebaseFirestore get _firestore {
    final instance = _firestoreOrNull;
    if (instance == null) {
      return FirebaseFirestore.instance;
    }
    return instance;
  }

  Future<void> saveNotification(NotificationModel notification) async {
    try {
      await _firestore
          .collection(_collectionName)
          .doc(notification.id)
          .set(notification.toMap());
    } catch (e) {
      throw Exception('Failed to save notification: $e');
    }
  }

  Stream<List<NotificationModel>> getUserNotifications(String userId) {
    final db = _firestoreOrNull;
    if (db == null) return Stream.value(const []);
    return db
        .collection(_collectionName)
        .where('userId', isEqualTo: userId)
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs.map((doc) {
            return NotificationModel.fromMap(doc.data(), doc.id);
          }).toList();
        });
  }

  Future<void> updateNotificationStatus(
    String notificationId,
    String status,
  ) async {
    final db = _firestoreOrNull;
    if (db == null || notificationId.trim().isEmpty) return;
    final isRead = status.trim().toLowerCase() == 'read';
    try {
      await db.collection(_collectionName).doc(notificationId).update({
        'status': status,
        'isRead': isRead,
        'read': isRead,
      });
    } catch (e) {
      throw Exception('Failed to update notification status: $e');
    }
  }

  /// Marks an explicit notification ID read, or matches recent unread
  /// mentorship notifications for the opened [chatId] / [requestId].
  Future<void> markMatchingNotificationsRead({
    required String userId,
    String? notificationId,
    String? chatId,
    String? requestId,
  }) async {
    final db = _firestoreOrNull;
    if (db == null) return;

    final trimmedId = notificationId?.trim() ?? '';
    final trimmedChatId = chatId?.trim() ?? '';
    final trimmedRequestId = requestId?.trim() ?? '';
    final trimmedUserId = userId.trim();

    if (trimmedId.isNotEmpty) {
      try {
        await db.collection(_collectionName).doc(trimmedId).update({
          'status': 'Read',
          'isRead': true,
          'read': true,
        });
        return;
      } catch (_) {
        // Fall through to query fallback if explicit id is stale or missing
      }
    }

    if (trimmedUserId.isEmpty ||
        (trimmedChatId.isEmpty && trimmedRequestId.isEmpty)) {
      return;
    }

    try {
      final snap = await db
          .collection(_collectionName)
          .where('userId', isEqualTo: trimmedUserId)
          .orderBy('createdAt', descending: true)
          .limit(30)
          .get();

      final batch = db.batch();
      var updates = 0;

      for (final doc in snap.docs) {
        final data = doc.data();
        final model = NotificationModel.fromMap(data, doc.id);
        if (!model.isUnread) continue;

        final matchesChat =
            trimmedChatId.isNotEmpty && model.chatId == trimmedChatId;
        final matchesRequest =
            trimmedRequestId.isNotEmpty && model.requestId == trimmedRequestId;
        if (!matchesChat && !matchesRequest) continue;

        batch.update(doc.reference, {
          'status': 'Read',
          'isRead': true,
          'read': true,
        });
        updates++;
      }

      if (updates > 0) {
        await batch.commit();
      }
    } catch (_) {
      // Non-fatal: never block navigation if marking read fails offline
    }
  }

  Future<void> updateNotificationActionStatus(
    String notificationId,
    String actionStatus,
  ) async {
    try {
      await _firestore.collection(_collectionName).doc(notificationId).update({
        'action_status': actionStatus,
      });
    } catch (e) {
      throw Exception('Failed to update notification action status: $e');
    }
  }

  Future<void> deleteNotification(String notificationId) async {
    try {
      await _firestore.collection(_collectionName).doc(notificationId).delete();
    } catch (e) {
      throw Exception('Failed to delete notification: $e');
    }
  }
}
