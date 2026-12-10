import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import '../models/mentorship_models.dart';

abstract class MentorshipRepositoryBase {
  Future<List<MentorPublicProfile>> fetchAvailableMentors();

  Future<String?> fetchMentorAvatarUrl(String mentorId);

  Stream<List<MentorshipRequestModel>> watchCandidateRequests(String candidateId);

  Future<String> submitMentorshipRequest({
    required String mentorId,
    required String candidateId,
    required String message,
    String? mentorshipGoals,
    List<String>? guidanceAreas,
  });

  Future<String?> respondToRequest({
    required String requestId,
    required MentorshipRequestStatus status,
  });

  Future<void> updateCandidateMentorshipProfile({
    required bool openToMentorship,
    required String mentorshipGoals,
    required List<String> guidanceAreas,
  });

  Stream<List<MentorChatThreadModel>> watchCandidateChats(String candidateId);

  Future<MentorChatThreadModel?> getChatById(String chatId);

  Stream<MentorChatThreadModel?> watchChatById(String chatId);

  Stream<List<MentorChatMessageModel>> watchMessages(String chatId);

  Future<void> sendMessage({
    required String chatId,
    required String senderId,
    required String content,
  });

  Future<void> blockUser({
    required String chatId,
    required String userId,
  });

  Future<void> unblockUser({
    required String chatId,
    required String userId,
  });

  Future<void> deleteMessage({
    required String chatId,
    required String messageId,
  });

  Future<void> editMessage({
    required String chatId,
    required String messageId,
    required String newContent,
  });

  Future<void> markChatRead(String chatId);
}

class MentorshipRepository implements MentorshipRepositoryBase {
  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;

