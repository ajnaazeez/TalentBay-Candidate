import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/utils/phone_utils.dart';
import '../../candidate/models/profile_sections.dart';

class CandidateModel {
  final String uid;
  final String email;
  final String? phoneNumber;
  final String? firstName;
  final String? lastName;
  final String? photoUrl;
  final String? designation;
  final DateTime createdAt;

  // Basic Personal Info
  final DateTime? dob;
  final String? gender;
  final Address? currentLocation;
  final String? nationality;
  final bool willingToRelocate;

  // Professional Summary
  final String? bio; // Headline
  final String? aboutMe;

  // JOb Preferences
  final JobPreference? jobPreference;

  // Skills
  final List<Skill> skills;

  // Experience
  final List<WorkExperience> workExperience;

  // Education
  final List<Education> education;

  // Projects
  final List<Project> projects;

  // Certifications
  final List<Certification> certifications;

  // Resume & Portfolio
  final String? resumeUrl;
  final String? portfolioUrl;
  final String? githubProfile;
  final String? linkedinProfile;
  final List<String> otherLinks;

  // Additional Info
  final Map<String, String> languages; // Language: Proficiency
  final String? achievements;
  final String? disabilityInfo;

  // Saved Jobs
  final List<String> savedJobIds;

  // System Fields
  final double profileCompletionPercentage;
  final bool isProfilePublic;
  final String accountStatus; // Active, Blocked
  final DateTime lastUpdated;

  // Subscription & Trial Fields
  final bool isPremium;
  final String? subscriptionPlanId;
  final DateTime? subscriptionExpiryDate;
  final String? subscriptionStatus; // 'active', 'expired', 'none', 'trial'
  final bool hasUsedTrial;
  final DateTime? trialStartDate;
  final DateTime? trialExpiryDate;
  final int trialAiUsageCount;
  final String? appleSubscriptionId;
  final Map<String, dynamic>? latestGeneratedCv;

  /// Maximum combined AI Skill Assessment and Career Readiness generations allowed during trial.
  static const int maxTrialAiAttempts = 3;

  /// Returns remaining trial AI generations (Assessment + Career Readiness combined).
  /// For active paid subscribers, returns 999 (unlimited).
  int get remainingTrialAiAttempts {
    if (hasActivePaidPremium) return 999;
    final remaining = maxTrialAiAttempts - trialAiUsageCount;
    return remaining < 0 ? 0 : remaining;
  }

  /// Returns true if the user is an active trial user who has exhausted all 3 shared AI attempts.
  /// Paid subscribers always return false.
  bool get hasExhaustedTrialAiQuota {
    if (hasActivePaidPremium) return false;
    if (!isTrialActive) return true;
    return trialAiUsageCount >= maxTrialAiAttempts;
  }

  /// Returns true if the user currently holds an active, unexpired 7-day free trial.
  /// Invariants:
  /// 1. If trialExpiryDate exists, it is the authoritative trusted timestamp for the 7-day trial.
  /// 2. If trialExpiryDate is not set, check if the account holds a trial status or plan with subscriptionExpiryDate.
  /// 3. Past expiry date always means expired. Missing expiry date never grants trial access.
  /// 4. Active paid subscribers are never treated as trial.
  bool get isTrialActive {
    if (hasActivePaidPremium) return false;

    // 1. Authoritative trial timestamp check (matches backend entitlement.ts Precedence 2)
    if (trialExpiryDate != null) {
      return trialExpiryDate!.isAfter(DateTime.now());
    }

    // 2. Alternative trial plan/status check when trialExpiryDate is not yet populated
    final hasTrialStatusOrPlan = subscriptionStatus == 'trial' ||
        subscriptionPlanId == '7_days_trial' ||
        subscriptionPlanId == 'free_trial_7d';

    if (hasTrialStatusOrPlan && subscriptionExpiryDate != null) {
      return subscriptionExpiryDate!.isAfter(DateTime.now());
    }

    return false;
  }

  /// Returns true if the user holds an active, verified paid Premium subscription.
  /// Free accounts, 7-day free trials, and expired subscriptions return false.
  bool get hasActivePaidPremium {
    if (!isPremium) return false;
    // An active free trial must NOT be treated as an active Premium subscription for AI CV access.
    if (subscriptionStatus == 'trial') return false;
    if (subscriptionPlanId == '7_days_trial' ||
        subscriptionPlanId == 'free_trial_7d') {
      return false;
    }
    if (subscriptionStatus == 'expired' ||
        subscriptionStatus == 'none' ||
        subscriptionStatus == 'cancelled') {
      return false;
    }
    if (subscriptionExpiryDate != null &&
        subscriptionExpiryDate!.isBefore(DateTime.now())) {
      return false;
    }

    // If candidate has an active unexpired trialExpiryDate and has NOT purchased an explicit paid plan:
    final planId = (subscriptionPlanId ?? '').trim();
    final isExplicitPaidPlan = planId.isNotEmpty &&
        planId != '7_days_trial' &&
        planId != 'free_trial_7d';
    if (!isExplicitPaidPlan &&
        trialExpiryDate != null &&
        trialExpiryDate!.isAfter(DateTime.now())) {
      return false;
    }

    return true;
  }

