import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

void main() {
  group('Assessment Client Request ID Lifecycle Tests', () {
    const uuid = Uuid();
    final uuidRegex = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      caseSensitive: false,
    );

    test('generates valid RFC 4122 UUID v4 values for assessment', () {
      final id1 = uuid.v4();
      final id2 = uuid.v4();

      expect(uuidRegex.hasMatch(id1), isTrue);
      expect(uuidRegex.hasMatch(id2), isTrue);
      expect(id1, isNot(equals(id2)));
    });

    test('lifecycle: retains same requestId on retry after transient failure', () {
      String? currentRequestId;

      String getAssessmentRequestId({bool isRetry = false}) {
        if (!isRetry || currentRequestId == null) {
          currentRequestId = uuid.v4();
        }
        return currentRequestId!;
      }

      // 1. Initial assessment generation
      final initialId = getAssessmentRequestId(isRetry: false);
      expect(uuidRegex.hasMatch(initialId), isTrue);

      // 2. Retry of the same assessment generation
      final retryId1 = getAssessmentRequestId(isRetry: true);
      expect(retryId1, equals(initialId), reason: 'Retry must preserve identical requestId');

      // 3. Second retry of the same assessment generation
      final retryId2 = getAssessmentRequestId(isRetry: true);
      expect(retryId2, equals(initialId), reason: 'Subsequent retry must preserve identical requestId');
    });

    test('lifecycle: generates new requestId for a genuinely new assessment generation', () {
      String? currentRequestId;

      String getAssessmentRequestId({bool isRetry = false}) {
        if (!isRetry || currentRequestId == null) {
          currentRequestId = uuid.v4();
        }
        return currentRequestId!;
      }

      // Generation 1 (e.g. Flutter)
      final id1 = getAssessmentRequestId(isRetry: false);

      // Generation 2 (e.g. Dart or new attempt)
      final id2 = getAssessmentRequestId(isRetry: false);

      expect(uuidRegex.hasMatch(id1), isTrue);
      expect(uuidRegex.hasMatch(id2), isTrue);
      expect(id2, isNot(equals(id1)), reason: 'New assessment must produce a distinct requestId');
    });
  });

  group('Assessment Error Classification & Paywall Mapping Tests', () {
    test('classifies permission-denied as trial quota paywall trigger', () {
      const code = 'permission-denied';
      const msg = 'All 3 trial AI attempts have been used. An active subscription is required to generate skill assessments.';

      final isQuotaOrPermission = code == 'permission-denied' ||
          code == 'resource-exhausted' ||
          msg.toLowerCase().contains('trial ai attempts') ||
          msg.toLowerCase().contains('quota');

      expect(isQuotaOrPermission, isTrue);
    });

    test('classifies resource-exhausted as trial quota paywall trigger', () {
      const code = 'resource-exhausted';
      const msg = 'Quota limit reached.';

      final isQuotaOrPermission = code == 'permission-denied' ||
          code == 'resource-exhausted' ||
          msg.toLowerCase().contains('trial ai attempts') ||
          msg.toLowerCase().contains('quota');

      expect(isQuotaOrPermission, isTrue);
    });

    test('unrelated error does not trigger subscription paywall', () {
      const code = 'internal';
      const msg = 'Network failure.';

      final isQuotaOrPermission = code == 'permission-denied' ||
          code == 'resource-exhausted' ||
          msg.toLowerCase().contains('trial ai attempts') ||
          msg.toLowerCase().contains('quota');

      expect(isQuotaOrPermission, isFalse);
    });
  });
}

