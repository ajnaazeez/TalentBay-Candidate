import 'package:cloud_firestore/cloud_firestore.dart';

class JobApplicationModel {
  final String applicationId;
  final String jobId;
  final String companyId;
  final String candidateId;
  final String resumeUrl;
  final String coverLetter;
  final String
  applicationStatus; // applied, screening, interviewing, hired, rejected, withdrawn, shortlisted
  final DateTime appliedAt;
  final String source; // job_portal, referral, etc.

  JobApplicationModel({
    required this.applicationId,
    required this.jobId,
    this.companyId = '',
    required this.candidateId,
    required this.resumeUrl,
    required this.coverLetter,
    required this.applicationStatus,
    required this.appliedAt,
    required this.source,
  });

  Map<String, dynamic> toMap() {
    return {
      'applicationId': applicationId,
      'jobId': jobId,
      'companyId': companyId,
      'candidateId': candidateId,
      'resumeUrl': resumeUrl,
      'coverLetter': coverLetter,
      'applicationStatus': applicationStatus,
      'appliedAt': Timestamp.fromDate(appliedAt),
      'source': source,
    };
  }

  factory JobApplicationModel.fromMap(Map<String, dynamic> map, String id) {
    return JobApplicationModel(
      applicationId: id, // Typically we use the doc ID
      jobId: map['jobId'] ?? '',
      companyId: map['companyId'] ?? '',
      candidateId: map['candidateId'] ?? '',
      resumeUrl: map['resumeUrl'] ?? '',
      coverLetter: map['coverLetter'] ?? '',
      applicationStatus: map['applicationStatus'] ?? 'applied',
      appliedAt: (map['appliedAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      source: map['source'] ?? 'job_portal',
    );
  }

  JobApplicationModel copyWith({
    String? applicationId,
    String? jobId,
    String? companyId,
    String? candidateId,
    String? resumeUrl,
    String? coverLetter,
    String? applicationStatus,
    DateTime? appliedAt,
    String? source,
  }) {
    return JobApplicationModel(
      applicationId: applicationId ?? this.applicationId,
      jobId: jobId ?? this.jobId,
      companyId: companyId ?? this.companyId,
      candidateId: candidateId ?? this.candidateId,
      resumeUrl: resumeUrl ?? this.resumeUrl,
      coverLetter: coverLetter ?? this.coverLetter,
      applicationStatus: applicationStatus ?? this.applicationStatus,
      appliedAt: appliedAt ?? this.appliedAt,
      source: source ?? this.source,
    );
  }
}
