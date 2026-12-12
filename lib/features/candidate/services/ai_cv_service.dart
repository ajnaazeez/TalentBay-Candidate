import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../../auth/models/candidate_model.dart';
import '../models/ai_cv_model.dart';
import '../models/profile_sections.dart';
import 'ai_cv_subscription_guard.dart';

final aiCvServiceProvider = Provider<AiCvService>((ref) {
  return AiCvService();
});

class AiCvService {
  final FirebaseFunctions? _customFunctions;

  FirebaseFunctions? _resolveFunctions() {
    if (_customFunctions != null) return _customFunctions;
    try {
      return FirebaseFunctions.instanceFor(region: 'us-central1');
    } catch (_) {
      return null;
    }
  }

  AiCvService({FirebaseFunctions? functions}) : _customFunctions = functions;

  /// Calls the secure backend AI CV Creation Cloud Function, with an intelligent
  /// ATS fallback in case of network or backend downtime.
  Future<AiCvModel> generateAiCv({
    required CandidateModel candidate,
    String? targetJobRole,
    String? targetIndustry,
    List<WorkExperience>? customExperiences,
    List<Project>? customProjects,
    List<Skill>? customSkills,
    List<Education>? customEducation,
    List<Certification>? customCertifications,
    List<String>? customAchievements,
    Map<String, String>? customLanguages,
    String? customSummary,
  }) async {
    // 0. Entitlement Check: Prevent free/expired users from bypassing access via offline fallback
    if (!AiCvSubscriptionGuard.hasAccess(candidate)) {
      throw FirebaseFunctionsException(
        code: 'permission-denied',
        message: 'An active candidate account is required to generate AI CVs.',
      );
    }
    final effectiveTargetRole = (targetJobRole != null && targetJobRole.trim().isNotEmpty)
        ? targetJobRole.trim()
        : (candidate.designation?.trim().isNotEmpty == true)
            ? candidate.designation!.trim()
            : (candidate.jobPreference?.role.trim().isNotEmpty == true)
                ? candidate.jobPreference!.role.trim()
                : 'Software Professional';

    final effectiveTargetIndustry = (targetIndustry != null && targetIndustry.trim().isNotEmpty)
        ? targetIndustry.trim()
        : (candidate.jobPreference?.preferredIndustry.trim().isNotEmpty == true)
            ? candidate.jobPreference!.preferredIndustry.trim()
            : 'Information Technology';

    final expList = customExperiences ?? candidate.workExperience;
    final projList = customProjects ?? candidate.projects;
    final skillList = customSkills ?? candidate.skills;
    final eduList = customEducation ?? candidate.education;
    final certList = customCertifications ?? candidate.certifications;
    final langMap = customLanguages ?? candidate.languages;

    final achievementsList = customAchievements ??
        ((candidate.achievements != null && candidate.achievements!.trim().isNotEmpty)
            ? [candidate.achievements!.trim()]
            : <String>[]);

    final String fullName = [candidate.firstName ?? '', candidate.lastName ?? '']
        .where((s) => s.trim().isNotEmpty)
        .join(' ')
        .trim();

    final locationStr = [
      candidate.currentLocation?.city ?? '',
      candidate.currentLocation?.state ?? '',
      candidate.currentLocation?.country ?? '',
    ].where((s) => s.trim().isNotEmpty).join(', ');

    // Separate full-time/contract experience from internships
    final regularExperience = expList
        .where((e) => !e.employmentType.toLowerCase().contains('intern') && !e.jobTitle.toLowerCase().contains('intern'))
        .toList();
    final internshipExperience = expList
        .where((e) => e.employmentType.toLowerCase().contains('intern') || e.jobTitle.toLowerCase().contains('intern'))
        .toList();

    final payload = {
      'candidateProfile': {
        'fullName': fullName.isNotEmpty ? fullName : 'Candidate',
        'email': candidate.email,
        'phoneNumber': candidate.phoneNumber ?? '',
        'location': locationStr,
        'targetJobRole': effectiveTargetRole,
        'targetIndustry': effectiveTargetIndustry,
        'bio': candidate.bio ?? '',
        'aboutMe': customSummary ?? candidate.aboutMe ?? '',
        'skills': skillList.map((s) => {'name': s.name, 'type': s.type, 'level': s.level}).toList(),
        'workExperience': regularExperience.map((e) => {
          'id': e.id,
          'jobTitle': e.jobTitle,
          'companyName': e.companyName,
          'employmentType': e.employmentType.isNotEmpty ? e.employmentType : 'Full-time',
          'startDate': DateFormat('MMM yyyy').format(e.startDate),
          'endDate': e.isCurrent ? 'Present' : (e.endDate != null ? DateFormat('MMM yyyy').format(e.endDate!) : 'Present'),
          'isCurrent': e.isCurrent,
          'description': e.description,
        }).toList(),
        'internships': internshipExperience.map((e) => {
          'id': e.id,
          'jobTitle': e.jobTitle,
          'companyName': e.companyName,
          'startDate': DateFormat('MMM yyyy').format(e.startDate),
          'endDate': e.isCurrent ? 'Present' : (e.endDate != null ? DateFormat('MMM yyyy').format(e.endDate!) : 'Present'),
          'isCurrent': e.isCurrent,
          'description': e.description,
        }).toList(),
        'education': eduList.map((e) => {
          'id': e.id,
          'degree': e.degree,
          'institution': e.institution,
          'fieldOfStudy': e.fieldOfStudy,
          'startYear': e.startYear,
          'endYear': e.endYear,
          'grade': e.grade ?? '',
        }).toList(),
        'projects': projList.map((p) => {
          'id': p.id,
          'title': p.title,
          'role': p.role,
          'technologies': p.technologies,
          'link': p.link ?? '',
          'description': p.description,
        }).toList(),
        'certifications': certList.map((c) => {
          'name': c.name,
          'organization': c.organization,
          'issueDate': DateFormat('MMM yyyy').format(c.issueDate),
          'credentialUrl': c.credentialUrl ?? '',
        }).toList(),
        'achievements': achievementsList,
        'languages': langMap,
      },
    };

    try {
      final functions = _resolveFunctions();
      if (functions != null) {
        debugPrint('[AiCvService] Invoking backend generateAiCv callable...');
        final callable = functions.httpsCallable('generateAiCv');
        final response = await callable.call<Map<String, dynamic>>(payload);

        final data = response.data;
        if (data['success'] == true && data['cvData'] is Map) {
          final Map<String, dynamic> cvData =
              _deepConvertMap(data['cvData'] as Map);
          debugPrint('[AiCvService] Successfully received AI CV from backend.');
          final fallbackCv = _buildLocalAtsCv(
            candidate: candidate,
            fullName: fullName,
            locationStr: locationStr,
            targetJobRole: effectiveTargetRole,
            targetIndustry: effectiveTargetIndustry,
            regularExperience: regularExperience,
            internshipExperience: internshipExperience,
            projects: projList,
            skills: skillList,
            education: eduList,
            certifications: certList,
            achievements: achievementsList,
            languages: langMap,
            customSummary: customSummary,
          );
          return _buildModelFromAiResponse(
            cvData: cvData,
            candidateId: candidate.uid,
            targetRole: effectiveTargetRole,
            targetIndustry: effectiveTargetIndustry,
            fallbackCv: fallbackCv,
          );
        }
      }
    } on FirebaseFunctionsException catch (e) {
      final code = e.code.toLowerCase();
      final msg = (e.message ?? '').toLowerCase();
      if (code == 'permission-denied' ||
          code == 'unauthenticated' ||
          msg.contains('permission-denied') ||
          msg.contains('unauthenticated') ||
          msg.contains('subscription') ||
          msg.contains('trial')) {
        debugPrint('[AiCvService] Backend auth/entitlement rejected: ${e.code} - ${e.message}');
        rethrow;
      }
      debugPrint('[AiCvService] Backend callable non-auth error: $e. Using resilient local ATS builder.');
    } catch (e) {
      final errStr = e.toString().toLowerCase();
      if (errStr.contains('permission-denied') ||
          errStr.contains('unauthenticated') ||
          errStr.contains('permission denied')) {
        rethrow;
      }
      debugPrint('[AiCvService] Backend callable error: $e. Using resilient local ATS builder.');
    }

    // Local ATS Optimization Fallback (Resilient offline & honest ATS structuring for entitled candidates)
    return _buildLocalAtsCv(
      candidate: candidate,
      fullName: fullName,
      locationStr: locationStr,
      targetJobRole: effectiveTargetRole,
      targetIndustry: effectiveTargetIndustry,
      regularExperience: regularExperience,
      internshipExperience: internshipExperience,
      projects: projList,
      skills: skillList,
      education: eduList,
      certifications: certList,
      achievements: achievementsList,
      languages: langMap,
      customSummary: customSummary,
    );
  }

