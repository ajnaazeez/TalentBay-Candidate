import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/job_model.dart';
import '../models/job_application_model.dart';

final jobRepositoryProvider = Provider<JobRepository>((ref) {
  return JobRepository(FirebaseFirestore.instance);
});

class JobRepository {
  final FirebaseFirestore _firestore;
  final Map<String, Map<String, dynamic>> _companyCache = {};

  JobRepository(this._firestore);

  // Fetch all jobs and enrich with Company info
  Stream<List<JobModel>> getJobsStream() {
    return _firestore
        .collection('jobs')
        .where('status', isEqualTo: 'active') // Only show active jobs
        .orderBy('postedAt', descending: true)
        .snapshots()
        .asyncMap((snapshot) async {
          try {
            // Identify unique missing company IDs to fetch in parallel (batching roundtrips)
            final missingCompanyIds = <String>{};
            for (final doc in snapshot.docs) {
              final data = doc.data();
              final cId = data['companyId']?.toString();
              final hasCompanyName = (data['companyName'] != null &&
                  data['companyName'].toString().trim().isNotEmpty);
              if (cId != null &&
                  cId.isNotEmpty &&
                  !_companyCache.containsKey(cId) &&
                  !hasCompanyName) {
                missingCompanyIds.add(cId);
              }
            }

            if (missingCompanyIds.isNotEmpty) {
              await Future.wait(
                missingCompanyIds.map((cId) async {
                  try {
                    final companyDoc = await _firestore
                        .collection('companies')
                        .doc(cId)
                        .get()
                        .timeout(const Duration(seconds: 3));
                    if (companyDoc.exists && companyDoc.data() != null) {
                      final profile =
                          companyDoc.data()!['profile'] as Map<String, dynamic>?;
                      if (profile != null) {
                        _companyCache[cId] = profile;
                      }
                    }
                  } catch (e) {
                    debugPrint(
                        '[JobRepository] Prefetch notice for company $cId: $e');
                  }
                }),
              );
            }

            final jobs = <JobModel>[];
            for (final doc in snapshot.docs) {
              try {
                final data = doc.data();
                var job = JobModel.fromMap(data, documentId: doc.id);

                // Enrich with cached Company Info if missing from job doc
                if (job.companyId.isNotEmpty &&
                    _companyCache.containsKey(job.companyId)) {
                  final profile = _companyCache[job.companyId]!;
                  job = job.copyWith(
                    companyName: (job.companyName == null ||
                            job.companyName!.isEmpty)
                        ? profile['companyName']?.toString()
                        : job.companyName,
                    companyLogoUrl: (job.companyLogoUrl == null ||
                            job.companyLogoUrl!.isEmpty)
                        ? profile['logoUrl']?.toString()
                        : job.companyLogoUrl,
                  );
                }
                jobs.add(job);
              } catch (e) {
                debugPrint('[JobRepository] Error parsing job doc ${doc.id}: $e');
              }
            }
            return jobs;
          } catch (e, stack) {
            debugPrint('[JobRepository] Error in getJobsStream: $e\n$stack');
            return <JobModel>[];
          }
        });
  }

