import 'package:cloud_firestore/cloud_firestore.dart';

DateTime _parseDate(dynamic val) {
  if (val is Timestamp) return val.toDate();
  if (val is String) {
    try {
      return DateTime.parse(val);
    } catch (_) {}
  }
  return DateTime.now();
}

class AiCvSkillCategory {
  final String category;
  final List<String> skills;

  const AiCvSkillCategory({
    required this.category,
    required this.skills,
  });

  Map<String, dynamic> toMap() {
    return {
      'category': category,
      'skills': skills,
    };
  }

  factory AiCvSkillCategory.fromMap(Map<String, dynamic> map) {
    return AiCvSkillCategory(
      category: map['category']?.toString() ?? 'General Skills',
      skills: (map['skills'] is List)
          ? (map['skills'] as List).where((e) => e != null).map((e) => e.toString().trim()).toList()
          : <String>[],
    );
  }

  AiCvSkillCategory copyWith({
    String? category,
    List<String>? skills,
  }) {
    return AiCvSkillCategory(
      category: category ?? this.category,
      skills: skills ?? this.skills,
    );
  }
}

class AiCvExperience {
  final String id;
  final String jobTitle;
  final String companyName;
  final String employmentType;
  final String startDate;
  final String endDate;
  final bool isCurrent;
  final List<String> bulletPoints;

  const AiCvExperience({
    required this.id,
    required this.jobTitle,
    required this.companyName,
    this.employmentType = 'Full-time',
    required this.startDate,
    required this.endDate,
    this.isCurrent = false,
    required this.bulletPoints,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'jobTitle': jobTitle,
      'companyName': companyName,
      'employmentType': employmentType,
      'startDate': startDate,
      'endDate': endDate,
      'isCurrent': isCurrent,
      'bulletPoints': bulletPoints,
    };
  }

  factory AiCvExperience.fromMap(Map<String, dynamic> map) {
    return AiCvExperience(
      id: map['id']?.toString() ?? '',
      jobTitle: map['jobTitle']?.toString() ?? '',
      companyName: map['companyName']?.toString() ?? '',
      employmentType: map['employmentType']?.toString() ?? 'Full-time',
      startDate: map['startDate']?.toString() ?? '',
      endDate: map['endDate']?.toString() ?? '',
      isCurrent: map['isCurrent'] is bool ? map['isCurrent'] as bool : false,
      bulletPoints: (map['bulletPoints'] is List)
          ? (map['bulletPoints'] as List).where((e) => e != null).map((e) => e.toString()).toList()
          : <String>[],
    );
  }

  AiCvExperience copyWith({
    String? id,
    String? jobTitle,
    String? companyName,
    String? employmentType,
    String? startDate,
    String? endDate,
    bool? isCurrent,
    List<String>? bulletPoints,
  }) {
    return AiCvExperience(
      id: id ?? this.id,
      jobTitle: jobTitle ?? this.jobTitle,
      companyName: companyName ?? this.companyName,
      employmentType: employmentType ?? this.employmentType,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      isCurrent: isCurrent ?? this.isCurrent,
      bulletPoints: bulletPoints ?? this.bulletPoints,
    );
  }
}

class AiCvProject {
  final String id;
  final String title;
  final String role;
  final List<String> technologies;
  final String? link;
  final List<String> bulletPoints;

  const AiCvProject({
    required this.id,
    required this.title,
    required this.role,
    required this.technologies,
    this.link,
    required this.bulletPoints,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'role': role,
      'technologies': technologies,
      'link': link,
      'bulletPoints': bulletPoints,
    };
  }

  factory AiCvProject.fromMap(Map<String, dynamic> map) {
    return AiCvProject(
      id: map['id']?.toString() ?? '',
      title: map['title']?.toString() ?? '',
      role: map['role']?.toString() ?? '',
      technologies: (map['technologies'] is List)
          ? (map['technologies'] as List).where((e) => e != null).map((e) => e.toString()).toList()
          : <String>[],
      link: map['link']?.toString(),
      bulletPoints: (map['bulletPoints'] is List)
          ? (map['bulletPoints'] as List).where((e) => e != null).map((e) => e.toString()).toList()
          : <String>[],
    );
  }

  AiCvProject copyWith({
    String? id,
    String? title,
    String? role,
    List<String>? technologies,
    String? link,
    List<String>? bulletPoints,
  }) {
    return AiCvProject(
      id: id ?? this.id,
      title: title ?? this.title,
      role: role ?? this.role,
      technologies: technologies ?? this.technologies,
      link: link ?? this.link,
      bulletPoints: bulletPoints ?? this.bulletPoints,
    );
  }
}

