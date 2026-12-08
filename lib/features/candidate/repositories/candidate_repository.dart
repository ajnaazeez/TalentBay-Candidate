import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/models/candidate_model.dart';
import '../utils/profile_completion_calculator.dart';

final candidateRepositoryProvider = Provider(
  (ref) => CandidateRepository(
    FirebaseFirestore.instance,
    auth: FirebaseAuth.instance,
  ),
);

class CandidateRepository {
  final FirebaseFirestore _firestore;
  final FirebaseAuth? _auth;

  /// Fields controlled exclusively by the server / Firestore security rules.
  /// Clients must never include these keys in profile updates on `/candidates/{uid}`.
  static const Set<String> protectedServerFields = {
    'uid',
    'createdAt',
    'isPremium',
    'hasUsedTrial',
    'trialStartDate',
    'trialExpiryDate',
    'trialAiUsageCount',
    'activeReservationIds',
    'lastAiUsageAt',
    'careerGuidanceSeq',
    'latestCommittedGuidanceSeq',
    'subscriptionExpiryDate',
    'subscriptionStatus',
    'subscriptionPlanId',
    'appleSubscriptionId',
    'razorpaySubscriptionId',
    'razorpayPaymentId',
    'razorpayOrderId',
    'weeklyApplicationsCount',
    'weeklyApplicationsWindowStart',
    'weeklyApplicationsResetAt',
    'lastApplicationAt',
    'mockPremiumEnabled',
    'isAuthorizedTester',
    'latestGeneratedCv',
    'approvedMentors',
  };

  CandidateRepository(this._firestore, {FirebaseAuth? auth}) : _auth = auth;

  FirebaseAuth? get _effectiveAuth {
    if (_auth != null) return _auth;
    try {
      if (Firebase.apps.isNotEmpty) {
        return FirebaseAuth.instance;
      }
    } catch (_) {}
    return null;
  }

  /// Validates the authenticated session and verifies the caller owns [requestedUid].
  String _resolveAuthorizedTargetUid(String requestedUid) {
    final auth = _effectiveAuth;
    if (auth != null) {
      final currentUser = auth.currentUser;
      if (currentUser == null) {
        debugPrint(
          '[CandidateRepository] Rejected profile write: FirebaseAuth currentUser is null (session expired or signed out).',
        );
        throw FirebaseAuthException(
          code: 'user-token-expired',
          message: 'Your session has expired. Please sign in again.',
        );
      }
      if (requestedUid.isNotEmpty && requestedUid != currentUser.uid) {
        debugPrint(
          '[CandidateRepository] Blocked cross-user profile write: requestedUid=$requestedUid, authUid=${currentUser.uid}',
        );
        throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
          message: 'You do not have permission to modify another candidate\'s profile.',
        );
      }
      return currentUser.uid;
    }