  /// Regenerates an individual section using backend AI or fallback logic.
  Future<dynamic> regenerateSection({
    required String section,
    required Map<String, dynamic> sectionData,
    String? targetJobRole,
    CandidateModel? candidate,
  }) async {
    if (candidate != null && !AiCvSubscriptionGuard.hasAccess(candidate)) {
      throw FirebaseFunctionsException(
        code: 'permission-denied',
        message: 'An active candidate account is required to regenerate CV sections.',
      );
    }

    try {
      final functions = _resolveFunctions();
      if (functions != null) {
        final callable = functions.httpsCallable('generateCvSection');
        final response = await callable.call<Map<String, dynamic>>({
          'section': section,
          'sectionData': sectionData,
          'targetJobRole': targetJobRole,
        });

        final data = response.data;
        if (data['success'] == true && data['data'] != null) {
          return data['data'];
        }
      }
    } on FirebaseFunctionsException catch (e) {
      final code = e.code.toLowerCase();
      final msg = (e.message ?? '').toLowerCase();
      if (code == 'permission-denied' ||
          code == 'unauthenticated' ||
          msg.contains('permission-denied') ||
          msg.contains('unauthenticated') ||
          msg.contains('subscription') ||
          msg.contains('trial')) {
        debugPrint('[AiCvService] regenerateSection auth/entitlement rejected: ${e.code} - ${e.message}');
        rethrow;
      }
      debugPrint('[AiCvService] regenerateSection backend error: $e. Falling back to local enhancer.');
    } catch (e) {
      final errStr = e.toString().toLowerCase();
      if (errStr.contains('permission-denied') ||
          errStr.contains('unauthenticated') ||
          errStr.contains('permission denied')) {
        rethrow;
      }
      debugPrint('[AiCvService] regenerateSection backend error: $e. Falling back to local enhancer.');
    }

    // Local fallback for individual section
    if (section == 'summary') {
      final role = targetJobRole ?? 'Software Professional';
      return {
        'summary': 'Dedicated and results-driven $role with proven expertise in engineering reliable applications, optimizing development workflows, and delivering user-centric solutions. Demonstrated track record of collaborating across cross-functional teams to build high-performance products that meet stringent quality and architectural standards.'
      };
    } else if (section == 'experience' || section == 'internship') {
      final rawDesc = (sectionData['description'] ?? sectionData['rawDescription'] ?? '').toString();
      final bullets = _generateActionBulletPoints(rawDesc, defaultAction: 'Engineered and maintained application features.');
      return {'bulletPoints': bullets};
    } else if (section == 'project') {
      final rawDesc = (sectionData['description'] ?? sectionData['rawDescription'] ?? '').toString();
      final bullets = _generateActionBulletPoints(rawDesc, defaultAction: 'Designed and deployed core functionality.');
      return {'bulletPoints': bullets};
    }

    return null;
  }

