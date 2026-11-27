import 'package:flutter_test/flutter_test.dart';
import 'package:talentbay_candidate/features/auth/models/candidate_model.dart';

void main() {
  group('CandidateModel - Weekly Job Application Limit Tests', () {
    test('Fresh candidate defaults to 0 used, 10 remaining, canApply = true', () {
      final candidate = CandidateModel(
        uid: 'test_candidate_1',
        email: 'test@example.com',
        createdAt: DateTime.now(),
        lastUpdated: DateTime.now(),
      );

      expect(candidate.weeklyApplicationsCount, 0);
      expect(candidate.effectiveWeeklyApplicationsCount, 0);
      expect(candidate.remainingWeeklyApplications, 10);
      expect(candidate.canApplyForWeeklyJob, true);
    });

    test('Candidate with active window and 6 applications has 4 remaining', () {
      final now = DateTime.now();
      final resetAt = now.add(const Duration(days: 3));

      final candidate = CandidateModel(
        uid: 'test_candidate_2',
        email: 'test2@example.com',
        createdAt: now,
        lastUpdated: now,
        weeklyApplicationsCount: 6,
        weeklyApplicationsWindowStart: now.subtract(const Duration(days: 4)),
        weeklyApplicationsResetAt: resetAt,
      );

      expect(candidate.isWeeklyApplicationWindowExpired, false);
      expect(candidate.effectiveWeeklyApplicationsCount, 6);
      expect(candidate.remainingWeeklyApplications, 4);
      expect(candidate.canApplyForWeeklyJob, true);
    });

    test('Candidate with 10 applications in active window is blocked (0 remaining)', () {
      final now = DateTime.now();
      final resetAt = now.add(const Duration(days: 2));

      final candidate = CandidateModel(
        uid: 'test_candidate_3',
        email: 'test3@example.com',
        createdAt: now,
        lastUpdated: now,
        weeklyApplicationsCount: 10,
        weeklyApplicationsWindowStart: now.subtract(const Duration(days: 5)),
        weeklyApplicationsResetAt: resetAt,
      );

      expect(candidate.isWeeklyApplicationWindowExpired, false);
      expect(candidate.effectiveWeeklyApplicationsCount, 10);
      expect(candidate.remainingWeeklyApplications, 0);
      expect(candidate.canApplyForWeeklyJob, false);
    });

    test('Candidate with expired window automatically resets to 0 used, 10 remaining', () {
      final now = DateTime.now();
      final pastResetAt = now.subtract(const Duration(hours: 1)); // expired 1 hour ago

      final candidate = CandidateModel(
        uid: 'test_candidate_4',
        email: 'test4@example.com',
        createdAt: now,
        lastUpdated: now,
        weeklyApplicationsCount: 10,
        weeklyApplicationsWindowStart: now.subtract(const Duration(days: 8)),
        weeklyApplicationsResetAt: pastResetAt,
      );

      expect(candidate.isWeeklyApplicationWindowExpired, true);
      expect(candidate.effectiveWeeklyApplicationsCount, 0);
      expect(candidate.remainingWeeklyApplications, 10);
      expect(candidate.canApplyForWeeklyJob, true);
    });

    test('toMap and fromMap accurately preserve weekly application quota fields', () {
      final now = DateTime.now();
      final windowStart = now.subtract(const Duration(days: 1));
      final resetAt = now.add(const Duration(days: 6));

      final original = CandidateModel(
        uid: 'test_serialize_1',
        email: 'serialize@example.com',
        createdAt: now,
        lastUpdated: now,
        weeklyApplicationsCount: 3,
        weeklyApplicationsWindowStart: windowStart,
        weeklyApplicationsResetAt: resetAt,
        lastApplicationAt: now,
      );

      final map = original.toMap();
      final deserialized = CandidateModel.fromMap(map);

      expect(deserialized.weeklyApplicationsCount, 3);
      expect(deserialized.remainingWeeklyApplications, 7);
      expect(deserialized.canApplyForWeeklyJob, true);
      expect(deserialized.weeklyApplicationsResetAt?.year, resetAt.year);
      expect(deserialized.weeklyApplicationsResetAt?.month, resetAt.month);
      expect(deserialized.weeklyApplicationsResetAt?.day, resetAt.day);
    });
  });
}
