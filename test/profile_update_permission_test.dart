// ignore_for_file: subtype_of_sealed_class
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talentbay_candidate/core/utils/firebase_error_handler.dart';
import 'package:talentbay_candidate/features/auth/models/candidate_model.dart';
import 'package:talentbay_candidate/features/auth/repositories/auth_repository.dart';
import 'package:talentbay_candidate/features/candidate/models/profile_sections.dart';
import 'package:talentbay_candidate/features/candidate/repositories/candidate_repository.dart';
import 'package:talentbay_candidate/features/candidate/views/widgets/edit_skills_dialog.dart';
import 'package:talentbay_candidate/features/candidate/views/widgets/edit_summary_dialog.dart';

/// In-memory Firestore + Security Rules simulator mirroring `firestore.rules`
/// `/users/{userId}` and `/candidates/{candidateId}` create and update policies.
class _SimulatedRulesFirestore implements FirebaseFirestore {
  final Map<String, Map<String, dynamic>> candidatesDocs = {};
  final Map<String, Map<String, dynamic>> usersDocs = {};
  final _FakeFirebaseAuth auth;
  int unauthenticatedFailuresRemaining = 0;

  _SimulatedRulesFirestore(this.auth);

  static const Set<String> _protectedUpdateKeys = {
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
  };