    if (requestedUid.isEmpty) {
      throw ArgumentError('Candidate UID must not be empty when updating profile.');
    }
    return requestedUid;
  }

  Future<CandidateModel?> getCandidate(String uid) async {
    try {
      if (uid.isEmpty) return null;
      final doc = await _firestore.collection('candidates').doc(uid).get();
      if (doc.exists && doc.data() != null) {
        return CandidateModel.fromMap(doc.data()!, uid: doc.id);
      }
      return null;
    } catch (e) {
      rethrow;
    }
  }

  Stream<CandidateModel?> getCandidateStream(String uid) {
    if (uid.isEmpty) return Stream.value(null);

    return _firestore.collection('candidates').doc(uid).snapshots().asyncMap((
      snapshot,
    ) async {
      if (snapshot.exists && snapshot.data() != null) {
        return CandidateModel.fromMap(snapshot.data()!, uid: snapshot.id);
      }

      // If document does not exist yet for the authenticated user, ensure default candidate creation
      final user = _effectiveAuth?.currentUser;
      if (user != null && user.uid == uid) {
        final fallback = CandidateModel(
          uid: uid,
          email: user.email ?? '',
          phoneNumber: user.phoneNumber,
          createdAt: DateTime.now(),
          lastUpdated: DateTime.now(),
          isPremium: false,
          subscriptionStatus: 'none',
          hasUsedTrial: false,
        );
        try {
          await _firestore
              .collection('candidates')
              .doc(uid)
              .set(fallback.toFirestoreCreateMap(), SetOptions(merge: true));
        } catch (e) {
          debugPrint('[CandidateRepository] Initial candidate doc creation note: $e');
        }
        return fallback;
      }

      return null;
    });
  }

  Future<void> markSubscriptionExpired(String uid) async {
    try {
      await _firestore.collection('candidates').doc(uid).update({
        'isPremium': false,
        'subscriptionStatus': 'expired',
        'lastUpdated': DateTime.now().toIso8601String(),
      });
    } catch (_) {
      // Expiration is authoritatively handled server-side by verifyCandidateEntitlement
    }
  }

  /// Partially updates only [fields] on `/candidates/{uid}` without touching
  /// unrelated profile fields or server-protected keys.
  Future<void> updateCandidateFields(
    String uid,
    Map<String, dynamic> fields, {
    CandidateModel? updatedCandidate,
  }) async {
    final targetUid = _resolveAuthorizedTargetUid(uid);
    final payload = Map<String, dynamic>.from(fields)
      ..removeWhere((key, _) => protectedServerFields.contains(key));

    if (updatedCandidate != null) {
      payload['profileCompletionPercentage'] =
          ProfileCompletionCalculator.calculate(updatedCandidate);
    }
    payload['lastUpdated'] = DateTime.now().toIso8601String();

    await _executeAuthorizedUpdate(targetUid, payload);
  }

  Future<void> updateCandidate(CandidateModel candidate) async {
    final targetUid = _resolveAuthorizedTargetUid(candidate.uid);

    // Calculate profile completion percentage
    final completionPercentage = ProfileCompletionCalculator.calculate(
      candidate,
    );
    final updatedCandidate = candidate.copyWith(
      uid: targetUid,
      profileCompletionPercentage: completionPercentage,
      lastUpdated: DateTime.now(),
    );

    final data = updatedCandidate.toMap()
      ..removeWhere((key, _) => protectedServerFields.contains(key));

    await _executeAuthorizedUpdate(targetUid, data);
  }

  Future<void> _executeAuthorizedUpdate(
    String targetUid,
    Map<String, dynamic> data,
  ) async {
    try {
      await _firestore.collection('candidates').doc(targetUid).update(data);
    } on FirebaseException catch (e) {
      // If ID token expired mid-session, force-refresh once and retry.
      if (e.code == 'unauthenticated') {
        final currentUser = _effectiveAuth?.currentUser;
        if (currentUser != null) {
          try {
            await currentUser.getIdToken(true);
            await _firestore.collection('candidates').doc(targetUid).update(data);
            return;
          } catch (retryErr) {
            debugPrint(
              '[CandidateRepository] Retry after token refresh failed for uid=$targetUid: $retryErr',
            );
          }
        }
      }
      // If candidate document was never initialized yet, safely create it with rules-compliant fields.
      if (e.code == 'not-found') {
        final currentUser = _effectiveAuth?.currentUser;
        if (currentUser == null || currentUser.uid == targetUid) {
          final now = DateTime.now();
          final baseDoc = CandidateModel(
            uid: targetUid,
            email: currentUser?.email ?? '',
            phoneNumber: currentUser?.phoneNumber,
            createdAt: now,
            lastUpdated: now,
            isPremium: false,
            subscriptionStatus: 'none',
            hasUsedTrial: false,
          ).toFirestoreCreateMap();
          final safeCreatePayload = <String, dynamic>{
            ...baseDoc,
            ...data,
            'uid': targetUid,
            'isPremium': false,
            'subscriptionStatus': 'none',
            'hasUsedTrial': false,
          }..removeWhere(
              (key, _) =>
                  protectedServerFields.contains(key) &&
                  key != 'uid' &&
                  key != 'createdAt' &&
                  key != 'isPremium' &&
                  key != 'subscriptionStatus' &&
                  key != 'hasUsedTrial',
            );
          await _firestore
              .collection('candidates')
              .doc(targetUid)
              .set(safeCreatePayload);
          return;
        }
      }
      debugPrint(
        '[CandidateRepository] Update failed for uid=$targetUid '
        '(authUid=${_effectiveAuth?.currentUser?.uid}), '
        'code=${e.code}, message=${e.message}, keys=${data.keys.toList()}',
      );
      rethrow;
    } catch (e, st) {
      debugPrint(
        '[CandidateRepository] Unexpected error updating uid=$targetUid: $e\n$st',
      );
      rethrow;
    }
  }

  Future<void> addSavedJob(String uid, String jobId) async {
    final targetUid = _resolveAuthorizedTargetUid(uid);
    await _executeAuthorizedUpdate(targetUid, {
      'savedJobIds': FieldValue.arrayUnion([jobId]),
    });
  }

  Future<void> removeSavedJob(String uid, String jobId) async {
    final targetUid = _resolveAuthorizedTargetUid(uid);
    await _executeAuthorizedUpdate(targetUid, {
      'savedJobIds': FieldValue.arrayRemove([jobId]),
    });
  }
}
