import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/utils/phone_utils.dart';
import '../models/candidate_model.dart';

final authRepositoryProvider = Provider(
  (ref) => AuthRepository(FirebaseAuth.instance, FirebaseFirestore.instance),
);

class AuthRepository {
  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  final FirebaseFunctions? _injectedFunctions;

  FirebaseFunctions get _functions =>
      _injectedFunctions ?? FirebaseFunctions.instanceFor(region: 'us-central1');

  AuthRepository(
    this._auth,
    this._firestore, {
    FirebaseFunctions? functions,
  }) : _injectedFunctions = functions;

  Stream<User?> get authStateChanges => _auth.authStateChanges();

  Future<UserCredential> signInWithEmail(String email, String password) async {
    try {
      debugPrint('[LOGIN_DEBUG] Firebase sign-in started');

      final userCredential = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );

      debugPrint('[LOGIN_DEBUG] Firebase Auth sign-in SUCCESS');
      debugPrint('[LOGIN_DEBUG] UID: ${userCredential.user?.uid}');

      final user = userCredential.user;
      if (user != null) {
        debugPrint('[LOGIN_DEBUG] verifyUserRole started');
        await verifyUserRole(user);
        debugPrint('[LOGIN_DEBUG] verifyUserRole SUCCESS');
      }

      return userCredential;
    } on FirebaseAuthException catch (e) {
      debugPrint('[LOGIN_DEBUG] Firebase Auth error code: ${e.code}');
      debugPrint('[LOGIN_DEBUG] Firebase Auth error message: ${e.message}');
      rethrow;
    } catch (e, stackTrace) {
      debugPrint('[LOGIN_DEBUG] Other login error: $e');
      debugPrint('[LOGIN_DEBUG] StackTrace: $stackTrace');
      rethrow;
    }
  }
  Future<void> verifyUserRole(User user) async {
    final docSnapshots = await Future.wait([
      _firestore.collection('users').doc(user.uid).get(),
      _firestore.collection('candidates').doc(user.uid).get(),
    ]);
    final userDoc = docSnapshots[0];
    final candidateDoc = docSnapshots[1];

    String? fName;
    String? lName;
    if (user.displayName != null && user.displayName!.trim().isNotEmpty) {
      final parts = user.displayName!.trim().split(' ');
      fName = parts.first;
      if (parts.length > 1) {
        lName = parts.skip(1).join(' ');
      }
    }

    if (userDoc.exists) {
      final role = userDoc.data()?['role'];
      if (role != 'candidate') {
        await _auth.signOut();
        throw FirebaseAuthException(
          code: 'wrong-role',
          message: 'This email is already linked to a Recruiter account. Please use a different email address to register as a Candidate.',
        );
      }

      final uFName = userDoc.data()?['firstName'] ?? fName;
      final uLName = userDoc.data()?['lastName'] ?? lName;

      // If candidate user exists, ensure /candidates/{uid} document is also initialized
      if (!candidateDoc.exists) {
        final candidate = CandidateModel(
          uid: user.uid,
          email: user.email ?? '',
          phoneNumber: user.phoneNumber,
          firstName: uFName,
          lastName: uLName,
          createdAt: DateTime.now(),
          lastUpdated: DateTime.now(),
          isPremium: false,
          subscriptionStatus: 'none',
          hasUsedTrial: false,
        );
        await _firestore
            .collection('candidates')
            .doc(user.uid)
            .set(candidate.toFirestoreCreateMap());
      } else {
        // If candidate doc exists but has missing phone number or names, update them safely
        final data = candidateDoc.data()!;
        final updates = <String, dynamic>{};
        
        final existingPhone = data['phoneNumber'];
        if ((existingPhone == null || (existingPhone is String && existingPhone.isEmpty)) &&
            user.phoneNumber != null &&
            user.phoneNumber!.isNotEmpty) {
          updates['phoneNumber'] = user.phoneNumber;
        }

        if ((data['firstName'] == null || data['firstName'].toString().isEmpty) && uFName != null) {
          updates['firstName'] = uFName;
        }
        if ((data['lastName'] == null || data['lastName'].toString().isEmpty) && uLName != null) {
          updates['lastName'] = uLName;
        }

        if (updates.isNotEmpty) {
          updates['lastUpdated'] = DateTime.now().toIso8601String();
          await _firestore.collection('candidates').doc(user.uid).update(updates);
        }
      }
    } else {
      // Fallback: Check if it's a recruiter (since we are in candidate app)
      try {
        final recruiterDoc = await _firestore
            .collection('recruiters')
            .doc(user.uid)
            .get();
        if (recruiterDoc.exists) {
          await _auth.signOut();
          throw FirebaseAuthException(
            code: 'wrong-role',
            message: 'This email is already linked to a Recruiter account. Please use a different email address to register as a Candidate.',
          );
        }
      } catch (e) {
        if (e is FirebaseAuthException && e.code == 'wrong-role') rethrow;
      }

      // candidates/{uid} was already fetched in parallel docSnapshots
      if (!candidateDoc.exists) {
        // If not, check if an existing candidate profile was saved with this phone number
        Map<String, dynamic>? existingData;
        if (user.phoneNumber != null && user.phoneNumber!.trim().isNotEmpty) {
          final normalized = PhoneUtils.normalizeE164(user.phoneNumber!);
          try {
            final phoneQuery = await _firestore
                .collection('candidates')
                .where('phoneNumber', isEqualTo: normalized)
                .limit(1)
                .get();
            if (phoneQuery.docs.isNotEmpty) {
              existingData = phoneQuery.docs.first.data();
            } else {
              final digitsOnly = normalized.replaceAll(RegExp(r'\D'), '');
              final tenDigits = digitsOnly.length >= 10
                  ? digitsOnly.substring(digitsOnly.length - 10)
                  : digitsOnly;
              if (tenDigits.isNotEmpty) {
                final fallbackQuery = await _firestore
                    .collection('candidates')
                    .where('phoneNumber', isEqualTo: tenDigits)
                    .limit(1)
                    .get();
                if (fallbackQuery.docs.isNotEmpty) {
                  existingData = fallbackQuery.docs.first.data();
                }
              }
            }
          } catch (_) {}
        }

        if (existingData != null) {
          final candidate = CandidateModel.fromMap(existingData, uid: user.uid);
          await _firestore
              .collection('candidates')
              .doc(user.uid)
              .set(candidate.toFirestoreCreateMap());
        } else {
          final candidate = CandidateModel(
            uid: user.uid,
            email: user.email ?? '',
            phoneNumber: user.phoneNumber,
            firstName: fName,
            lastName: lName,
            createdAt: DateTime.now(),
            lastUpdated: DateTime.now(),
            isPremium: false,
            subscriptionStatus: 'none',
            hasUsedTrial: false,
          );
          await _firestore
              .collection('candidates')
              .doc(user.uid)
              .set(candidate.toFirestoreCreateMap());
        }
      }

      final userData = <String, dynamic>{
        'role': 'candidate',
        'email': user.email ?? '',
        'createdAt': FieldValue.serverTimestamp(),
      };
      if (fName != null) userData['firstName'] = fName;
      if (lName != null) userData['lastName'] = lName;
      if (user.phoneNumber != null && user.phoneNumber!.isNotEmpty) {
        userData['phoneNumber'] = user.phoneNumber;
      }

      await _firestore.collection('users').doc(user.uid).set(
        userData,
        SetOptions(merge: true),
      );
    }
  }

  Future<UserCredential> signInWithCredential(AuthCredential credential) async {
    final userCredential = await _auth.signInWithCredential(credential);
    if (userCredential.user != null) {
      await verifyUserRole(userCredential.user!);
    }
    return userCredential;
  }

  Future<UserCredential> signInWithPhoneOtp(PhoneAuthCredential credential) async {
    final userCredential = await _auth.signInWithCredential(credential);
    if (userCredential.user != null) {
      await verifyUserRole(userCredential.user!);
    }
    return userCredential;
  }

  /// Signs in with the SMS credential only. Profile linking is handled afterwards
  /// by [loginWithPhoneOtp], which maps the number back to the real account.
  Future<UserCredential> signInWithPhoneCredential(
    PhoneAuthCredential credential,
  ) {
    return _auth.signInWithCredential(credential);
  }

  Future<Map<String, dynamic>> loginWithPhoneOtp(String idToken) async {
    try {
      final callable = _functions.httpsCallable('loginWithPhoneOtp');
      final res = await callable.call({'idToken': idToken});
      final data = res.data;
      if (data is Map) {
        return Map<String, dynamic>.from(data);
      }
      throw Exception('Unexpected response while signing in with mobile number.');
    } on FirebaseFunctionsException catch (e) {
      throw FirebaseAuthException(
        code: e.code,
        message: e.message ?? 'Could not sign in with this mobile number.',
      );
    }
  }

  Future<void> syncPhoneToAccount({
    required String uid,
    required String phoneNumber,
  }) async {
    final currentUser = _auth.currentUser;
    if (currentUser == null) {
      throw FirebaseAuthException(
        code: 'user-token-expired',
        message: 'Your session has expired. Please sign in again.',
      );
    }
    if (uid.isEmpty || uid != currentUser.uid) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'You do not have permission to update another candidate\'s phone number.',
      );
    }

    final normalized = PhoneUtils.normalizeE164(phoneNumber);
    if (!PhoneUtils.isValidE164(normalized)) {
      throw Exception('Please enter a valid mobile number.');
    }
    final digits = PhoneUtils.lastTenDigits(normalized);
    final payload = <String, dynamic>{
      'phoneNumber': normalized,
      'phoneDigits': digits,
    };

    // 1. Update /candidates/{uid} using update() when present or rules-compliant create map when absent
    final candidateRef = _firestore.collection('candidates').doc(uid);
    final candidateSnap = await candidateRef.get();
    if (candidateSnap.exists) {
      await candidateRef.update({
        ...payload,
        'lastUpdated': DateTime.now().toIso8601String(),
      });
    } else {
      final candidate = CandidateModel(
        uid: uid,
        email: currentUser.email ?? '',
        phoneNumber: normalized,
        createdAt: DateTime.now(),
        lastUpdated: DateTime.now(),
        isPremium: false,
        subscriptionStatus: 'none',
        hasUsedTrial: false,
      );
      await candidateRef.set({
        ...candidate.toFirestoreCreateMap(),
        ...payload,
      });
    }

    // 2. Sync /users/{uid} respecting firestore.rules (`role == 'candidate'` on create & immutable `role` on update)
    try {
      final userRef = _firestore.collection('users').doc(uid);
      final userSnap = await userRef.get();
      if (!userSnap.exists) {
        await userRef.set({
          ...payload,
          'role': 'candidate',
          'email': currentUser.email ?? '',
          'createdAt': FieldValue.serverTimestamp(),
        });
      } else {
        final role = userSnap.data()?['role'];
        if (role == 'candidate') {
          await userRef.update(payload);
        } else if (role != null && role != 'candidate') {
          debugPrint('[AuthRepository] syncPhoneToAccount skipped /users/$uid due to non-candidate role=$role');
        } else {
          debugPrint('[AuthRepository] syncPhoneToAccount skipped /users/$uid because legacy doc is missing role');
        }
      }
    } catch (e) {
      debugPrint('[AuthRepository] Non-fatal /users/$uid phone sync warning: $e');
    }
  }

  /// Saves a verified mobile number and rejects numbers owned by another real account.
  Future<void> claimVerifiedPhone(String phoneNumber) async {
    try {
      final callable = _functions.httpsCallable('syncVerifiedPhone');
      await callable.call({'phoneNumber': phoneNumber});
    } on FirebaseFunctionsException catch (e) {
      throw FirebaseAuthException(
        code: e.code,
        message: e.message ?? 'Could not save this mobile number.',
      );
    }
  }

  Future<void> signUpWithEmail({
    required String email,
    required String password,
    String? firstName,
    String? lastName,
    String? phoneNumber,
  }) async {
    try {
      UserCredential userCredential = await _auth
          .createUserWithEmailAndPassword(email: email, password: password);

      final full = '${firstName ?? ''} ${lastName ?? ''}'.trim();
      if (full.isNotEmpty && userCredential.user != null) {
        await userCredential.user!.updateDisplayName(full);
      }

      final candidate = CandidateModel(
        uid: userCredential.user!.uid,
        email: email,
        firstName: firstName,
        lastName: lastName,
        phoneNumber: phoneNumber,
        createdAt: DateTime.now(),
        lastUpdated: DateTime.now(),
        isPremium: false,
        subscriptionStatus: 'none',
        hasUsedTrial: false,
      );

      await _firestore
          .collection('candidates')
          .doc(userCredential.user!.uid)
          .set(candidate.toFirestoreCreateMap());

      final userData = <String, dynamic>{
        'role': 'candidate',
        'email': email,
        'firstName': firstName,
        'lastName': lastName,
        'createdAt': FieldValue.serverTimestamp(),
      };
      if (phoneNumber != null && phoneNumber.trim().isNotEmpty) {
        final normalizedPhone = PhoneUtils.normalizeE164(phoneNumber);
        userData['phoneNumber'] = normalizedPhone;
        userData['phoneDigits'] = PhoneUtils.lastTenDigits(normalizedPhone);
      }

      await _firestore.collection('users').doc(userCredential.user!.uid).set(
            userData,
          );
    } catch (e) {
      rethrow;
    }
  }

  Future<void> updatePhoneNumber(PhoneAuthCredential credential) async {
    try {
      final user = _auth.currentUser;
      if (user == null) {
        throw Exception('No user is currently signed in');
      }
      final initialUid = user.uid;

      // Update phone number on currentUser
      await user.updatePhoneNumber(credential);

      // Reload to ensure token and user state reflect the newly linked phone number.
      // On iOS, the native FLTFirebaseAuthPlugin already executes reload internally;
      // catch and log transient reload exceptions so phone linking does not fail spuriously.
      try {
        await user.reload();
      } catch (reloadErr) {
        debugPrint(
            '[AuthRepository] user.reload notice after updatePhoneNumber: $reloadErr');
      }

      final updatedUser = _auth.currentUser;
      if (updatedUser != null && updatedUser.uid != initialUid) {
        throw Exception('Session UID mismatch during phone linking');
      }
    } catch (e) {
      rethrow;
    }
  }

  Future<void> verifyPhoneNumber({
    required String phoneNumber,
    required Function(String, int?) codeSent,
    required Function(FirebaseAuthException) verificationFailed,
    required Function(String) codeAutoRetrievalTimeout,
    Function(PhoneAuthCredential)? verificationCompleted,
    int? forceResendingToken,
  }) async {
    final masked =
        PhoneUtils.lastTenDigits(PhoneUtils.normalizeE164(phoneNumber));
    debugPrint(
        '[AuthRepository] Calling _auth.verifyPhoneNumber for digits ending $masked');
    await _auth.verifyPhoneNumber(
      phoneNumber: phoneNumber,
      forceResendingToken: forceResendingToken,
      verificationCompleted: (PhoneAuthCredential credential) async {
        debugPrint(
            '[AuthRepository] verifyPhoneNumber.verificationCompleted triggered');
        if (verificationCompleted != null) {
          verificationCompleted(credential);
        }
      },
      verificationFailed: (FirebaseAuthException e) {
        debugPrint(
            '[AuthRepository] verifyPhoneNumber.verificationFailed: [${e.code}] ${e.message}');
        verificationFailed(e);
      },
      codeSent: (verificationId, forceResendingToken) {
        debugPrint(
            '[AuthRepository] verifyPhoneNumber.codeSent triggered: token=$forceResendingToken');
        codeSent(verificationId, forceResendingToken);
      },
      codeAutoRetrievalTimeout: (verificationId) {
        debugPrint(
            '[AuthRepository] verifyPhoneNumber.codeAutoRetrievalTimeout triggered');
        codeAutoRetrievalTimeout(verificationId);
      },
    );
  }

  Future<void> signOut() async {
    await _auth.signOut();
  }

  Future<void> deleteAccount() async {
    try {
      final user = _auth.currentUser;
      if (user == null) {
        throw Exception('No user is currently signed in');
      }

      // Execute full server-side deletion of candidate Firestore documents,
      // Storage files (resumes & profile images), and Firebase Auth record.
      final callable = _functions.httpsCallable('deleteUserAccount');
      await callable.call();
      await _auth.signOut();
    } on FirebaseFunctionsException catch (e) {
      throw Exception(
        e.message ?? 'Failed to delete account: ${e.code}',
      );
    } catch (e) {
      rethrow;
    }
  }

  Future<void> sendPasswordResetEmail(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email);
    } catch (e) {
      rethrow;
    }
  }

  Future<void> sendEmailOtp(String email, {String? phoneNumber}) async {
    try {
      final callable = _functions.httpsCallable('sendEmailOtp');
      await callable.call({
        'email': email,
        if (phoneNumber != null && phoneNumber.trim().isNotEmpty)
          'phoneNumber': phoneNumber.trim(),
      });
    } on FirebaseFunctionsException catch (e) {
      throw Exception(e.message ?? 'Failed to send OTP code');
    } catch (e) {
      rethrow;
    }
  }

  Future<bool> verifyEmailOtp(String email, String otp) async {
    try {
      final callable = _functions.httpsCallable('verifyEmailOtp');
      final res = await callable.call({'email': email, 'otp': otp});
      final data = res.data;
      return data['verified'] == true;
    } on FirebaseFunctionsException catch (e) {
      throw Exception(e.message ?? 'Invalid OTP code');
    } catch (e) {
      rethrow;
    }
  }
}