  void _enforceCreateRules(String candidateId, Map<String, dynamic> resource) {
    final callerUid = auth.currentUser?.uid;
    if (callerUid == null || callerUid != candidateId) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'Caller does not have permission to create candidate/$candidateId.',
      );
    }

    final forbiddenKeysOnCreate = [
      'latestGeneratedCv',
      'trialStartDate',
      'trialExpiryDate',
      'trialAiUsageCount',
      'activeReservationIds',
      'subscriptionPlanId',
      'mockPremiumEnabled',
      'isAuthorizedTester',
    ];
    for (final k in forbiddenKeysOnCreate) {
      if (resource.containsKey(k)) {
        throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
          message: 'Forbidden key "$k" in candidate create.',
        );
      }
    }
    if (resource.containsKey('isPremium') && resource['isPremium'] != false) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'isPremium must be false on create.',
      );
    }
  }

  void _enforceUpdateRules(
    String candidateId,
    Map<String, dynamic> existing,
    Map<String, dynamic> next,
  ) {
    final callerUid = auth.currentUser?.uid;
    if (callerUid == null || callerUid != candidateId) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'Caller $callerUid cannot update candidate/$candidateId.',
      );
    }

    final affectedKeys = <String>{};
    for (final k in {...existing.keys, ...next.keys}) {
      if (existing[k] != next[k]) {
        affectedKeys.add(k);
      }
    }

    for (final k in _protectedUpdateKeys) {
      if (affectedKeys.contains(k)) {
        throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
          message: 'Protected key "$k" cannot be modified by client.',
        );
      }
    }

    if (affectedKeys.contains('latestGeneratedCv')) {
      final isPaid = existing['isPremium'] == true &&
          existing['subscriptionStatus'] != null &&
          existing['subscriptionStatus'] != 'trial' &&
          existing['subscriptionStatus'] != 'expired' &&
          existing['subscriptionStatus'] != 'none' &&
          existing['subscriptionPlanId'] != '7_days_trial' &&
          existing['subscriptionPlanId'] != 'free_trial_7d';
      if (!isPaid) {
        throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
          message: 'latestGeneratedCv requires active paid subscription.',
        );
      }
    }
  }

  void _enforceUserCreateRules(String userId, Map<String, dynamic> resource) {
    final callerUid = auth.currentUser?.uid;
    if (callerUid == null || callerUid != userId) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'Caller cannot create users/$userId.',
      );
    }
    if (resource['role'] != 'candidate') {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'users/$userId create requires role == candidate.',
      );
    }
    for (final k in ['subscriptionPlanId', 'mockPremiumEnabled', 'isAuthorizedTester']) {
      if (resource.containsKey(k)) {
        throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
          message: 'Forbidden key "$k" in users/$userId create.',
        );
      }
    }
  }

  void _enforceUserUpdateRules(
    String userId,
    Map<String, dynamic> existing,
    Map<String, dynamic> next,
  ) {
    final callerUid = auth.currentUser?.uid;
    if (callerUid == null || callerUid != userId) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'Caller cannot update users/$userId.',
      );
    }
    if (!existing.containsKey('role') || next['role'] != existing['role']) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'users/$userId role must exist and remain unchanged.',
      );
    }
    for (final k in ['isPremium', 'subscriptionPlanId', 'mockPremiumEnabled', 'isAuthorizedTester']) {
      if (existing[k] != next[k]) {
        throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
          message: 'Protected key "$k" cannot be modified on users/$userId.',
        );
      }
    }
  }

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) {
    if (collectionPath != 'candidates' && collectionPath != 'users') {
      throw UnimplementedError('Unexpected collection: $collectionPath');
    }
    return _FakeCollectionReference(this, collectionPath);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCollectionReference
    implements CollectionReference<Map<String, dynamic>> {
  final _SimulatedRulesFirestore db;
  final String collectionPath;

  _FakeCollectionReference(this.db, this.collectionPath);

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) {
    return _FakeDocumentReference(db, collectionPath, path ?? '');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDocumentReference
    implements DocumentReference<Map<String, dynamic>> {
  final _SimulatedRulesFirestore db;
  final String collectionPath;
  @override
  final String id;

  _FakeDocumentReference(this.db, this.collectionPath, this.id);

  Map<String, Map<String, dynamic>> get _store =>
      collectionPath == 'users' ? db.usersDocs : db.candidatesDocs;

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([GetOptions? options]) async {
    return _FakeDocumentSnapshot(id, _store[id]);
  }

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    final existing = _store[id];
    if (existing == null) {
      if (collectionPath == 'users') {
        db._enforceUserCreateRules(id, data);
      } else {
        db._enforceCreateRules(id, data);
      }
      _store[id] = Map<String, dynamic>.from(data);
    } else {
      final merged = Map<String, dynamic>.from(existing)..addAll(data);
      if (collectionPath == 'users') {
        db._enforceUserUpdateRules(id, existing, merged);
      } else {
        db._enforceUpdateRules(id, existing, merged);
      }
      _store[id] = merged;
    }
  }

  @override
  Future<void> update(Map<Object, Object?> data) async {
    if (db.unauthenticatedFailuresRemaining > 0) {
      db.unauthenticatedFailuresRemaining--;
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unauthenticated',
        message: 'Auth token expired.',
      );
    }
    final existing = _store[id];
    if (existing == null) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'not-found',
        message: 'No document to update: $collectionPath/$id',
      );
    }
    final typed = data.map((k, v) => MapEntry(k.toString(), v));
    final next = Map<String, dynamic>.from(existing)..addAll(typed);
    if (collectionPath == 'users') {
      db._enforceUserUpdateRules(id, existing, next);
    } else {
      db._enforceUpdateRules(id, existing, next);
    }
    _store[id] = next;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDocumentSnapshot implements DocumentSnapshot<Map<String, dynamic>> {
  @override
  final String id;
  final Map<String, dynamic>? _data;

  _FakeDocumentSnapshot(this.id, this._data);

  @override
  bool get exists => _data != null;

  @override
  Map<String, dynamic>? data() =>
      _data == null ? null : Map<String, dynamic>.from(_data);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeUser implements User {
  @override
  final String uid;
  @override
  final String? email;
  @override
  final String? phoneNumber;
  int tokenRefreshCalls = 0;

  _FakeUser({required this.uid, this.email, this.phoneNumber});

  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async {
    if (forceRefresh) tokenRefreshCalls++;
    return 'fake-token-$uid';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFirebaseAuth implements FirebaseAuth {
  User? _currentUser;

  _FakeFirebaseAuth([this._currentUser]);

  void signInAs(_FakeUser? user) {
    _currentUser = user;
  }

  @override
  User? get currentUser => _currentUser;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakeFirebaseAuth fakeAuth;
  late _SimulatedRulesFirestore fakeDb;
  late CandidateRepository repo;

  setUp(() {
    fakeAuth = _FakeFirebaseAuth(
      _FakeUser(uid: 'cand_user_1', email: 'candidate@talentbay.in'),
    );
    fakeDb = _SimulatedRulesFirestore(fakeAuth);
    repo = CandidateRepository(fakeDb, auth: fakeAuth);

    // Seed an existing Firestore candidate document WITHOUT mockPremiumEnabled/
    // isAuthorizedTester (exactly like legacy/production docs that failed rules).
    fakeDb.candidatesDocs['cand_user_1'] = {
      'uid': 'cand_user_1',
      'email': 'candidate@talentbay.in',
      'firstName': 'Aarav',
      'lastName': 'Sharma',
      'isPremium': false,
      'subscriptionStatus': 'none',
      'hasUsedTrial': false,
      'skills': [
        {'name': 'HR Organizational Skills', 'type': 'Primary', 'level': 'Intermediate'},
      ],
      'bio': null,
      'aboutMe': null,
      'workExperience': [
        {
          'id': 'exp_1',
          'companyName': 'Acme HR',
          'jobTitle': 'HR Specialist',
          'startDate': '2023-01-01T00:00:00.000',
          'isCurrent': true,
          'description': 'Talent acquisition',
        }
      ],
      'createdAt': '2026-01-15T10:00:00.000',
      'lastUpdated': '2026-01-15T10:00:00.000',
    };
  });

  group('Root Cause Fix – Candidate Profile Update Permission & Ownership', () {
    test('updateCandidate strips mockPremiumEnabled, isAuthorizedTester, latestGeneratedCv, uid, createdAt', () async {
      final loaded = await repo.getCandidate('cand_user_1');
      expect(loaded, isNotNull);

      // Before the fix, calling updateCandidate failed with permission-denied
      // because CandidateModel.toMap() included mockPremiumEnabled & isAuthorizedTester.
      await repo.updateCandidate(
        loaded!.copyWith(
          bio: 'Senior HR Partner',
          aboutMe: '8+ years scaling hiring pipelines.',
        ),
      );

      final persisted = fakeDb.candidatesDocs['cand_user_1']!;
      expect(persisted['bio'], equals('Senior HR Partner'));
      expect(persisted['aboutMe'], equals('8+ years scaling hiring pipelines.'));
      expect(persisted.containsKey('mockPremiumEnabled'), isFalse);
      expect(persisted.containsKey('isAuthorizedTester'), isFalse);
      expect(persisted['createdAt'], equals('2026-01-15T10:00:00.000'));
    });

    test('1-3. CV Headline: add, edit, save without changes, and preserve unrelated fields', () async {
      final initial = await repo.getCandidate('cand_user_1');

      // 1. Add a new CV Headline
      await repo.updateCandidateFields(
        initial!.uid,
        {
          'bio': 'Lead Flutter Architect',
          'aboutMe': 'Building cross-platform mobile apps.',
        },
        updatedCandidate: initial.copyWith(
          bio: 'Lead Flutter Architect',
          aboutMe: 'Building cross-platform mobile apps.',
        ),
      );

      var reloaded = await repo.getCandidate('cand_user_1');
      expect(reloaded!.bio, equals('Lead Flutter Architect'));
      expect(reloaded.aboutMe, equals('Building cross-platform mobile apps.'));
      // Unrelated fields remain intact
      expect(reloaded.firstName, equals('Aarav'));
      expect(reloaded.skills.length, equals(1));
      expect(reloaded.workExperience.length, equals(1));

      // 2. Edit existing CV Headline
      await repo.updateCandidateFields(
        reloaded.uid,
        {
          'bio': 'Principal Mobile Engineer',
          'aboutMe': 'Android & iOS specialist.',
        },
        updatedCandidate: reloaded.copyWith(
          bio: 'Principal Mobile Engineer',
          aboutMe: 'Android & iOS specialist.',
        ),
      );

      reloaded = await repo.getCandidate('cand_user_1');
      expect(reloaded!.bio, equals('Principal Mobile Engineer'));
      expect(reloaded.aboutMe, equals('Android & iOS specialist.'));

      // 3. Save without changing existing headline
      await repo.updateCandidateFields(
        reloaded.uid,
        {
          'bio': reloaded.bio,
          'aboutMe': reloaded.aboutMe,
        },
        updatedCandidate: reloaded,
      );

      reloaded = await repo.getCandidate('cand_user_1');
      expect(reloaded!.bio, equals('Principal Mobile Engineer'));
      expect(reloaded.aboutMe, equals('Android & iOS specialist.'));
    });

    test('4-7. Key Skills: add multiple, remove, persist across reload & logout/login', () async {
      var candidate = await repo.getCandidate('cand_user_1');

      // 4. Add multiple Key Skills
      final addedSkills = [
        ...candidate!.skills,
        Skill(name: 'Flutter', type: 'Primary', level: 'Expert'),
        Skill(name: 'Firebase', type: 'Primary', level: 'Advanced'),
      ];
      await repo.updateCandidateFields(
        candidate.uid,
        {'skills': addedSkills.map((s) => s.toMap()).toList()},
        updatedCandidate: candidate.copyWith(skills: addedSkills),
      );

      // 6. Navigate away and reload
      candidate = await repo.getCandidate('cand_user_1');
      expect(
        candidate!.skills.map((s) => s.name),
        containsAll(['HR Organizational Skills', 'Flutter', 'Firebase']),
      );

      // 5. Remove a Key Skill
      final reducedSkills =
          candidate.skills.where((s) => s.name != 'Firebase').toList();
      await repo.updateCandidateFields(
        candidate.uid,
        {'skills': reducedSkills.map((s) => s.toMap()).toList()},
        updatedCandidate: candidate.copyWith(skills: reducedSkills),
      );

      // 7. Simulate logout (rejected when signed out) & login again (persisted)
      fakeAuth.signInAs(null);
      await expectLater(
        () => repo.updateCandidateFields(candidate!.uid, {'bio': 'Should fail'}),
        throwsA(
          isA<FirebaseAuthException>().having(
            (e) => e.code,
            'code',
            'user-token-expired',
          ),
        ),
      );

      // Log back in as same user
      fakeAuth.signInAs(
        _FakeUser(uid: 'cand_user_1', email: 'candidate@talentbay.in'),
      );
      final afterRelogin = await repo.getCandidate('cand_user_1');
      expect(
        afterRelogin!.skills.map((s) => s.name),
        equals(['HR Organizational Skills', 'Flutter']),
      );
      expect(afterRelogin.workExperience.first.companyName, equals('Acme HR'));
    });

    test('8. Cross-user isolation: candidate cannot modify another candidate profile', () async {
      fakeDb.candidatesDocs['cand_user_2'] = {
        'uid': 'cand_user_2',
        'email': 'other@talentbay.in',
        'bio': 'Original Bio',
        'isPremium': false,
        'subscriptionStatus': 'none',
      };

      await expectLater(
        () => repo.updateCandidateFields('cand_user_2', {'bio': 'Hacked Bio'}),
        throwsA(
          isA<FirebaseException>().having(
            (e) => e.code,
            'code',
            'permission-denied',
          ),
        ),
      );

      expect(fakeDb.candidatesDocs['cand_user_2']!['bio'], equals('Original Bio'));
    });

    test('Retries once with refreshed ID token when Firestore throws unauthenticated', () async {
      fakeDb.unauthenticatedFailuresRemaining = 1;
      final user = fakeAuth.currentUser! as _FakeUser;

      await repo.updateCandidateFields('cand_user_1', {'bio': 'Refreshed Session'});

      expect(user.tokenRefreshCalls, equals(1));
      expect(fakeDb.candidatesDocs['cand_user_1']!['bio'], equals('Refreshed Session'));
    });

    test('CandidateModel.fromMap prefers explicit Firestore document uid over stale map uid', () {
      final candidate = CandidateModel.fromMap(
        {
          'uid': 'legacy_stale_uid',
          'email': 'user@talentbay.in',
          'createdAt': '2026-01-01T00:00:00.000',
          'lastUpdated': '2026-01-01T00:00:00.000',
        },
        uid: 'canonical_auth_uid',
      );
      expect(candidate.uid, equals('canonical_auth_uid'));
    });

    test('CandidateModel.toFirestoreCreateMap passes firestore.rules allow create check', () async {
      fakeAuth.signInAs(
        _FakeUser(uid: 'new_cand_uid', email: 'new@talentbay.in'),
      );
      final newCandidate = CandidateModel(
        uid: 'new_cand_uid',
        email: 'new@talentbay.in',
        firstName: 'Neha',
        lastName: 'Verma',
        createdAt: DateTime.now(),
        lastUpdated: DateTime.now(),
        isPremium: true, // Even if somehow flagged in memory, create map enforces safe defaults
        mockPremiumEnabled: true,
        isAuthorizedTester: true,
        latestGeneratedCv: const {'id': 'cv_1'},
      );

      await fakeDb
          .collection('candidates')
          .doc('new_cand_uid')
          .set(newCandidate.toFirestoreCreateMap());

      expect(fakeDb.candidatesDocs.containsKey('new_cand_uid'), isTrue);
      expect(fakeDb.candidatesDocs['new_cand_uid']!['isPremium'], isFalse);
      expect(
        fakeDb.candidatesDocs['new_cand_uid']!.containsKey('mockPremiumEnabled'),
        isFalse,
      );
    });

    test('FirebaseErrorHandler maps user-token-expired cleanly', () {
      final msg = FirebaseErrorHandler.getMessage(
        FirebaseAuthException(code: 'user-token-expired'),
      );
      expect(msg, equals('Your session has expired. Please sign in again.'));
    });

    test('Employment, Education, Projects, Personal Info, and consecutive partial updates preserve all unrelated data', () async {
      var cand = await repo.getCandidate('cand_user_1');

      // Add & edit Employment Details
      final updatedExp = [
        ...cand!.workExperience,
        WorkExperience(
          id: 'exp_2',
          companyName: 'TalentBay Labs',
          jobTitle: 'Senior HR Lead',
          startDate: DateTime(2024, 2, 1),
          isCurrent: true,
          description: 'Leading engineering hiring',
        ),
      ];
      await repo.updateCandidateFields(
        cand.uid,
        {'workExperience': updatedExp.map((e) => e.toMap()).toList()},
        updatedCandidate: cand.copyWith(workExperience: updatedExp),
      );

      // Add Education
      cand = await repo.getCandidate('cand_user_1');
      final eduList = [
        Education(
          id: 'edu_1',
          institution: 'Christ University',
          degree: 'MSW',
          fieldOfStudy: 'Human Resources',
          startYear: 2020,
          endYear: 2022,
        ),
      ];
      await repo.updateCandidateFields(
        cand!.uid,
        {'education': eduList.map((e) => e.toMap()).toList()},
        updatedCandidate: cand.copyWith(education: eduList),
      );

      // Add Project
      cand = await repo.getCandidate('cand_user_1');
      final projList = [
        Project(
          id: 'proj_1',
          title: 'Campus Hiring Portal',
          role: 'Lead Coordinator',
          description: 'Automated campus screening',
          technologies: ['ATS', 'Analytics'],
        ),
      ];
      await repo.updateCandidateFields(
        cand!.uid,
        {'projects': projList.map((p) => p.toMap()).toList()},
        updatedCandidate: cand.copyWith(projects: projList),
      );

      // Update Personal Info + Languages
      cand = await repo.getCandidate('cand_user_1');
      await repo.updateCandidateFields(
        cand!.uid,
        {
          'firstName': 'Rose',
          'lastName': 'Taniya',
          'languages': {'English': 'Advanced', 'Malayalam': 'Native'},
          'photoUrl': '',
        },
        updatedCandidate: cand.copyWith(
          firstName: 'Rose',
          lastName: 'Taniya',
          languages: {'English': 'Advanced', 'Malayalam': 'Native'},
          photoUrl: '',
        ),
      );

      final persisted = await repo.getCandidate('cand_user_1');
      expect(persisted!.workExperience.length, equals(2));
      expect(persisted.education.length, equals(1));
      expect(persisted.projects.length, equals(1));
      expect(persisted.firstName, equals('Rose'));
      expect(persisted.languages['Malayalam'], equals('Native'));
      expect(persisted.photoUrl, equals(''));
      expect(persisted.isPremium, isFalse);
    });

    test('Candidate cannot modify protected subscription or administrative fields even if passed in map', () async {
      await repo.updateCandidateFields(
        'cand_user_1',
        {
          'bio': 'Updated Bio',
          'isPremium': true,
          'subscriptionStatus': 'active',
          'subscriptionPlanId': '6_months',
          'mockPremiumEnabled': true,
          'isAuthorizedTester': true,
          'weeklyApplicationsCount': 0,
          'latestGeneratedCv': {'id': 'hacked'},
        },
      );

      final doc = fakeDb.candidatesDocs['cand_user_1']!;
      expect(doc['bio'], equals('Updated Bio'));
      expect(doc['isPremium'], isFalse);
      expect(doc['subscriptionStatus'], equals('none'));
      expect(doc.containsKey('mockPremiumEnabled'), isFalse);
      expect(doc.containsKey('isAuthorizedTester'), isFalse);
      expect(doc.containsKey('latestGeneratedCv'), isFalse);
    });

    test('New candidate with missing Firestore document succeeds via safe create fallback on update', () async {
      fakeAuth.signInAs(_FakeUser(uid: 'brand_new_uid', email: 'brandnew@talentbay.in'));

      await repo.updateCandidateFields(
        'brand_new_uid',
        {'bio': 'Fresh Graduate', 'aboutMe': 'Ready to contribute.'},
      );

      final doc = fakeDb.candidatesDocs['brand_new_uid']!;
      expect(doc['bio'], equals('Fresh Graduate'));
      expect(doc['isPremium'], isFalse);
      expect(doc['subscriptionStatus'], equals('none'));
      expect(doc.containsKey('mockPremiumEnabled'), isFalse);
    });

    test('AuthRepository.syncPhoneToAccount handles missing users doc and legacy users doc without role safely', () async {
      final authRepo = AuthRepository(fakeAuth, fakeDb);

      // 1. Missing /users/{uid} document (created with role: candidate)
      await authRepo.syncPhoneToAccount(
        uid: 'cand_user_1',
        phoneNumber: '+919496914354',
      );
      expect(fakeDb.candidatesDocs['cand_user_1']!['phoneNumber'], equals('+919496914354'));
      expect(fakeDb.usersDocs['cand_user_1']!['role'], equals('candidate'));
      expect(fakeDb.usersDocs['cand_user_1']!['phoneDigits'], equals('9496914354'));

      // 2. Existing /users/{uid} with role: candidate updates cleanly
      await authRepo.syncPhoneToAccount(
        uid: 'cand_user_1',
        phoneNumber: '+919876543210',
      );
      expect(fakeDb.usersDocs['cand_user_1']!['phoneNumber'], equals('+919876543210'));

      // 3. Legacy /users/{uid} missing role does not fail candidate profile save
      fakeDb.usersDocs['cand_user_1'] = {'email': 'candidate@talentbay.in'};
      await authRepo.syncPhoneToAccount(
        uid: 'cand_user_1',
        phoneNumber: '+919111111111',
      );
      expect(fakeDb.candidatesDocs['cand_user_1']!['phoneNumber'], equals('+919111111111'));
    });

    test('addSavedJob and removeSavedJob enforce candidate UID ownership', () async {
      await expectLater(
        () => repo.addSavedJob('cand_user_2', 'job_123'),
        throwsA(
          isA<FirebaseException>().having(
            (e) => e.code,
            'code',
            'permission-denied',
          ),
        ),
      );
    });
  });

  group('UI Dialog Flows – CV Headline & Key Skills', () {
    testWidgets('EditSummaryDialog saves new and unchanged CV Headline values', (tester) async {
      String? savedBio;
      String? savedAbout;

      Future<void> openSummaryDialog() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () {
                    showDialog(
                      context: context,
                      builder: (_) => EditSummaryDialog(
                        initialBio: 'Initial Headline',
                        initialAboutMe: 'Initial About Me',
                        onSave: (bio, about) {
                          savedBio = bio;
                          savedAbout = about;
                        },
                      ),
                    );
                  },
                  child: const Text('OPEN_SUMMARY'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('OPEN_SUMMARY'));
        await tester.pumpAndSettle();
      }

      // Save without changing
      await openSummaryDialog();
      await tester.tap(find.text('SAVE'));
      await tester.pumpAndSettle();
      expect(savedBio, equals('Initial Headline'));
      expect(savedAbout, equals('Initial About Me'));

      // Re-open and edit
      await tester.tap(find.text('OPEN_SUMMARY'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Staff Flutter Engineer');
      await tester.enterText(fields.at(1), 'Specialized in Dart & Firebase.');
      await tester.tap(find.text('SAVE'));
      await tester.pumpAndSettle();

      expect(savedBio, equals('Staff Flutter Engineer'));
      expect(savedAbout, equals('Specialized in Dart & Firebase.'));
    });

    testWidgets('EditSkillsDialog adds multiple skills, commits pending input on SAVE, and removes skills', (tester) async {
      List<Skill> savedSkills = [];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  showDialog(
                    context: context,
                    builder: (_) => EditSkillsDialog(
                      initialSkills: [
                        Skill(name: 'Dart', type: 'Primary', level: 'Expert'),
                      ],
                      onSave: (skills) => savedSkills = skills,
                    ),
                  );
                },
                child: const Text('OPEN_SKILLS'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OPEN_SKILLS'));
      await tester.pumpAndSettle();

      // Add Flutter via '+' button
      await tester.enterText(find.byType(TextField), 'Flutter');
      await tester.tap(find.byIcon(Icons.add_circle));
      await tester.pump();

      // Remove Dart via Chip delete icon
      await tester.tap(find.byIcon(Icons.close).first);
      await tester.pump();

      // Type Firebase and press SAVE directly without tapping '+'
      await tester.enterText(find.byType(TextField), 'Firebase');
      await tester.tap(find.text('SAVE'));
      await tester.pumpAndSettle();

      expect(
        savedSkills.map((s) => s.name).toList(),
        equals(['Flutter', 'Firebase']),
      );
    });
  });
}