  MentorshipRepository({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _functions = functions ?? FirebaseFunctions.instanceFor(region: 'us-central1');

  @override
  Future<List<MentorPublicProfile>> fetchAvailableMentors() async {
    final callable = _functions.httpsCallable('getAvailableMentors');
    final result = await callable.call();
    final data = Map<String, dynamic>.from((result.data as Map?) ?? {});
    final rawMentors = data['mentors'];
    if (rawMentors is! List) return const [];

    return rawMentors
        .whereType<Map>()
        .map((m) => MentorPublicProfile.fromMap(Map<String, dynamic>.from(m)))
        .where((m) => m.isAvailable && m.isEligible && m.uid.isNotEmpty)
        .toList();
  }

  @override
  Future<String?> fetchMentorAvatarUrl(String mentorId) async {
    final trimmedId = mentorId.trim();
    if (trimmedId.isEmpty) return null;
    try {
      final doc = await _firestore.collection('mentors').doc(trimmedId).get();
      final data = doc.data();
      if (!doc.exists || data == null) return null;
      final raw = (data['avatarUrl'] ?? data['photoUrl'])?.toString().trim() ?? '';
      return raw.isNotEmpty ? raw : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Stream<List<MentorshipRequestModel>> watchCandidateRequests(String candidateId) {
    return _firestore
        .collection('mentor_requests')
        .where('candidateId', isEqualTo: candidateId)
        .snapshots()
        .map((snapshot) {
      final list = snapshot.docs
          .map((doc) => MentorshipRequestModel.fromMap(doc.data(), docId: doc.id))
          .toList();
      list.sort((a, b) {
        final ta = a.updatedAt ?? a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final tb = b.updatedAt ?? b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return tb.compareTo(ta);
      });
      return list;
    });
  }

  @override
  Future<String> submitMentorshipRequest({
    required String mentorId,
    required String candidateId,
    required String message,
    String? mentorshipGoals,
    List<String>? guidanceAreas,
  }) async {
    final callable = _functions.httpsCallable('submitMentorshipRequest');
    final result = await callable.call({
      'mentorId': mentorId,
      'candidateId': candidateId,
      'initiatedBy': 'candidate',
      'message': message.trim(),
      if (mentorshipGoals != null) 'mentorshipGoals': mentorshipGoals.trim(),
      if (guidanceAreas != null) 'guidanceAreas': guidanceAreas,
    });
    final data = Map<String, dynamic>.from((result.data as Map?) ?? {});
    return data['requestId']?.toString() ?? buildMentorRequestId(mentorId, candidateId);
  }

  @override
  Future<String?> respondToRequest({
    required String requestId,
    required MentorshipRequestStatus status,
  }) async {
    final callable = _functions.httpsCallable('respondMentorshipRequest');
    final result = await callable.call({
      'requestId': requestId,
      'status': status.name,
    });
    final data = Map<String, dynamic>.from((result.data as Map?) ?? {});
    return data['chatId']?.toString();
  }

  @override
  Future<void> updateCandidateMentorshipProfile({
    required bool openToMentorship,
    required String mentorshipGoals,
    required List<String> guidanceAreas,
  }) async {
    final callable = _functions.httpsCallable('updateCandidateMentorshipProfile');
    await callable.call({
      'openToMentorship': openToMentorship,
      'mentorshipGoals': mentorshipGoals.trim(),
      'guidanceAreas': guidanceAreas,
    });
  }

  @override
  Stream<List<MentorChatThreadModel>> watchCandidateChats(String candidateId) {
    return _firestore
        .collection('mentor_chats')
        .where('candidateId', isEqualTo: candidateId)
        .snapshots()
        .map((snapshot) {
      final list = snapshot.docs
          .map((doc) => MentorChatThreadModel.fromMap(doc.data(), docId: doc.id))
          .toList();
      list.sort((a, b) {
        final ta = a.lastMessageTime ?? a.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final tb = b.lastMessageTime ?? b.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return tb.compareTo(ta);
      });
      return list;
    });
  }

  @override
  Future<MentorChatThreadModel?> getChatById(String chatId) async {
    final doc = await _firestore.collection('mentor_chats').doc(chatId).get();
    if (!doc.exists || doc.data() == null) return null;
    return MentorChatThreadModel.fromMap(doc.data()!, docId: doc.id);
  }

  @override
  Stream<MentorChatThreadModel?> watchChatById(String chatId) {
    final trimmed = chatId.trim();
    if (trimmed.isEmpty) return Stream.value(null);
    return _firestore.collection('mentor_chats').doc(trimmed).snapshots().map((doc) {
      if (!doc.exists || doc.data() == null) return null;
      return MentorChatThreadModel.fromMap(doc.data()!, docId: doc.id);
    });
  }

  String _resolveActorUid(String fallbackUid) {
    if (Firebase.apps.isNotEmpty) {
      final authUid = FirebaseAuth.instance.currentUser?.uid.trim() ?? '';
      if (authUid.isNotEmpty) return authUid;
    }
    return fallbackUid.trim();
  }

  @override
  Future<void> blockUser({
    required String chatId,
    required String userId,
  }) async {
    final trimmedUid = _resolveActorUid(userId);
    if (chatId.trim().isEmpty || trimmedUid.isEmpty) return;
    final chatRef = _firestore.collection('mentor_chats').doc(chatId.trim());
    await _firestore.runTransaction((tx) async {
      final snap = await tx.get(chatRef);
      if (!snap.exists) return;
      final data = snap.data() ?? {};
      final existing = (data['blockedBy'] is List)
          ? (data['blockedBy'] as List)
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList()
          : <String>[];
      if (!existing.contains(trimmedUid)) {
        existing.add(trimmedUid);
      }
      tx.update(chatRef, {
        'blockedBy': existing,
        'isBlocked': existing.isNotEmpty,
        'blockedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  @override
  Future<void> unblockUser({
    required String chatId,
    required String userId,
  }) async {
    final trimmedUid = _resolveActorUid(userId);
    if (chatId.trim().isEmpty || trimmedUid.isEmpty) return;
    final chatRef = _firestore.collection('mentor_chats').doc(chatId.trim());
    await _firestore.runTransaction((tx) async {
      final snap = await tx.get(chatRef);
      if (!snap.exists) return;
      final data = snap.data() ?? {};
      final existing = (data['blockedBy'] is List)
          ? (data['blockedBy'] as List)
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty && e != trimmedUid)
              .toList()
          : <String>[];
      tx.update(chatRef, {
        'blockedBy': existing,
        'isBlocked': existing.isNotEmpty,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  @override
  Stream<List<MentorChatMessageModel>> watchMessages(String chatId) {
    return _firestore
        .collection('mentor_chats')
        .doc(chatId)
        .collection('messages')
        .orderBy('timestamp', descending: false)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs
          .map((doc) => MentorChatMessageModel.fromMap(doc.data(), docId: doc.id))
          .toList();
    });
  }

  @override
  Future<void> sendMessage({
    required String chatId,
    required String senderId,
    required String content,
  }) async {
    final trimmed = content.trim();
    if (trimmed.isEmpty) return;

    final chatSnap = await _firestore.collection('mentor_chats').doc(chatId).get();
    if (chatSnap.exists && chatSnap.data() != null) {
      final thread = MentorChatThreadModel.fromMap(chatSnap.data()!, docId: chatSnap.id);
      if (thread.hasAnyBlock) {
        throw Exception(
          'Messaging is disabled because this conversation is blocked.',
        );
      }
    }

    final messagesRef = _firestore
        .collection('mentor_chats')
        .doc(chatId)
        .collection('messages');
    final newDoc = messagesRef.doc();
    await newDoc.set({
      'messageId': newDoc.id,
      'chatId': chatId,
      'senderId': senderId,
      'senderRole': 'candidate',
      'content': trimmed,
      'timestamp': FieldValue.serverTimestamp(),
      'isRead': false,
      'isEdited': false,
    });
  }

  @override
  Future<void> editMessage({
    required String chatId,
    required String messageId,
    required String newContent,
  }) async {
    final trimmed = newContent.trim();
    if (trimmed.isEmpty) return;

    await _firestore
        .collection('mentor_chats')
        .doc(chatId)
        .collection('messages')
        .doc(messageId)
        .update({
      'content': trimmed,
      'isEdited': true,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> deleteMessage({
    required String chatId,
    required String messageId,
  }) async {
    await _firestore
        .collection('mentor_chats')
        .doc(chatId)
        .collection('messages')
        .doc(messageId)
        .update({
      'content': kDeletedMentorMessageMarker,
      'isEdited': true,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> markChatRead(String chatId) async {
    try {
      await _firestore.collection('mentor_chats').doc(chatId).update({
        'unreadCountCandidate': 0,
      });
    } catch (_) {
      // Non-fatal if chat doc does not yet exist or is already 0
    }
  }
}