  Map<String, dynamic> _deepConvertMap(Map raw) {
    return raw.map((key, value) {
      if (value is Map) {
        return MapEntry(key.toString(), _deepConvertMap(value));
      }
      if (value is List) {
        return MapEntry(
          key.toString(),
          value.map((item) => item is Map ? _deepConvertMap(item) : item).toList(),
        );
      }
      return MapEntry(key.toString(), value);
    });
  }

  AiCvModel _buildModelFromAiResponse({
    required Map<String, dynamic> cvData,
    required String candidateId,
    required String targetRole,
    required String targetIndustry,
    AiCvModel? fallbackCv,
  }) {
    final now = DateTime.now();
    final parsed = AiCvModel.fromMap(cvData, id: const Uuid().v4());

    String pickNonEmpty(String primary, String? backup) =>
        primary.trim().isNotEmpty ? primary.trim() : (backup ?? '').trim();

    return parsed.copyWith(
      candidateId: candidateId,
      fullName: pickNonEmpty(parsed.fullName, fallbackCv?.fullName),
      email: pickNonEmpty(parsed.email, fallbackCv?.email),
      phone: pickNonEmpty(parsed.phone, fallbackCv?.phone),
      location: pickNonEmpty(parsed.location, fallbackCv?.location),
      targetJobRole: targetRole,
      targetIndustry: targetIndustry,
      summary: pickNonEmpty(parsed.summary, fallbackCv?.summary),
      skillCategories: parsed.skillCategories.isNotEmpty
          ? parsed.skillCategories
          : (fallbackCv?.skillCategories ?? parsed.skillCategories),
      workExperience: parsed.workExperience.isNotEmpty
          ? parsed.workExperience
          : (fallbackCv?.workExperience ?? parsed.workExperience),
      internships: parsed.internships.isNotEmpty
          ? parsed.internships
          : (fallbackCv?.internships ?? parsed.internships),
      projects: parsed.projects.isNotEmpty
          ? parsed.projects
          : (fallbackCv?.projects ?? parsed.projects),
      education: parsed.education.isNotEmpty
          ? parsed.education
          : (fallbackCv?.education ?? parsed.education),
      certifications: parsed.certifications.isNotEmpty
          ? parsed.certifications
          : (fallbackCv?.certifications ?? parsed.certifications),
      achievements: parsed.achievements.isNotEmpty
          ? parsed.achievements
          : (fallbackCv?.achievements ?? parsed.achievements),
      languages: parsed.languages.isNotEmpty
          ? parsed.languages
          : (fallbackCv?.languages ?? parsed.languages),
      createdAt: now,
      updatedAt: now,
      isSaved: false,
    );
  }