class AiCvEducation {
  final String id;
  final String degree;
  final String institution;
  final String fieldOfStudy;
  final int startYear;
  final int endYear;
  final String? grade;

  const AiCvEducation({
    required this.id,
    required this.degree,
    required this.institution,
    required this.fieldOfStudy,
    required this.startYear,
    required this.endYear,
    this.grade,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'degree': degree,
      'institution': institution,
      'fieldOfStudy': fieldOfStudy,
      'startYear': startYear,
      'endYear': endYear,
      'grade': grade,
    };
  }

  factory AiCvEducation.fromMap(Map<String, dynamic> map) {
    int parseInt(dynamic val) {
      if (val is num) return val.toInt();
      if (val is String) return int.tryParse(val) ?? 0;
      return 0;
    }

    return AiCvEducation(
      id: map['id']?.toString() ?? '',
      degree: map['degree']?.toString() ?? '',
      institution: map['institution']?.toString() ?? '',
      fieldOfStudy: map['fieldOfStudy']?.toString() ?? '',
      startYear: parseInt(map['startYear']),
      endYear: parseInt(map['endYear']),
      grade: map['grade']?.toString(),
    );
  }

  AiCvEducation copyWith({
    String? id,
    String? degree,
    String? institution,
    String? fieldOfStudy,
    int? startYear,
    int? endYear,
    String? grade,
  }) {
    return AiCvEducation(
      id: id ?? this.id,
      degree: degree ?? this.degree,
      institution: institution ?? this.institution,
      fieldOfStudy: fieldOfStudy ?? this.fieldOfStudy,
      startYear: startYear ?? this.startYear,
      endYear: endYear ?? this.endYear,
      grade: grade ?? this.grade,
    );
  }
}

class AiCvCertification {
  final String name;
  final String organization;
  final String issueDate;
  final String? expiryDate;
  final String? credentialUrl;

  const AiCvCertification({
    required this.name,
    required this.organization,
    required this.issueDate,
    this.expiryDate,
    this.credentialUrl,
  });

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'organization': organization,
      'issueDate': issueDate,
      'expiryDate': expiryDate,
      'credentialUrl': credentialUrl,
    };
  }

  factory AiCvCertification.fromMap(Map<String, dynamic> map) {
    return AiCvCertification(
      name: map['name']?.toString() ?? '',
      organization: map['organization']?.toString() ?? '',
      issueDate: map['issueDate']?.toString() ?? '',
      expiryDate: map['expiryDate']?.toString(),
      credentialUrl: map['credentialUrl']?.toString(),
    );
  }

  AiCvCertification copyWith({
    String? name,
    String? organization,
    String? issueDate,
    String? expiryDate,
    String? credentialUrl,
  }) {
    return AiCvCertification(
      name: name ?? this.name,
      organization: organization ?? this.organization,
      issueDate: issueDate ?? this.issueDate,
      expiryDate: expiryDate ?? this.expiryDate,
      credentialUrl: credentialUrl ?? this.credentialUrl,
    );
  }
}

class AiCvLanguage {
  final String name;
  final String proficiency;

  const AiCvLanguage({
    required this.name,
    required this.proficiency,
  });

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'proficiency': proficiency,
    };
  }

  factory AiCvLanguage.fromMap(Map<String, dynamic> map) {
    return AiCvLanguage(
      name: map['name']?.toString() ?? '',
      proficiency: map['proficiency']?.toString() ?? 'Fluent',
    );
  }
}

class AiCvModel {
  final String id;
  final String candidateId;
  final String fullName;
  final String email;
  final String phone;
  final String location;
  final String targetJobRole;
  final String targetIndustry;
  final String summary;
  final List<AiCvSkillCategory> skillCategories;
  final List<AiCvExperience> workExperience;
  final List<AiCvExperience> internships;
  final List<AiCvProject> projects;
  final List<AiCvEducation> education;
  final List<AiCvCertification> certifications;
  final List<String> achievements;
  final List<AiCvLanguage> languages;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isSaved;

  const AiCvModel({
    required this.id,
    required this.candidateId,
    required this.fullName,
    required this.email,
    required this.phone,
    required this.location,
    required this.targetJobRole,
    this.targetIndustry = '',
    required this.summary,
    required this.skillCategories,
    required this.workExperience,
    this.internships = const [],
    required this.projects,
    required this.education,
    this.certifications = const [],
    this.achievements = const [],
    this.languages = const [],
    required this.createdAt,
    required this.updatedAt,
    this.isSaved = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'candidateId': candidateId,
      'fullName': fullName,
      'email': email,
      'phone': phone,
      'location': location,
      'targetJobRole': targetJobRole,
      'targetIndustry': targetIndustry,
      'summary': summary,
      'skillCategories': skillCategories.map((x) => x.toMap()).toList(),
      'workExperience': workExperience.map((x) => x.toMap()).toList(),
      'internships': internships.map((x) => x.toMap()).toList(),
      'projects': projects.map((x) => x.toMap()).toList(),
      'education': education.map((x) => x.toMap()).toList(),
      'certifications': certifications.map((x) => x.toMap()).toList(),
      'achievements': achievements,
      'languages': languages.map((x) => x.toMap()).toList(),
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'isSaved': isSaved,
    };
  }