  CandidateModel({
    required this.uid,
    required this.email,
    this.phoneNumber,
    this.firstName,
    this.lastName,
    this.photoUrl,
    this.designation,
    required this.createdAt,
    this.dob,
    this.gender,
    this.currentLocation,
    this.nationality,
    this.willingToRelocate = false,
    this.bio,
    this.aboutMe,
    this.jobPreference,
    this.skills = const [],
    this.workExperience = const [],
    this.education = const [],
    this.projects = const [],
    this.certifications = const [],
    this.resumeUrl,
    this.portfolioUrl,
    this.githubProfile,
    this.linkedinProfile,
    this.otherLinks = const [],
    this.languages = const {},
    this.achievements,
    this.disabilityInfo,
    this.savedJobIds = const [],
    this.profileCompletionPercentage = 0.0,
    this.isProfilePublic = true,
    this.accountStatus = 'Active',
    required this.lastUpdated,
    this.isPremium = false,
    this.subscriptionPlanId,
    this.subscriptionExpiryDate,
    this.subscriptionStatus = 'none',
    this.hasUsedTrial = false,
    this.trialStartDate,
    this.trialExpiryDate,
    this.trialAiUsageCount = 0,
    this.appleSubscriptionId,
    this.latestGeneratedCv,
  });

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'email': email,
      'phoneNumber': phoneNumber,
      'phoneDigits': PhoneUtils.lastTenDigits(phoneNumber),
      'firstName': firstName,
      'lastName': lastName,
      'photoUrl': photoUrl,
      'designation': designation,
      'createdAt': createdAt.toIso8601String(),
      'dob': dob?.toIso8601String(),
      'gender': gender,
      'currentLocation': currentLocation?.toMap(),
      'nationality': nationality,
      'willingToRelocate': willingToRelocate,
      'bio': bio,
      'aboutMe': aboutMe,
      'jobPreference': jobPreference?.toMap(),
      'skills': skills.map((x) => x.toMap()).toList(),
      'workExperience': workExperience.map((x) => x.toMap()).toList(),
      'education': education.map((x) => x.toMap()).toList(),
      'projects': projects.map((x) => x.toMap()).toList(),
      'certifications': certifications.map((x) => x.toMap()).toList(),
      'resumeUrl': resumeUrl,
      'portfolioUrl': portfolioUrl,
      'githubProfile': githubProfile,
      'linkedinProfile': linkedinProfile,
      'otherLinks': otherLinks,
      'languages': languages,
      'achievements': achievements,
      'disabilityInfo': disabilityInfo,
      'savedJobIds': savedJobIds,
      'profileCompletionPercentage': profileCompletionPercentage,
      'isProfilePublic': isProfilePublic,
      'accountStatus': accountStatus,
      'lastUpdated': lastUpdated.toIso8601String(),
      'isPremium': isPremium,
      if (subscriptionPlanId != null) 'subscriptionPlanId': subscriptionPlanId,
      if (subscriptionExpiryDate != null)
        'subscriptionExpiryDate': subscriptionExpiryDate?.toIso8601String(),
      'subscriptionStatus': subscriptionStatus,
      'hasUsedTrial': hasUsedTrial,
      if (trialStartDate != null)
        'trialStartDate': trialStartDate!.toIso8601String(),
      if (trialExpiryDate != null)
        'trialExpiryDate': trialExpiryDate!.toIso8601String(),
      'trialAiUsageCount': trialAiUsageCount,
      if (appleSubscriptionId != null)
        'appleSubscriptionId': appleSubscriptionId,
      if (latestGeneratedCv != null) 'latestGeneratedCv': latestGeneratedCv,
    };
  }

  factory CandidateModel.fromMap(Map<String, dynamic> map, {String? uid}) {
    DateTime parseDate(dynamic val) {
      if (val is Timestamp) return val.toDate();
      if (val is String) {
        try {
          return DateTime.parse(val);
        } catch (_) {}
      }
      return DateTime.now();
    }

    DateTime? parseNullableDate(dynamic val) {
      if (val == null) return null;
      if (val is Timestamp) return val.toDate();
      if (val is DateTime) return val;
      if (val is int) {
        return DateTime.fromMillisecondsSinceEpoch(
          val > 100000000000 ? val : val * 1000,
        );
      }
      if (val is Map) {
        final sec = val['_seconds'] ?? val['seconds'];
        final nano = val['_nanoseconds'] ?? val['nanoseconds'] ?? 0;
        if (sec is int) {
          return DateTime.fromMillisecondsSinceEpoch(
            sec * 1000 + (nano is int ? (nano / 1000000).round() : 0),
          );
        }
      }
      if (val is String) {
        try {
          return DateTime.parse(val);
        } catch (_) {}
      }
      return null;
    }

    List<T> parseList<T>(dynamic rawList, T Function(Map<String, dynamic>) mapper) {
      if (rawList is! List) return <T>[];
      final result = <T>[];
      for (final item in rawList) {
        if (item is Map) {
          try {
            result.add(mapper(Map<String, dynamic>.from(item)));
          } catch (_) {}
        }
      }
      return result;
    }

    List<String> parseStringList(dynamic rawList) {
      if (rawList is! List) return <String>[];
      return rawList.where((e) => e != null).map((e) => e.toString()).toList();
    }

    Map<String, String> parseStringMap(dynamic rawMap) {
      if (rawMap is! Map) return <String, String>{};
      final result = <String, String>{};
      rawMap.forEach((key, value) {
        if (key != null && value != null) {
          result[key.toString()] = value.toString();
        }
      });
      return result;
    }

    Address? parseAddress(dynamic rawAddress) {
      if (rawAddress is Map) {
        try {
          return Address.fromMap(Map<String, dynamic>.from(rawAddress));
        } catch (_) {}
      }
      return null;
    }

    JobPreference? parseJobPreference(dynamic rawJobPref) {
      if (rawJobPref is Map) {
        try {
          return JobPreference.fromMap(Map<String, dynamic>.from(rawJobPref));
        } catch (_) {}
      }
      return null;
    }

    double parseDouble(dynamic val, {double defaultValue = 0.0}) {
      if (val is num) return val.toDouble();
      if (val is String) {
        return double.tryParse(val) ?? defaultValue;
      }
      return defaultValue;
    }

    return CandidateModel(
      uid: (map['uid'] != null && map['uid'].toString().isNotEmpty)
          ? map['uid'].toString()
          : (uid ?? ''),
      email: map['email']?.toString() ?? '',
      phoneNumber: map['phoneNumber']?.toString(),
      firstName: map['firstName']?.toString(),
      lastName: map['lastName']?.toString(),
      photoUrl: map['photoUrl']?.toString(),
      designation: map['designation']?.toString(),
      createdAt: parseDate(map['createdAt']),
      dob: parseNullableDate(map['dob']),
      gender: map['gender']?.toString(),
      currentLocation: parseAddress(map['currentLocation']),
      nationality: map['nationality']?.toString(),
      willingToRelocate: map['willingToRelocate'] is bool ? map['willingToRelocate'] as bool : false,
      bio: map['bio']?.toString(),
      aboutMe: map['aboutMe']?.toString(),
      jobPreference: parseJobPreference(map['jobPreference']),
      skills: parseList<Skill>(map['skills'], Skill.fromMap),
      workExperience: parseList<WorkExperience>(map['workExperience'], WorkExperience.fromMap),
      education: parseList<Education>(map['education'], Education.fromMap),
      projects: parseList<Project>(map['projects'], Project.fromMap),
      certifications: parseList<Certification>(map['certifications'], Certification.fromMap),
      resumeUrl: map['resumeUrl']?.toString(),
      portfolioUrl: map['portfolioUrl']?.toString(),
      githubProfile: map['githubProfile']?.toString(),
      linkedinProfile: map['linkedinProfile']?.toString(),
      otherLinks: parseStringList(map['otherLinks']),
      languages: parseStringMap(map['languages']),
      achievements: map['achievements']?.toString(),
      disabilityInfo: map['disabilityInfo']?.toString(),
      savedJobIds: parseStringList(map['savedJobIds']),
      profileCompletionPercentage: parseDouble(map['profileCompletionPercentage']),
      isProfilePublic: map['isProfilePublic'] is bool ? map['isProfilePublic'] as bool : true,
      accountStatus: map['accountStatus']?.toString() ?? 'Active',
      lastUpdated: parseDate(map['lastUpdated']),
      isPremium: map['isPremium'] is bool ? map['isPremium'] as bool : false,
      subscriptionPlanId: map['subscriptionPlanId']?.toString(),
      subscriptionExpiryDate: parseNullableDate(map['subscriptionExpiryDate']),
      subscriptionStatus: map['subscriptionStatus']?.toString() ?? 'none',
      hasUsedTrial: map['hasUsedTrial'] is bool ? map['hasUsedTrial'] as bool : false,
      trialStartDate: parseNullableDate(map['trialStartDate']),
      trialExpiryDate: parseNullableDate(map['trialExpiryDate']),
      trialAiUsageCount: (map['trialAiUsageCount'] is num)
          ? (map['trialAiUsageCount'] as num).toInt()
          : 0,
      appleSubscriptionId: map['appleSubscriptionId']?.toString(),
      latestGeneratedCv: (map['latestGeneratedCv'] is Map)
          ? Map<String, dynamic>.from(map['latestGeneratedCv'] as Map)
          : null,
    );
  }

  CandidateModel copyWith({
    String? uid,
    String? email,
    String? phoneNumber,
    String? firstName,
    String? lastName,
    String? photoUrl,
    String? designation,
    DateTime? createdAt,
    DateTime? dob,
    String? gender,
    Address? currentLocation,
    String? nationality,
    bool? willingToRelocate,
    String? bio,
    String? aboutMe,
    JobPreference? jobPreference,
    List<Skill>? skills,
    List<WorkExperience>? workExperience,
    List<Education>? education,
    List<Project>? projects,
    List<Certification>? certifications,
    String? resumeUrl,
    String? portfolioUrl,
    String? githubProfile,
    String? linkedinProfile,
    List<String>? otherLinks,
    Map<String, String>? languages,
    String? achievements,
    String? disabilityInfo,
    List<String>? savedJobIds,
    double? profileCompletionPercentage,
    bool? isProfilePublic,
    String? accountStatus,
    DateTime? lastUpdated,
    bool? isPremium,
    String? subscriptionPlanId,
    DateTime? subscriptionExpiryDate,
    String? subscriptionStatus,
    bool? hasUsedTrial,
    DateTime? trialStartDate,
    DateTime? trialExpiryDate,
    int? trialAiUsageCount,
    String? appleSubscriptionId,
    Map<String, dynamic>? latestGeneratedCv,
  }) {
    return CandidateModel(
      uid: uid ?? this.uid,
      email: email ?? this.email,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      firstName: firstName ?? this.firstName,
      lastName: lastName ?? this.lastName,
      photoUrl: photoUrl ?? this.photoUrl,
      designation: designation ?? this.designation,
      createdAt: createdAt ?? this.createdAt,
      dob: dob ?? this.dob,
      gender: gender ?? this.gender,
      currentLocation: currentLocation ?? this.currentLocation,
      nationality: nationality ?? this.nationality,
      willingToRelocate: willingToRelocate ?? this.willingToRelocate,
      bio: bio ?? this.bio,
      aboutMe: aboutMe ?? this.aboutMe,
      jobPreference: jobPreference ?? this.jobPreference,
      skills: skills ?? this.skills,
      workExperience: workExperience ?? this.workExperience,
      education: education ?? this.education,
      projects: projects ?? this.projects,
      certifications: certifications ?? this.certifications,
      resumeUrl: resumeUrl ?? this.resumeUrl,
      portfolioUrl: portfolioUrl ?? this.portfolioUrl,
      githubProfile: githubProfile ?? this.githubProfile,
      linkedinProfile: linkedinProfile ?? this.linkedinProfile,
      otherLinks: otherLinks ?? this.otherLinks,
      languages: languages ?? this.languages,
      achievements: achievements ?? this.achievements,
      disabilityInfo: disabilityInfo ?? this.disabilityInfo,
      savedJobIds: savedJobIds ?? this.savedJobIds,
      profileCompletionPercentage:
          profileCompletionPercentage ?? this.profileCompletionPercentage,
      isProfilePublic: isProfilePublic ?? this.isProfilePublic,
      accountStatus: accountStatus ?? this.accountStatus,
      lastUpdated: lastUpdated ?? this.lastUpdated,
      isPremium: isPremium ?? this.isPremium,
      subscriptionPlanId: subscriptionPlanId ?? this.subscriptionPlanId,
      subscriptionExpiryDate:
          subscriptionExpiryDate ?? this.subscriptionExpiryDate,
      subscriptionStatus: subscriptionStatus ?? this.subscriptionStatus,
      hasUsedTrial: hasUsedTrial ?? this.hasUsedTrial,
      trialStartDate: trialStartDate ?? this.trialStartDate,
      trialExpiryDate: trialExpiryDate ?? this.trialExpiryDate,
      trialAiUsageCount: trialAiUsageCount ?? this.trialAiUsageCount,
      appleSubscriptionId: appleSubscriptionId ?? this.appleSubscriptionId,
      latestGeneratedCv: latestGeneratedCv ?? this.latestGeneratedCv,
    );
  }
}