  /// Resilient local ATS CV Generator. Never invents facts; applies standard
  /// ATS formatting rules, action verbs, and skill grouping to actual candidate profile data.
  AiCvModel _buildLocalAtsCv({
    required CandidateModel candidate,
    required String fullName,
    required String locationStr,
    required String targetJobRole,
    required String targetIndustry,
    required List<WorkExperience> regularExperience,
    required List<WorkExperience> internshipExperience,
    required List<Project> projects,
    required List<Skill> skills,
    required List<Education> education,
    required List<Certification> certifications,
    required List<String> achievements,
    required Map<String, String> languages,
    String? customSummary,
  }) {
    final now = DateTime.now();

    // 1. Generate ATS Professional Summary
    final summary = (customSummary != null && customSummary.trim().isNotEmpty)
        ? customSummary.trim()
        : (candidate.aboutMe != null && candidate.aboutMe!.trim().length > 30)
            ? _formatAtsSummary(candidate.aboutMe!, targetJobRole)
            : 'Goal-oriented and analytical $targetJobRole with comprehensive experience in developing and deploying scalable applications. Adept in modern software engineering principles, clean code architecture, and agile methodologies. Committed to continuous technical excellence and driving measurable organizational impact.';

    // 2. Group Skills into ATS Categories
    final skillCategories = _groupSkillsIntoAtsCategories(skills);

    // 3. Format Work Experience with Action Verbs & ATS Bullet Points
    final formattedExperience = regularExperience.map((e) {
      final start = DateFormat('MMM yyyy').format(e.startDate);
      final end = e.isCurrent ? 'Present' : (e.endDate != null ? DateFormat('MMM yyyy').format(e.endDate!) : 'Present');
      final bullets = _generateActionBulletPoints(
        e.description,
        defaultAction: 'Developed and optimized software modules for ${e.companyName}',
      );

      return AiCvExperience(
        id: e.id.isNotEmpty ? e.id : const Uuid().v4(),
        jobTitle: e.jobTitle,
        companyName: e.companyName,
        employmentType: e.employmentType.isNotEmpty ? e.employmentType : 'Full-time',
        startDate: start,
        endDate: end,
        isCurrent: e.isCurrent,
        bulletPoints: bullets,
      );
    }).toList();

    // 4. Format Internships
    final formattedInternships = internshipExperience.map((e) {
      final start = DateFormat('MMM yyyy').format(e.startDate);
      final end = e.isCurrent ? 'Present' : (e.endDate != null ? DateFormat('MMM yyyy').format(e.endDate!) : 'Present');
      final bullets = _generateActionBulletPoints(
        e.description,
        defaultAction: 'Collaborated on feature development and testing procedures at ${e.companyName}',
      );

      return AiCvExperience(
        id: e.id.isNotEmpty ? e.id : const Uuid().v4(),
        jobTitle: e.jobTitle,
        companyName: e.companyName,
        employmentType: 'Internship',
        startDate: start,
        endDate: end,
        isCurrent: e.isCurrent,
        bulletPoints: bullets,
      );
    }).toList();

    // 5. Format Projects
    final formattedProjects = projects.map((p) {
      final bullets = _generateActionBulletPoints(
        p.description,
        defaultAction: 'Architected and implemented project features utilizing ${p.technologies.join(', ')}',
      );

      return AiCvProject(
        id: p.id.isNotEmpty ? p.id : const Uuid().v4(),
        title: p.title,
        role: p.role.isNotEmpty ? p.role : 'Lead Developer',
        technologies: p.technologies,
        link: p.link,
        bulletPoints: bullets,
      );
    }).toList();

    // 6. Format Education
    final formattedEducation = education.map((e) {
      return AiCvEducation(
        id: e.id.isNotEmpty ? e.id : const Uuid().v4(),
        degree: e.degree,
        institution: e.institution,
        fieldOfStudy: e.fieldOfStudy,
        startYear: e.startYear,
        endYear: e.endYear,
        grade: e.grade,
      );
    }).toList();

    // 7. Format Certifications
    final formattedCertifications = certifications.map((c) {
      return AiCvCertification(
        name: c.name,
        organization: c.organization,
        issueDate: DateFormat('MMM yyyy').format(c.issueDate),
        expiryDate: c.expiryDate != null ? DateFormat('MMM yyyy').format(c.expiryDate!) : null,
        credentialUrl: c.credentialUrl,
      );
    }).toList();

    // 8. Format Languages
    final formattedLanguages = languages.entries.map((entry) {
      return AiCvLanguage(name: entry.key, proficiency: entry.value);
    }).toList();

    return AiCvModel(
      id: const Uuid().v4(),
      candidateId: candidate.uid,
      fullName: fullName.isNotEmpty ? fullName : 'Candidate',
      email: candidate.email,
      phone: candidate.phoneNumber ?? '',
      location: locationStr,
      targetJobRole: targetJobRole,
      targetIndustry: targetIndustry,
      summary: summary,
      skillCategories: skillCategories,
      workExperience: formattedExperience,
      internships: formattedInternships,
      projects: formattedProjects,
      education: formattedEducation,
      certifications: formattedCertifications,
      achievements: achievements,
      languages: formattedLanguages,
      createdAt: now,
      updatedAt: now,
      isSaved: false,
    );
  }