  Future<void> applyToJob(JobApplicationModel application) async {
    // 1. Primary: Server-side Cloud Function (atomic transaction, concurrency safe, strict 10/week rate limit)
    try {
      final callable = FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('applyForJob');
      await callable.call(<String, dynamic>{
        'jobId': application.jobId,
        'candidateId': application.candidateId,
        'companyId': application.companyId,
        'resumeUrl': application.resumeUrl,
        'coverLetter': application.coverLetter,
        'source': 'app',
      });
      return;
    } on FirebaseFunctionsException catch (fe) {
      if (fe.code == 'resource-exhausted' ||
          fe.code == 'already-exists' ||
          fe.code == 'invalid-argument' ||
          fe.code == 'not-found' ||
          fe.code == 'permission-denied' ||
          fe.code == 'unauthenticated') {
        throw Exception(fe.message ?? 'Application failed: ${fe.code}');
      }
      debugPrint('[JobRepository] Cloud Function fallback due to: ${fe.code} - ${fe.message}');
    } catch (e) {
      debugPrint('[JobRepository] Cloud Function call failed, trying atomic transaction: $e');
    }

    // 2. Resilient Fallback: Atomic client-side Firestore transaction enforcing identical 10/week limit
    final candidateId = application.candidateId;
    final jobId = application.jobId;
    final applicationId = application.applicationId;

    try {
      await _firestore.runTransaction((transaction) async {
        final candidateRef = _firestore.collection('candidates').doc(candidateId);
        final candidateSnap = await transaction.get(candidateRef);
        if (!candidateSnap.exists || candidateSnap.data() == null) {
          throw Exception('Candidate profile not found.');
        }
        final candidateData = candidateSnap.data()!;

        // Duplicate check (Failed/duplicate applications do not consume quota)
        final appRef = _firestore.collection('job_applications').doc(applicationId);
        final appSnap = await transaction.get(appRef);
        if (appSnap.exists && appSnap.data() != null) {
          final existingStatus = (appSnap.data()!['applicationStatus'] ?? '').toString().toLowerCase();
          if (existingStatus != 'invited') {
            throw Exception('You have already applied to this job.');
          }
        }

        // Authoritative companyId check from job
        var appToSave = application;
        if (appToSave.companyId.isEmpty && jobId.isNotEmpty) {
          final jobRef = _firestore.collection('jobs').doc(jobId);
          final jobSnap = await transaction.get(jobRef);
          if (jobSnap.exists && jobSnap.data() != null) {
            final cId = jobSnap.data()!['companyId'] as String? ?? '';
            if (cId.isNotEmpty) {
              appToSave = appToSave.copyWith(companyId: cId);
            }
          }
        }

        // Calculate weekly quota and automatic reset
        final now = DateTime.now();
        final rawResetAt = candidateData['weeklyApplicationsResetAt'];
        DateTime? resetAt;
        if (rawResetAt is Timestamp) {
          resetAt = rawResetAt.toDate();
        } else if (rawResetAt is String) {
          resetAt = DateTime.tryParse(rawResetAt);
        }

        final isExpired = resetAt == null || now.isAfter(resetAt);
        int currentCount = 0;
        DateTime windowStart;
        DateTime nextResetAt;

        if (!isExpired) {
          final rawCount = candidateData['weeklyApplicationsCount'];
          currentCount = (rawCount is num) ? rawCount.toInt() : 0;
          final rawStart = candidateData['weeklyApplicationsWindowStart'];
          if (rawStart is Timestamp) {
            windowStart = rawStart.toDate();
          } else if (rawStart is String) {
            windowStart = DateTime.tryParse(rawStart) ?? now;
          } else {
            windowStart = now;
          }
          nextResetAt = resetAt;
        } else {
          currentCount = 0;
          windowStart = now;
          nextResetAt = now.add(const Duration(days: 7));
        }

        if (currentCount >= 10) {
          throw Exception(
            'Weekly application limit reached (10/10). Resets on ${nextResetAt.toLocal().toString().split('.').first}.',
          );
        }

        // Save application
        transaction.set(appRef, appToSave.toMap());

        // Atomically increment weekly usage
        transaction.update(candidateRef, {
          'weeklyApplicationsCount': currentCount + 1,
          'weeklyApplicationsWindowStart': windowStart.toIso8601String(),
          'weeklyApplicationsResetAt': nextResetAt.toIso8601String(),
          'lastApplicationAt': now.toIso8601String(),
          'lastUpdated': now.toIso8601String(),
        });
      });
    } on FirebaseException catch (fe) {
      if (fe.code == 'unavailable') {
        throw Exception('Service is temporarily unavailable. Please check your internet connection and try again.');
      }
      throw Exception(fe.message ?? 'Application submission failed: ${fe.code}');
    }
  }

  Stream<JobApplicationModel?> getApplicationStatus(
    String jobId,
    String candidateId,
  ) {
    if (jobId.isEmpty || candidateId.isEmpty) {
      return Stream.value(null);
    }
    final applicationId = '${jobId}_$candidateId';
    return _firestore
        .collection('job_applications')
        .doc(applicationId)
        .snapshots()
        .map((snapshot) {
          if (!snapshot.exists || snapshot.data() == null) return null;
          return JobApplicationModel.fromMap(snapshot.data()!, snapshot.id);
        });
  }

