import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talentbay_candidate/features/auth/repositories/auth_repository.dart';

class _FakeUser extends Fake implements User {
  @override
  final String uid;

  _FakeUser(this.uid);
}

class _FakeFirebaseAuth extends Fake implements FirebaseAuth {
  User? _user;
  int signOutCallCount = 0;

  _FakeFirebaseAuth(this._user);

  @override
  User? get currentUser => _user;

  @override
  Future<void> signOut() async {
    signOutCallCount++;
    _user = null;
  }
}

class _FakeFirebaseFirestore extends Fake implements FirebaseFirestore {}

class _FakeHttpsCallableResult extends Fake
    implements HttpsCallableResult<dynamic> {
  @override
  final dynamic data;

  _FakeHttpsCallableResult(this.data);
}

class _FakeHttpsCallable extends Fake implements HttpsCallable {
  final Future<HttpsCallableResult<dynamic>> Function(dynamic parameters) onCall;

  _FakeHttpsCallable(this.onCall);

  @override
  Future<HttpsCallableResult<T>> call<T>([dynamic parameters]) async {
    final res = await onCall(parameters);
    return res as HttpsCallableResult<T>;
  }
}

class _FakeFirebaseFunctions extends Fake implements FirebaseFunctions {
  final List<String> calledFunctionNames = [];
  FirebaseFunctionsException? errorToThrow;

  @override
  HttpsCallable httpsCallable(
    String name, {
    HttpsCallableOptions? options,
  }) {
    calledFunctionNames.add(name);
    return _FakeHttpsCallable((_) async {
      if (errorToThrow != null) {
        throw errorToThrow!;
      }
      return _FakeHttpsCallableResult({'success': true});
    });
  }
}

void main() {
  group('AuthRepository.deleteAccount (Cloud Function backend delegation)', () {
    test('calls deleteUserAccount callable and signs out cleanly', () async {
      final auth = _FakeFirebaseAuth(_FakeUser('cand_uid_123'));
      final firestore = _FakeFirebaseFirestore();
      final functions = _FakeFirebaseFunctions();
      final repo = AuthRepository(auth, firestore, functions: functions);

      await repo.deleteAccount();

      expect(functions.calledFunctionNames, equals(['deleteUserAccount']));
      expect(auth.signOutCallCount, equals(1));
      expect(auth.currentUser, isNull);
    });

    test('throws when no user is signed in without calling backend', () async {
      final auth = _FakeFirebaseAuth(null);
      final firestore = _FakeFirebaseFirestore();
      final functions = _FakeFirebaseFunctions();
      final repo = AuthRepository(auth, firestore, functions: functions);

      await expectLater(repo.deleteAccount(), throwsException);
      expect(functions.calledFunctionNames, isEmpty);
      expect(auth.signOutCallCount, equals(0));
    });

    test('propagates FirebaseFunctionsException message and does not sign out on failure', () async {
      final auth = _FakeFirebaseAuth(_FakeUser('cand_uid_123'));
      final firestore = _FakeFirebaseFirestore();
      final functions = _FakeFirebaseFunctions()
        ..errorToThrow = FirebaseFunctionsException(
          code: 'internal',
          message: 'Backend cleanup failed',
        );
      final repo = AuthRepository(auth, firestore, functions: functions);

      await expectLater(
        repo.deleteAccount(),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            contains('Backend cleanup failed'),
          ),
        ),
      );
      expect(auth.signOutCallCount, equals(0));
      expect(auth.currentUser, isNotNull);
    });
  });
}