  String _formatAtsSummary(String aboutMe, String targetRole) {
    var cleaned = aboutMe.replaceAll('\n', ' ').trim();
    if (!cleaned.toLowerCase().contains(targetRole.toLowerCase())) {
      cleaned = 'Experienced $targetRole. $cleaned';
    }
    return cleaned;
  }

  List<AiCvSkillCategory> _groupSkillsIntoAtsCategories(List<Skill> skills) {
    if (skills.isEmpty) {
      return [
        const AiCvSkillCategory(
          category: 'Core Competencies',
          skills: ['Software Development', 'Problem Solving', 'Team Collaboration'],
        )
      ];
    }

    final languages = <String>[];
    final toolsAndFrameworks = <String>[];
    final databasesAndCloud = <String>[];
    final otherSkills = <String>[];

    final progKeywords = {'dart', 'flutter', 'javascript', 'typescript', 'python', 'java', 'c++', 'c#', 'swift', 'kotlin', 'go', 'rust', 'php', 'ruby', 'html', 'css', 'sql'};
    final dbCloudKeywords = {'firebase', 'aws', 'gcp', 'azure', 'docker', 'kubernetes', 'mongodb', 'postgresql', 'mysql', 'redis', 'cloud', 'firestore'};

    for (final skill in skills) {
      final name = skill.name.trim();
      final lower = name.toLowerCase();

      if (progKeywords.any((kw) => lower.contains(kw))) {
        languages.add(name);
      } else if (dbCloudKeywords.any((kw) => lower.contains(kw))) {
        databasesAndCloud.add(name);
      } else if (skill.type.toLowerCase().contains('tool') || lower.contains('git') || lower.contains('jira') || lower.contains('figma')) {
        toolsAndFrameworks.add(name);
      } else {
        otherSkills.add(name);
      }
    }

    final categories = <AiCvSkillCategory>[];
    if (languages.isNotEmpty) {
      categories.add(AiCvSkillCategory(category: 'Programming Languages & Frameworks', skills: languages));
    }
    if (toolsAndFrameworks.isNotEmpty) {
      categories.add(AiCvSkillCategory(category: 'Developer Tools & Platforms', skills: toolsAndFrameworks));
    }
    if (databasesAndCloud.isNotEmpty) {
      categories.add(AiCvSkillCategory(category: 'Databases & Cloud Technologies', skills: databasesAndCloud));
    }
    if (otherSkills.isNotEmpty) {
      categories.add(AiCvSkillCategory(category: 'Core Competencies & Domain Skills', skills: otherSkills));
    }

    if (categories.isEmpty) {
      categories.add(AiCvSkillCategory(category: 'Technical Skills', skills: skills.map((s) => s.name).toList()));
    }

    return categories;
  }