  Future<JobModel?> getJob(String jobId) async {
    final doc = await _firestore.collection('jobs').doc(jobId).get();
    if (!doc.exists) return null;

    var job = JobModel.fromMap(doc.data()!, documentId: doc.id);

    // Fetch company info
    try {
      if (job.companyId.isNotEmpty) {
        final companyDoc = await _firestore
            .collection('companies')
            .doc(job.companyId)
            .get();
        if (companyDoc.exists) {
          final companyData = companyDoc.data();
          if (companyData != null && companyData['profile'] != null) {
            final profile = companyData['profile'] as Map<String, dynamic>;
            job = job.copyWith(
              companyName: profile['companyName'],
              companyLogoUrl: profile['logoUrl'],
            );
          }
        }
      }
    } catch (e) {
      // ignore error
    }

    return job;
  }

  // Fetch applications for a candidate
  Stream<List<JobApplicationModel>> getCandidateApplications(
    String candidateId,
  ) {
    if (candidateId.isEmpty) {
      return Stream.value(<JobApplicationModel>[]).asBroadcastStream();
    }
    return _firestore
        .collection('job_applications')
        .where('candidateId', isEqualTo: candidateId)
        .snapshots()
        .map(
          (snapshot) {
            final docs = snapshot.docs
                .map((doc) => JobApplicationModel.fromMap(doc.data(), doc.id))
                .toList();
            docs.sort((a, b) => b.appliedAt.compareTo(a.appliedAt));
            return docs;
          },
        )
        .asBroadcastStream();
  }

  // Fetch invites for a candidate (Applications with status 'invited' or similar notification)
  // For now we check job_applications where status == 'invited'
  Stream<List<JobApplicationModel>> getInvites(String candidateId) {
    return _firestore
        .collection('job_applications')
        .where('candidateId', isEqualTo: candidateId)
        .where('applicationStatus', isEqualTo: 'invited')
        .snapshots()
        .map((snapshot) {
          final docs = snapshot.docs
              .map((doc) => JobApplicationModel.fromMap(doc.data(), doc.id))
              .toList();
          // Sort in memory to avoid needing a composite index
          docs.sort((a, b) => b.appliedAt.compareTo(a.appliedAt));
          return docs;
        })
        .asBroadcastStream();
  }

  // Fetch saved jobs by IDs
  Stream<List<JobModel>> getSavedJobs(List<String> jobIds) {
    final cleanIds = jobIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();

    if (cleanIds.isEmpty) {
      return Stream.value(<JobModel>[]).asBroadcastStream();
    }

    // Firestore 'whereIn' supports up to 30 items
    final idsToFetch = cleanIds.length > 30 ? cleanIds.sublist(0, 30) : cleanIds;

    return _firestore
        .collection('jobs')
        .where(FieldPath.documentId, whereIn: idsToFetch)
        .snapshots()
        .asyncMap((snapshot) async {
          final jobs = <JobModel>[];
          for (final doc in snapshot.docs) {
            var job = JobModel.fromMap(doc.data(), documentId: doc.id);

            // Filter out closed jobs
            if (job.status == 'closed') {
              continue;
            }

            // Strictly ensure the returned job matches one of the requested saved IDs
            if (!cleanIds.contains(job.jobId) && !cleanIds.contains(doc.id)) {
              continue;
            }

            // Enrich with company info
            try {
              if (job.companyId.isNotEmpty) {
                final companyDoc = await _firestore
                    .collection('companies')
                    .doc(job.companyId)
                    .get();
                if (companyDoc.exists) {
                  final companyData = companyDoc.data();
                  if (companyData != null && companyData['profile'] != null) {
                    final profile =
                        companyData['profile'] as Map<String, dynamic>;
                    job = job.copyWith(
                      companyName: profile['companyName'],
                      companyLogoUrl: profile['logoUrl'],
                    );
                  }
                }
              }
            } catch (e) {
              // ignore
            }
            jobs.add(job);
          }
          return jobs;
        })
        .asBroadcastStream();
  }

  // Accept an invitation (convert to applied)
  Future<void> acceptInvitation(String applicationId) async {
    try {
      final callable = FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('acceptJobInvitation');
      await callable.call(<String, dynamic>{'applicationId': applicationId});
      return;
    } catch (e) {
      debugPrint('[JobRepository] Cloud Function acceptJobInvitation fallback: $e');
    }

    await _firestore.collection('job_applications').doc(applicationId).update({
      'applicationStatus': 'applied',
      'appliedAt': FieldValue.serverTimestamp(), // Update applied time to now
    });
  }

  // Decline an invitation
  Future<void> declineInvitation(String applicationId) async {
    await _firestore.collection('job_applications').doc(applicationId).update({
      'applicationStatus': 'rejected', // Or 'declined'
    });
  }
}