  factory AiCvModel.fromMap(Map<String, dynamic> map, {String? id}) {
    Map<String, dynamic> deepConvertMap(Map raw) {
      return raw.map((key, value) {
        if (value is Map) {
          return MapEntry(key.toString(), deepConvertMap(value));
        }
        if (value is List) {
          return MapEntry(
            key.toString(),
            value.map((item) => item is Map ? deepConvertMap(item) : item).toList(),
          );
        }
        return MapEntry(key.toString(), value);
      });
    }

    List<T> parseList<T>(dynamic raw, T Function(Map<String, dynamic>) fromMap) {
      if (raw is List) {
        return raw
            .whereType<Map>()
            .map((item) => fromMap(deepConvertMap(item)))
            .toList();
      }
      return [];
    }

    List<AiCvLanguage> parseLanguages(dynamic raw) {
      if (raw is List) {
        return parseList(raw, AiCvLanguage.fromMap);
      }
      if (raw is Map) {
        return raw.entries
            .where((e) => e.key != null && e.key.toString().trim().isNotEmpty)
            .map(
              (e) => AiCvLanguage(
                name: e.key.toString().trim(),
                proficiency: e.value?.toString().trim().isNotEmpty == true
                    ? e.value.toString().trim()
                    : 'Fluent',
              ),
            )
            .toList();
      }
      return [];
    }

    List<String> parseStringList(dynamic raw) {
      if (raw is List) {
        return raw.where((e) => e != null).map((e) => e.toString()).toList();
      }
      if (raw is String && raw.trim().isNotEmpty) {
        return [raw.trim()];
      }
      return [];
    }

    return AiCvModel(
      id: id ?? map['id']?.toString() ?? '',
      candidateId: map['candidateId']?.toString() ?? '',
      fullName: map['fullName']?.toString() ?? '',
      email: map['email']?.toString() ?? '',
      phone: map['phone']?.toString() ?? '',
      location: map['location']?.toString() ?? '',
      targetJobRole: map['targetJobRole']?.toString() ?? '',
      targetIndustry: map['targetIndustry']?.toString() ?? '',
      summary: map['summary']?.toString() ?? '',
      skillCategories: parseList(map['skillCategories'], AiCvSkillCategory.fromMap),
      workExperience: parseList(map['workExperience'], AiCvExperience.fromMap),
      internships: parseList(map['internships'], AiCvExperience.fromMap),
      projects: parseList(map['projects'], AiCvProject.fromMap),
      education: parseList(map['education'], AiCvEducation.fromMap),
      certifications: parseList(map['certifications'], AiCvCertification.fromMap),
      achievements: parseStringList(map['achievements']),
      languages: parseLanguages(map['languages']),
      createdAt: _parseDate(map['createdAt']),
      updatedAt: _parseDate(map['updatedAt']),
      isSaved: map['isSaved'] is bool ? map['isSaved'] as bool : false,
    );
  }

  AiCvModel copyWith({
    String? id,
    String? candidateId,
    String? fullName,
    String? email,
    String? phone,
    String? location,
    String? targetJobRole,
    String? targetIndustry,
    String? summary,
    List<AiCvSkillCategory>? skillCategories,
    List<AiCvExperience>? workExperience,
    List<AiCvExperience>? internships,
    List<AiCvProject>? projects,
    List<AiCvEducation>? education,
    List<AiCvCertification>? certifications,
    List<String>? achievements,
    List<AiCvLanguage>? languages,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? isSaved,
  }) {
    return AiCvModel(
      id: id ?? this.id,
      candidateId: candidateId ?? this.candidateId,
      fullName: fullName ?? this.fullName,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      location: location ?? this.location,
      targetJobRole: targetJobRole ?? this.targetJobRole,
      targetIndustry: targetIndustry ?? this.targetIndustry,
      summary: summary ?? this.summary,
      skillCategories: skillCategories ?? this.skillCategories,
      workExperience: workExperience ?? this.workExperience,
      internships: internships ?? this.internships,
      projects: projects ?? this.projects,
      education: education ?? this.education,
      certifications: certifications ?? this.certifications,
      achievements: achievements ?? this.achievements,
      languages: languages ?? this.languages,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isSaved: isSaved ?? this.isSaved,
    );
  }
}

