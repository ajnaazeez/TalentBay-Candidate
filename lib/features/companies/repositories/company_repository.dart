import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/company_model.dart';

final companyRepositoryProvider = Provider<CompanyRepository>((ref) {
  return CompanyRepository(FirebaseFirestore.instance);
});

class CompanyRepository {
  final FirebaseFirestore _firestore;

  CompanyRepository(this._firestore);

  Stream<List<CompanyModel>> getCompanies() {
    return _firestore.collection('companies').snapshots().asyncMap((snapshot) async {
      final companies = <CompanyModel>[];
      for (final doc in snapshot.docs) {
        try {
          companies.add(CompanyModel.fromMap(doc.data(), doc.id));
        } catch (e, stack) {
          debugPrint('Error parsing company doc ${doc.id}: $e\n$stack');
        }
      }

      // Live Applicant Count Aggregation:
      // Reconciles applications against companies, ensuring valid applications
      // reflect accurately on company listings without race conditions.
      try {
        final appsSnapshot = await _firestore.collection('job_applications').get();
        final Map<String, int> companyApplicantCounts = {};
        final Set<String> untaggedJobIds = {};

        for (final appDoc in appsSnapshot.docs) {
          final data = appDoc.data();
          final status = (data['applicationStatus'] as String? ?? 'applied').toLowerCase().trim();
          if (status == 'withdrawn' || status == 'invited') continue;

          final companyId = data['companyId'] as String? ?? '';
          final jobId = data['jobId'] as String? ?? '';

          if (companyId.isNotEmpty) {
            companyApplicantCounts[companyId] = (companyApplicantCounts[companyId] ?? 0) + 1;
          } else if (jobId.isNotEmpty) {
            untaggedJobIds.add(jobId);
          }
        }

        // For legacy applications submitted before companyId was tagged on application doc:
        if (untaggedJobIds.isNotEmpty) {
          final Map<String, String> jobToCompany = {};
          for (final jobId in untaggedJobIds) {
            final jDoc = await _firestore.collection('jobs').doc(jobId).get();
            if (jDoc.exists) {
              final cId = jDoc.data()?['companyId'] as String? ?? '';
              if (cId.isNotEmpty) {
                jobToCompany[jobId] = cId;
              }
            }
          }

          for (final appDoc in appsSnapshot.docs) {
            final data = appDoc.data();
            final status = (data['applicationStatus'] as String? ?? 'applied').toLowerCase().trim();
            if (status == 'withdrawn' || status == 'invited') continue;

            final companyId = data['companyId'] as String? ?? '';
            final jobId = data['jobId'] as String? ?? '';
            if (companyId.isEmpty && jobId.isNotEmpty && jobToCompany.containsKey(jobId)) {
              final cId = jobToCompany[jobId]!;
              companyApplicantCounts[cId] = (companyApplicantCounts[cId] ?? 0) + 1;
            }
          }
        }

        return companies.map((c) {
          final liveCount = companyApplicantCounts[c.id] ?? 0;
          final effectiveCount = math.max(c.stats.totalApplicants, liveCount);
          if (effectiveCount != c.stats.totalApplicants) {
            return c.copyWith(
              stats: c.stats.copyWith(totalApplicants: effectiveCount),
            );
          }
          return c;
        }).toList();
      } catch (err) {
        debugPrint('[CompanyRepository] Error calculating live applicant counts: $err');
        return companies;
      }
    });
  }

  Future<CompanyModel?> getCompany(String id) async {
    try {
      final doc = await _firestore.collection('companies').doc(id).get();
      if (doc.exists && doc.data() != null) {
        var company = CompanyModel.fromMap(doc.data()!, doc.id);
        final liveCount = await getCompanyApplicantCount(id);
        if (liveCount > company.stats.totalApplicants) {
          company = company.copyWith(
            stats: company.stats.copyWith(totalApplicants: liveCount),
          );
        }
        return company;
      }
    } catch (e, stack) {
      debugPrint('Error getting company doc $id: $e\n$stack');
    }
    return null;
  }

  /// Calculates authoritative applicant count for a given company.
  Future<int> getCompanyApplicantCount(String companyId) async {
    try {
      final doc = await _firestore.collection('companies').doc(companyId).get();
      int storedCount = 0;
      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        final stats = data['stats'];
        if (stats is Map && stats['totalApplicants'] is int) {
          storedCount = stats['totalApplicants'] as int;
        } else if (data['totalApplicants'] is int) {
          storedCount = data['totalApplicants'] as int;
        }
      }

      // Query job_applications tagged with companyId
      final appsSnap = await _firestore
          .collection('job_applications')
          .where('companyId', isEqualTo: companyId)
          .get();

      final activeTaggedApps = appsSnap.docs.where((d) {
        final st = (d.data()['applicationStatus'] as String? ?? 'applied').toLowerCase().trim();
        return st != 'withdrawn' && st != 'invited';
      }).length;

      return math.max(storedCount, activeTaggedApps);
    } catch (e) {
      debugPrint('[CompanyRepository] Error getting applicant count for $companyId: $e');
      return 0;
    }
  }
}
