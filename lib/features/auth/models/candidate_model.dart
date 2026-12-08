import 'package:flutter/foundation.dart';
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

  // Non-blocking job application analytics & timestamps
  final int weeklyApplicationsCount;
  final DateTime? weeklyApplicationsWindowStart;
  final DateTime? weeklyApplicationsResetAt;
  final DateTime? lastApplicationAt;

  // Mock Premium & Tester flags (Completely discontinued)
  final bool mockPremiumEnabled;
  final bool isAuthorizedTester;

  // Mentorship Opt-In & Server-Verified Connections
  final bool openToMentorship;
  final String? mentorshipGoals;
  final List<String> guidanceAreas;
  final List<String> approvedMentors;

  /// Returns true if mock premium access is active.
  /// NOTE: Developer Mock Premium has been completely removed across the ecosystem.
  bool get isMockPremiumActive => false;

  /// AI Skill Assessment and Career Readiness require genuine active paid Premium.
  /// Free and 7-day trial candidates do not have access.
  bool get hasAssessmentAndCareerReadinessAccess => hasActivePaidPremium;

  /// Mentorship requests and discoverable opt-in require genuine active paid Premium.
  bool get hasMentorshipAccess => hasActivePaidPremium;

  /// Job applications are unlimited across all candidate accounts (no weekly limit).
  static const int? maxWeeklyApplications = null;

  /// Checks if the candidate's current weekly analytics window has expired.
  bool get isWeeklyApplicationWindowExpired {
    if (weeklyApplicationsResetAt == null) return true;
    return DateTime.now().isAfter(weeklyApplicationsResetAt!);
  }

  /// Returns effective count of applications recorded in the current weekly tracking window.
  /// Automatically resets to 0 if the 7-day window has expired.
  int get effectiveWeeklyApplicationsCount {
    if (isWeeklyApplicationWindowExpired) return 0;
    return weeklyApplicationsCount;
  }

  /// Job applications are unlimited; returns null to represent no cap.
  int? get remainingWeeklyApplications => null;

  /// Always true: candidates can apply to unlimited jobs.
  bool get canApplyForWeeklyJob => true;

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
  /// NOTE: The 7-day free trial system has been discontinued across the TalentBay ecosystem.
  bool get isTrialActive => false;

  /// Returns true if the user holds a genuine, backend-verified active paid Premium subscription.
  /// Free accounts, previous 7-day trials, expired subscriptions, and invalid dates return false.
  /// Cancelled subscriptions return true until their already-paid expiry date.
  bool get hasActivePaidPremium {
    // 1. A genuine subscription MUST have an unexpired expiry date
    if (subscriptionExpiryDate == null) return false;
    if (!subscriptionExpiryDate!.isAfter(DateTime.now())) return false;

    // 2. Must have a genuine paid plan ID (not trial)
    final planId = (subscriptionPlanId ?? '').trim().toLowerCase();
    if (planId.isEmpty || planId == '7_days_trial' || planId == 'free_trial_7d') {
      return false;
    }

    // 3. Status must not be expired, none, or trial
    final status = (subscriptionStatus ?? '').trim().toLowerCase();
    if (status == 'expired' || status == 'none' || status == 'trial') {
      return false;
    }

    // 4. Cancelled status retains access until subscriptionExpiryDate (already verified above)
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
    this.weeklyApplicationsCount = 0,
    this.weeklyApplicationsWindowStart,
    this.weeklyApplicationsResetAt,
    this.lastApplicationAt,
    this.mockPremiumEnabled = false,
    this.isAuthorizedTester = false,
    this.openToMentorship = false,
    this.mentorshipGoals,
    this.guidanceAreas = const [],
    this.approvedMentors = const [],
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
      'weeklyApplicationsCount': weeklyApplicationsCount,
      if (weeklyApplicationsWindowStart != null)
        'weeklyApplicationsWindowStart':
            weeklyApplicationsWindowStart!.toIso8601String(),
      if (weeklyApplicationsResetAt != null)
        'weeklyApplicationsResetAt':
            weeklyApplicationsResetAt!.toIso8601String(),
      if (lastApplicationAt != null)
        'lastApplicationAt': lastApplicationAt!.toIso8601String(),
      'mockPremiumEnabled': mockPremiumEnabled,
      'isAuthorizedTester': isAuthorizedTester,
      'openToMentorship': openToMentorship,
      if (mentorshipGoals != null) 'mentorshipGoals': mentorshipGoals,
      'guidanceAreas': guidanceAreas,
      'approvedMentors': approvedMentors,
    };
  }

  /// Serializes only client-writable fields permitted by Firestore `allow create`
  /// rules on `/candidates/{candidateId}`, stripping server-only quota, trial,
  /// billing, and tester flags.
  Map<String, dynamic> toFirestoreCreateMap() {
    final data = toMap();
    data.remove('latestGeneratedCv');
    data.remove('trialStartDate');
    data.remove('trialExpiryDate');
    data.remove('trialAiUsageCount');
    data.remove('activeReservationIds');
    data.remove('subscriptionPlanId');
    data.remove('subscriptionExpiryDate');
    data.remove('mockPremiumEnabled');
    data.remove('isAuthorizedTester');
    data.remove('weeklyApplicationsCount');
    data.remove('weeklyApplicationsWindowStart');
    data.remove('weeklyApplicationsResetAt');
    data.remove('lastApplicationAt');
    data.remove('careerGuidanceSeq');
    data.remove('latestCommittedGuidanceSeq');
    data.remove('lastAiUsageAt');
    data.remove('appleSubscriptionId');
    data.remove('razorpaySubscriptionId');
    data.remove('razorpayPaymentId');
    data.remove('razorpayOrderId');
    data.remove('approvedMentors');
    data['isPremium'] = false;
    data['subscriptionStatus'] = 'none';
    data['hasUsedTrial'] = false;
    data['openToMentorship'] = false;
    return data;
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
      uid: (uid != null && uid.isNotEmpty)
          ? uid
          : (map['uid']?.toString() ?? ''),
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
      weeklyApplicationsCount: (map['weeklyApplicationsCount'] is num)
          ? (map['weeklyApplicationsCount'] as num).toInt()
          : 0,
      weeklyApplicationsWindowStart:
          parseNullableDate(map['weeklyApplicationsWindowStart']),
      weeklyApplicationsResetAt:
          parseNullableDate(map['weeklyApplicationsResetAt']),
      lastApplicationAt: parseNullableDate(map['lastApplicationAt']),
      mockPremiumEnabled: map['mockPremiumEnabled'] is bool
          ? map['mockPremiumEnabled'] as bool
          : false,
      isAuthorizedTester: map['isAuthorizedTester'] is bool
          ? map['isAuthorizedTester'] as bool
          : false,
      openToMentorship: map['openToMentorship'] is bool
          ? map['openToMentorship'] as bool
          : false,
      mentorshipGoals: map['mentorshipGoals']?.toString(),
      guidanceAreas: parseStringList(map['guidanceAreas']),
      approvedMentors: parseStringList(map['approvedMentors']),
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
    int? weeklyApplicationsCount,
    DateTime? weeklyApplicationsWindowStart,
    DateTime? weeklyApplicationsResetAt,
    DateTime? lastApplicationAt,
    bool? mockPremiumEnabled,
    bool? isAuthorizedTester,
    bool? openToMentorship,
    String? mentorshipGoals,
    List<String>? guidanceAreas,
    List<String>? approvedMentors,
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
      weeklyApplicationsCount:
          weeklyApplicationsCount ?? this.weeklyApplicationsCount,
      weeklyApplicationsWindowStart:
          weeklyApplicationsWindowStart ?? this.weeklyApplicationsWindowStart,
      weeklyApplicationsResetAt:
          weeklyApplicationsResetAt ?? this.weeklyApplicationsResetAt,
      lastApplicationAt: lastApplicationAt ?? this.lastApplicationAt,
      mockPremiumEnabled: mockPremiumEnabled ?? this.mockPremiumEnabled,
      isAuthorizedTester: isAuthorizedTester ?? this.isAuthorizedTester,
      openToMentorship: openToMentorship ?? this.openToMentorship,
      mentorshipGoals: mentorshipGoals ?? this.mentorshipGoals,
      guidanceAreas: guidanceAreas ?? this.guidanceAreas,
      approvedMentors: approvedMentors ?? this.approvedMentors,
    );
  }
}
