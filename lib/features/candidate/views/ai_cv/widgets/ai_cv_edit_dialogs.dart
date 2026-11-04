import 'package:flutter/material.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../models/ai_cv_model.dart';
import '../../../models/profile_sections.dart';

class AiCvEditDialogs {
  /// Dialog to edit Professional Summary.
  static Future<String?> editSummary(
    BuildContext context, {
    required String currentSummary,
  }) async {
    final controller = TextEditingController(text: currentSummary);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: isDark ? AppColors.surfaceDark : Colors.white,
          title: Text(
            'Edit Professional Summary',
            style: TextStyle(
              color: isDark ? AppColors.textMainDark : AppColors.textMainLight,
              fontWeight: FontWeight.bold,
              fontSize: 18,
            ),
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: TextField(
              controller: controller,
              maxLines: 6,
              style: TextStyle(
                color: isDark ? AppColors.textMainDark : AppColors.textMainLight,
                fontSize: 14,
              ),
              decoration: InputDecoration(
                hintText: 'Enter your ATS-optimized professional summary...',
                hintStyle: TextStyle(
                  color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(
                    color: isDark ? AppColors.borderDark : AppColors.borderLight,
                  ),
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                'Cancel',
                style: TextStyle(
                  color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                ),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(controller.text.trim()),
              style: ElevatedButton.styleFrom(
                backgroundColor: isDark ? AppColors.primaryDark : AppColors.primaryLight,
                foregroundColor: Colors.white,
              ),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }

  /// Dialog to edit Personal Contact Information.
  static Future<Map<String, String>?> editPersonalInfo(
    BuildContext context, {
    required String fullName,
    required String email,
    required String phone,
    required String location,
    required String targetJobRole,
  }) async {
    final nameCtrl = TextEditingController(text: fullName);
    final emailCtrl = TextEditingController(text: email);
    final phoneCtrl = TextEditingController(text: phone);
    final locationCtrl = TextEditingController(text: location);
    final roleCtrl = TextEditingController(text: targetJobRole);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return showDialog<Map<String, String>>(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: isDark ? AppColors.surfaceDark : Colors.white,
          title: Text(
            'Edit Header Details',
            style: TextStyle(
              color: isDark ? AppColors.textMainDark : AppColors.textMainLight,
              fontWeight: FontWeight.bold,
              fontSize: 18,
            ),
          ),
          content: SingleChildScrollView(
            child: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildTextField(nameCtrl, 'Full Name', isDark),
                  const SizedBox(height: 12),
                  _buildTextField(roleCtrl, 'Target Job Role', isDark),
                  const SizedBox(height: 12),
                  _buildTextField(emailCtrl, 'Email Address', isDark),
                  const SizedBox(height: 12),
                  _buildTextField(phoneCtrl, 'Phone Number', isDark),
                  const SizedBox(height: 12),
                  _buildTextField(locationCtrl, 'Location (City, State, Country)', isDark),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                'Cancel',
                style: TextStyle(
                  color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                ),
              ),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.of(context).pop({
                  'fullName': nameCtrl.text.trim(),
                  'targetJobRole': roleCtrl.text.trim(),
                  'email': emailCtrl.text.trim(),
                  'phone': phoneCtrl.text.trim(),
                  'location': locationCtrl.text.trim(),
                });
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: isDark ? AppColors.primaryDark : AppColors.primaryLight,
                foregroundColor: Colors.white,
              ),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }

  /// Dialog to edit Experience item & bullet points.
  static Future<AiCvExperience?> editExperience(
    BuildContext context, {
    required AiCvExperience experience,
  }) async {
    final titleCtrl = TextEditingController(text: experience.jobTitle);
    final companyCtrl = TextEditingController(text: experience.companyName);
    final typeCtrl = TextEditingController(text: experience.employmentType);
    final startCtrl = TextEditingController(text: experience.startDate);
    final endCtrl = TextEditingController(text: experience.endDate);
    final bulletsCtrl = TextEditingController(text: experience.bulletPoints.join('\n'));
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return showDialog<AiCvExperience>(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: isDark ? AppColors.surfaceDark : Colors.white,
          title: Text(
            'Edit Experience Entry',
            style: TextStyle(
              color: isDark ? AppColors.textMainDark : AppColors.textMainLight,
              fontWeight: FontWeight.bold,
              fontSize: 18,
            ),
          ),
          content: SingleChildScrollView(
            child: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildTextField(titleCtrl, 'Job Title', isDark),
                  const SizedBox(height: 10),
                  _buildTextField(companyCtrl, 'Company Name', isDark),
                  const SizedBox(height: 10),
                  _buildTextField(typeCtrl, 'Employment Type (e.g. Full-time, Internship)', isDark),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: _buildTextField(startCtrl, 'Start Date (MMM yyyy)', isDark)),
                      const SizedBox(width: 8),
                      Expanded(child: _buildTextField(endCtrl, 'End Date / Present', isDark)),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'ATS Bullet Points (one per line):',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: bulletsCtrl,
                    maxLines: 6,
                    style: TextStyle(
                      color: isDark ? AppColors.textMainDark : AppColors.textMainLight,
                      fontSize: 13,
                    ),
                    decoration: InputDecoration(
                      hintText: '• Action verb + what was achieved...\n• Action verb + technologies used...',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                final bulletList = bulletsCtrl.text
                    .split('\n')
                    .map((s) => s.replaceAll(RegExp(r'^[•\-\*]\s*'), '').trim())
                    .where((s) => s.isNotEmpty)
                    .toList();

                Navigator.of(context).pop(
                  experience.copyWith(
                    jobTitle: titleCtrl.text.trim(),
                    companyName: companyCtrl.text.trim(),
                    employmentType: typeCtrl.text.trim(),
                    startDate: startCtrl.text.trim(),
                    endDate: endCtrl.text.trim(),
                    bulletPoints: bulletList,
                  ),
                );
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }

  /// Dialog to edit Project item & bullet points.
  static Future<AiCvProject?> editProject(
    BuildContext context, {
    required AiCvProject project,
  }) async {
    final titleCtrl = TextEditingController(text: project.title);
    final roleCtrl = TextEditingController(text: project.role);
    final techCtrl = TextEditingController(text: project.technologies.join(', '));
    final linkCtrl = TextEditingController(text: project.link ?? '');
    final bulletsCtrl = TextEditingController(text: project.bulletPoints.join('\n'));
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return showDialog<AiCvProject>(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: isDark ? AppColors.surfaceDark : Colors.white,
          title: Text(
            'Edit Project Entry',
            style: TextStyle(
              color: isDark ? AppColors.textMainDark : AppColors.textMainLight,
              fontWeight: FontWeight.bold,
              fontSize: 18,
            ),
          ),
          content: SingleChildScrollView(
            child: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildTextField(titleCtrl, 'Project Title', isDark),
                  const SizedBox(height: 10),
                  _buildTextField(roleCtrl, 'Role / Responsibility', isDark),
                  const SizedBox(height: 10),
                  _buildTextField(techCtrl, 'Technologies (comma-separated)', isDark),
                  const SizedBox(height: 10),
                  _buildTextField(linkCtrl, 'Link / Repository URL (optional)', isDark),
                  const SizedBox(height: 14),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'ATS Bullet Points (one per line):',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: bulletsCtrl,
                    maxLines: 5,
                    style: TextStyle(
                      color: isDark ? AppColors.textMainDark : AppColors.textMainLight,
                      fontSize: 13,
                    ),
                    decoration: InputDecoration(
                      hintText: '• Engineered module using...\n• Optimized performance by...',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                final techList = techCtrl.text
                    .split(',')
                    .map((s) => s.trim())
                    .where((s) => s.isNotEmpty)
                    .toList();

                final bulletList = bulletsCtrl.text
                    .split('\n')
                    .map((s) => s.replaceAll(RegExp(r'^[•\-\*]\s*'), '').trim())
                    .where((s) => s.isNotEmpty)
                    .toList();

                Navigator.of(context).pop(
                  project.copyWith(
                    title: titleCtrl.text.trim(),
                    role: roleCtrl.text.trim(),
                    technologies: techList,
                    link: linkCtrl.text.trim().isNotEmpty ? linkCtrl.text.trim() : null,
                    bulletPoints: bulletList,
                  ),
                );
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }

  /// Dialog to quickly add a missing skill.
  static Future<Skill?> addMissingSkill(BuildContext context) async {
    final nameCtrl = TextEditingController();
    String selectedType = 'Primary';
    String selectedLevel = 'Intermediate';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return showDialog<Skill>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              backgroundColor: isDark ? AppColors.surfaceDark : Colors.white,
              title: Text(
                'Add Technical Skill',
                style: TextStyle(
                  color: isDark ? AppColors.textMainDark : AppColors.textMainLight,
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildTextField(nameCtrl, 'Skill Name (e.g. Flutter, Python, Docker)', isDark),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: selectedType,
                    dropdownColor: isDark ? AppColors.surfaceDark : Colors.white,
                    style: TextStyle(color: isDark ? Colors.white : Colors.black),
                    decoration: InputDecoration(
                      labelText: 'Category Type',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'Primary', child: Text('Primary / Core')),
                      DropdownMenuItem(value: 'Secondary', child: Text('Secondary')),
                      DropdownMenuItem(value: 'Tool', child: Text('Tool / Framework')),
                    ],
                    onChanged: (val) => setState(() => selectedType = val ?? selectedType),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: selectedLevel,
                    dropdownColor: isDark ? AppColors.surfaceDark : Colors.white,
                    style: TextStyle(color: isDark ? Colors.white : Colors.black),
                    decoration: InputDecoration(
                      labelText: 'Proficiency Level',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'Beginner', child: Text('Beginner')),
                      DropdownMenuItem(value: 'Intermediate', child: Text('Intermediate')),
                      DropdownMenuItem(value: 'Expert', child: Text('Expert')),
                    ],
                    onChanged: (val) => setState(() => selectedLevel = val ?? selectedLevel),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () {
                    final name = nameCtrl.text.trim();
                    if (name.isNotEmpty) {
                      Navigator.of(context).pop(
                        Skill(name: name, type: selectedType, level: selectedLevel),
                      );
                    }
                  },
                  child: const Text('Add'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  static Widget _buildTextField(
    TextEditingController controller,
    String label,
    bool isDark,
  ) {
    return TextField(
      controller: controller,
      style: TextStyle(
        color: isDark ? AppColors.textMainDark : AppColors.textMainLight,
        fontSize: 14,
      ),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(
          color: isDark ? AppColors.textSubDark : AppColors.textSubLight,
          fontSize: 13,
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }
}

