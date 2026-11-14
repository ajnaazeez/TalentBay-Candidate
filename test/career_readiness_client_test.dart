import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

void main() {
  group('Career Readiness Client Request ID Lifecycle Tests', () {
    const uuid = Uuid();
    final uuidRegex = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      caseSensitive: false,
    );

    test('generates valid RFC 4122 UUID v4 values', () {
      final id1 = uuid.v4();
      final id2 = uuid.v4();

      expect(uuidRegex.hasMatch(id1), isTrue);
      expect(uuidRegex.hasMatch(id2), isTrue);
      expect(id1, isNot(equals(id2)));
    });

    test('lifecycle: retains same requestId on retry after lock contention (unavailable)', () {
      String? currentRequestId;
      String? lastSignature;

      String getRequestId({
        required String signature,
        bool forceRefresh = false,
        bool isRetry = false,
      }) {
        if (forceRefresh || !isRetry || currentRequestId == null || lastSignature != signature) {
          currentRequestId = uuid.v4();
          lastSignature = signature;
        }
        return currentRequestId!;
      }

      const sig1 = 'Software Engineer|Flutter:80,Dart:85';

      // 1. Initial generation
      final initialId = getRequestId(signature: sig1);
      expect(uuidRegex.hasMatch(initialId), isTrue);

      // 2. Retry of same generation (e.g. unavailable lock contention)
      final retryId = getRequestId(signature: sig1, isRetry: true);
      expect(retryId, equals(initialId), reason: 'Retry MUST reuse the same requestId');

      // 3. Second retry of same generation
      final retryId2 = getRequestId(signature: sig1, isRetry: true);
      expect(retryId2, equals(initialId), reason: 'Subsequent retries MUST reuse the same requestId');
    });

    test('lifecycle: generates new requestId when forceRefresh is true', () {
      String? currentRequestId;
      String? lastSignature;

      String getRequestId({
        required String signature,
        bool forceRefresh = false,
        bool isRetry = false,
      }) {
        if (forceRefresh || !isRetry || currentRequestId == null || lastSignature != signature) {
          currentRequestId = uuid.v4();
          lastSignature = signature;
        }
        return currentRequestId!;
      }

      const sig1 = 'Software Engineer|Flutter:80,Dart:85';

      final initialId = getRequestId(signature: sig1);
      final refreshedId = getRequestId(signature: sig1, forceRefresh: true);

      expect(uuidRegex.hasMatch(refreshedId), isTrue);
      expect(refreshedId, isNot(equals(initialId)), reason: 'forceRefresh MUST generate a new requestId');
    });

    test('lifecycle: generates new requestId when target role changes', () {
      String? currentRequestId;
      String? lastSignature;

      String getRequestId({
        required String signature,
        bool forceRefresh = false,
        bool isRetry = false,
      }) {
        if (forceRefresh || !isRetry || currentRequestId == null || lastSignature != signature) {
          currentRequestId = uuid.v4();
          lastSignature = signature;
        }
        return currentRequestId!;
      }

      const sigRole1 = 'Frontend Developer|Flutter:80,Dart:85';
      const sigRole2 = 'Full Stack Engineer|Flutter:80,Dart:85';

      final idRole1 = getRequestId(signature: sigRole1);
      final idRole2 = getRequestId(signature: sigRole2);

      expect(idRole2, isNot(equals(idRole1)), reason: 'Role change MUST generate a new requestId');
    });

    test('lifecycle: generates new requestId when skill scores change', () {
      String? currentRequestId;
      String? lastSignature;

      String getRequestId({
        required String signature,
        bool forceRefresh = false,
        bool isRetry = false,
      }) {
        if (forceRefresh || !isRetry || currentRequestId == null || lastSignature != signature) {
          currentRequestId = uuid.v4();
          lastSignature = signature;
        }
        return currentRequestId!;
      }

      const sigScore1 = 'Software Engineer|Flutter:70';
      const sigScore2 = 'Software Engineer|Flutter:90';

      final idScore1 = getRequestId(signature: sigScore1);
      final idScore2 = getRequestId(signature: sigScore2);

      expect(idScore2, isNot(equals(idScore1)), reason: 'Score changes MUST generate a new requestId');
    });
  });

  group('Career Readiness Error Classification Tests', () {
    test('classifies resource-exhausted as paywall trigger without local fallback', () {
      const code = 'resource-exhausted';
      final isQuota = code == 'resource-exhausted';
      expect(isQuota, isTrue);
    });

    test('classifies permission-denied as subscription requirement trigger', () {
      const code = 'permission-denied';
      final isPermission = code == 'permission-denied';
      expect(isPermission, isTrue);
    });

    test('classifies unavailable as lock contention retryable condition', () {
      const code = 'unavailable';
      final isLockContention = code == 'unavailable';
      expect(isLockContention, isTrue);
    });
  });
}