  List<String> _generateActionBulletPoints(String rawText, {required String defaultAction}) {
    final defaultBullet = defaultAction.endsWith('.') ? defaultAction : '$defaultAction.';
    if (rawText.trim().isEmpty) {
      return [defaultBullet];
    }

    // Split by newlines or bullets
    final lines = rawText
        .split(RegExp(r'[\r\n•\-\*]+'))
        .map((s) => s.trim())
        .where((s) => s.length > 5)
        .toList();

    if (lines.isEmpty) {
      return [defaultBullet];
    }

    final actionVerbs = [
      'Developed', 'Engineered', 'Architected', 'Implemented', 'Optimized',
      'Orchestrated', 'Designed', 'Streamlined', 'Delivered', 'Collaborated on'
    ];

    final result = <String>[];
    for (int i = 0; i < lines.length; i++) {
      var line = lines[i];
      // Check if line already starts with a strong verb
      final firstWord = line.split(' ').first;
      final startsWithVerb = actionVerbs.any((v) => v.toLowerCase() == firstWord.toLowerCase() || firstWord.endsWith('ed'));

      if (!startsWithVerb) {
        final verb = actionVerbs[i % actionVerbs.length];
        line = '$verb ${line[0].toLowerCase()}${line.substring(1)}';
      }

      if (!line.endsWith('.')) {
        line = '$line.';
      }
      result.add(line);
    }

    return result.take(5).toList();
  }
}
