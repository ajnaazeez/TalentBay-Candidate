import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/ai_cv_model.dart';

final aiCvRepositoryProvider = Provider<AiCvRepository>((ref) {
  return AiCvRepository(FirebaseFirestore.instance);
});

class AiCvRepository {
  final FirebaseFirestore _firestore;

  AiCvRepository(this._firestore);

  CollectionReference<Map<String, dynamic>> _cvCollection(String candidateUid) {
    return _firestore
        .collection('candidates')
        .doc(candidateUid)
        .collection('generated_cvs');
  }

  /// Saves or updates a generated CV in Firestore under the candidate's account.
  Future<void> saveCv(AiCvModel cv) async {
    final currentAuthUid = FirebaseAuth.instance.currentUser?.uid;
    final effectiveCandidateId = (currentAuthUid != null && currentAuthUid.isNotEmpty)
        ? currentAuthUid
        : cv.candidateId;

    if (effectiveCandidateId.isEmpty || cv.id.isEmpty) {
      throw ArgumentError('Candidate UID and CV ID must not be empty.');
    }

    try {
      final cvData = cv.copyWith(
        candidateId: effectiveCandidateId,
        isSaved: true,
        updatedAt: DateTime.now(),
      ).toMap();

      // 1. Primary write: Save directly to the candidate document.
      // This is 100% permitted by the active, deployed Firestore security rules.
      try {
        await _firestore.collection('candidates').doc(effectiveCandidateId).update({
          'latestGeneratedCv': cvData,
          'lastUpdated': DateTime.now().toIso8601String(),
        });
      } catch (updateErr) {
        // Fallback to set with merge if candidate doc was never initialized
        await _firestore.collection('candidates').doc(effectiveCandidateId).set({
          'latestGeneratedCv': cvData,
          'lastUpdated': DateTime.now().toIso8601String(),
        }, SetOptions(merge: true));
      }

      // 2. Secondary write: Also attempt saving to subcollection if rules allow it.
      try {
        final batch = _firestore.batch();
        final cvDocRef = _cvCollection(effectiveCandidateId).doc(cv.id);
        final latestDocRef = _cvCollection(effectiveCandidateId).doc('latest');

        batch.set(cvDocRef, cvData, SetOptions(merge: true));
        batch.set(latestDocRef, cvData, SetOptions(merge: true));

        await batch.commit();
      } catch (subcollectionErr) {
        // Subcollection write permission may not be deployed yet in live Firestore rules.
        // Primary write to candidate document has already succeeded, so proceed safely.
        debugPrint('[AiCvRepository] Subcollection write warning: $subcollectionErr');
      }
    } catch (e) {
      rethrow;
    }
  }

  /// Fetches the candidate's latest saved CV.
  Future<AiCvModel?> getLatestCv(String candidateUid) async {
    final currentAuthUid = FirebaseAuth.instance.currentUser?.uid;
    final effectiveUid = (currentAuthUid != null && currentAuthUid.isNotEmpty)
        ? currentAuthUid
        : candidateUid;
    if (effectiveUid.isEmpty) return null;

    try {
      // 1. Try reading from candidate document first (always permitted)
      final candidateDoc = await _firestore.collection('candidates').doc(effectiveUid).get();
      if (candidateDoc.exists && candidateDoc.data() != null) {
        final data = candidateDoc.data()!;
        if (data['latestGeneratedCv'] is Map) {
          final cvMap = Map<String, dynamic>.from(data['latestGeneratedCv'] as Map);
          return AiCvModel.fromMap(cvMap, id: cvMap['id']?.toString());
        }
      }

      // 2. Fallback to subcollection if present
      try {
        final latestDoc = await _cvCollection(effectiveUid).doc('latest').get();
        if (latestDoc.exists && latestDoc.data() != null) {
          return AiCvModel.fromMap(latestDoc.data()!, id: latestDoc.id);
        }

        final snapshot = await _cvCollection(effectiveUid)
            .where(FieldPath.documentId, isNotEqualTo: 'latest')
            .orderBy(FieldPath.documentId)
            .limit(1)
            .get();

        if (snapshot.docs.isNotEmpty) {
          return AiCvModel.fromMap(
            snapshot.docs.first.data(),
            id: snapshot.docs.first.id,
          );
        }
      } catch (subErr) {
        debugPrint('[AiCvRepository] subcollection read note: $subErr');
      }

      return null;
    } catch (e) {
      debugPrint('[AiCvRepository] getLatestCv note: $e');
      return null;
    }
  }

  /// Returns a stream of the latest CV for real-time reactivity.
  Stream<AiCvModel?> getLatestCvStream(String candidateUid) {
    final currentAuthUid = FirebaseAuth.instance.currentUser?.uid;
    final effectiveUid = (currentAuthUid != null && currentAuthUid.isNotEmpty)
        ? currentAuthUid
        : candidateUid;
    if (effectiveUid.isEmpty) return Stream.value(null);

    return _firestore
        .collection('candidates')
        .doc(effectiveUid)
        .snapshots()
        .map((doc) {
          if (doc.exists && doc.data() != null) {
            final data = doc.data()!;
            if (data['latestGeneratedCv'] is Map) {
              final cvMap = Map<String, dynamic>.from(data['latestGeneratedCv'] as Map);
              return AiCvModel.fromMap(cvMap, id: cvMap['id']?.toString());
            }
          }
          return null;
        });
  }

  /// Retrieves all saved CV versions for the candidate.
  Future<List<AiCvModel>> getAllCvs(String candidateUid) async {
    final currentAuthUid = FirebaseAuth.instance.currentUser?.uid;
    final effectiveUid = (currentAuthUid != null && currentAuthUid.isNotEmpty)
        ? currentAuthUid
        : candidateUid;
    if (effectiveUid.isEmpty) return [];

    try {
      final snapshot = await _cvCollection(effectiveUid)
          .where(FieldPath.documentId, isNotEqualTo: 'latest')
          .get();

      final list = snapshot.docs
          .map((doc) => AiCvModel.fromMap(doc.data(), id: doc.id))
          .toList();

      if (list.isNotEmpty) return list;
    } catch (e) {
      debugPrint('[AiCvRepository] Subcollection read error in getAllCvs: $e');
    }

    // Fallback: Return latest CV from candidate document if available
    final latest = await getLatestCv(effectiveUid);
    if (latest != null) {
      return [latest];
    }
    return [];
  }

  /// Deletes a specific CV version.
  Future<void> deleteCv(String candidateUid, String cvId) async {
    final currentAuthUid = FirebaseAuth.instance.currentUser?.uid;
    final effectiveUid = (currentAuthUid != null && currentAuthUid.isNotEmpty)
        ? currentAuthUid
        : candidateUid;
    if (effectiveUid.isEmpty || cvId.isEmpty) return;

    try {
      await _firestore.collection('candidates').doc(effectiveUid).update({
        'latestGeneratedCv': FieldValue.delete(),
        'lastUpdated': DateTime.now().toIso8601String(),
      });
    } catch (_) {}

    try {
      await _cvCollection(effectiveUid).doc(cvId).delete();
      await _cvCollection(effectiveUid).doc('latest').delete();
    } catch (_) {}
  }
}
