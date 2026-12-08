import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_colors.dart';
import '../../candidate/controllers/candidate_controller.dart';
import '../../payment/views/subscription_prompt_dialog.dart';
import '../controllers/mentorship_controller.dart';
import 'widgets/mentorship_widgets.dart';

class CandidateMentorshipProfileScreen extends ConsumerStatefulWidget {
  const CandidateMentorshipProfileScreen({super.key});

  @override
  ConsumerState<CandidateMentorshipProfileScreen> createState() =>
      _CandidateMentorshipProfileScreenState();
}

class _CandidateMentorshipProfileScreenState
    extends ConsumerState<CandidateMentorshipProfileScreen> {
  final TextEditingController _goalsController = TextEditingController();
  bool _initialized = false;
  bool _openToMentorship = false;
  final Set<String> _selectedAreas = {};
  bool _saving = false;

  @override
  void dispose() {
    _goalsController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final candidate = ref.read(candidateControllerProvider).value;
    if (candidate == null) return;

    if (_openToMentorship && !candidate.hasMentorshipAccess) {
      await SubscriptionPromptDialog.show(
        context,
        customTitle: 'PREMIUM REQUIRED TO OPT IN',
        customMessage:
            'Upgrade to TalentBay Premium to appear in verified Mentor discovery and receive mentorship outreach.',
      );
      return;
    }

    setState(() => _saving = true);
    try {
      await ref.read(mentorshipRepositoryProvider).updateCandidateMentorshipProfile(
            openToMentorship: _openToMentorship,
            mentorshipGoals: _goalsController.text.trim(),
            guidanceAreas: _selectedAreas.toList(),
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Mentorship preferences updated.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to update mentorship profile: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppColors.backgroundDark : AppColors.backgroundLight;
    final cardColor = isDark ? AppColors.surfaceDark : AppColors.surfaceLight;
    final borderColor = isDark ? AppColors.borderDark : AppColors.borderLight;
    final textColor = isDark ? AppColors.textMainDark : AppColors.textMainLight;
    final subColor = isDark ? AppColors.textSubDark : AppColors.textSubLight;

    final candidate = ref.watch(candidateControllerProvider).value;
    if (candidate != null &&
        !candidate.hasMentorshipAccess &&
        !candidate.openToMentorship) {
      return const MentorshipLockedScreen(
        title: 'MENTORSHIP PROFILE',
        description:
            'Opting in for verified Mentor discovery requires an active TalentBay Premium subscription.',
      );
    }

    if (candidate != null && !_initialized) {
      _initialized = true;
      _openToMentorship = candidate.openToMentorship;
      _goalsController.text = candidate.mentorshipGoals ?? '';
      _selectedAreas.addAll(candidate.guidanceAreas);
    }

    final hasAccess = candidate?.hasMentorshipAccess ?? false;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        title: Text(
          'MENTORSHIP PROFILE',
          style: TextStyle(
            color: textColor,
            fontSize: 18,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.5,
            fontFamily: 'Futura',
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(color: borderColor, height: 1),
        ),
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final horizontalPad = constraints.maxWidth < 360 ? 16.0 : 20.0;
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    horizontalPad,
                    16,
                    horizontalPad,
                    24,
                  ),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: borderColor),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.lock_outline,
                            color: AppColors.primaryBrand,
                            size: 22,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Only your display name, role headline, skills, and mentorship goals are shown to subscribed mentors. Your email, phone, and resume are never shared.',
                              style: TextStyle(
                                color: subColor,
                                fontSize: 12,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Material(
                      color: cardColor,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(color: borderColor),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          activeThumbColor: AppColors.primaryBrand,
                          title: Text(
                            'Open to Mentorship',
                            style: TextStyle(
                              color: textColor,
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                          subtitle: Text(
                            hasAccess
                                ? 'Allow verified TalentBay mentors to discover your mentorship goals'
                                : 'Premium subscription required to enable mentor discovery',
                            style: TextStyle(color: subColor, fontSize: 12),
                          ),
                          value: _openToMentorship,
                          onChanged: (val) async {
                            if (val && !hasAccess) {
                              await SubscriptionPromptDialog.show(
                                context,
                                customTitle: 'PREMIUM REQUIRED FOR OPT-IN',
                                customMessage:
                                    'Upgrade to TalentBay Premium to become discoverable to verified TalentBay mentors.',
                              );
                              return;
                            }
                            setState(() => _openToMentorship = val);
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'GUIDANCE AREAS',
                      style: TextStyle(
                        color: subColor,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: kDefaultGuidanceAreas.map((area) {
                        final selected = _selectedAreas.contains(area);
                        return FilterChip(
                          label: Text(area, style: const TextStyle(fontSize: 12)),
                          selected: selected,
                          selectedColor:
                              AppColors.primaryBrand.withValues(alpha: 0.18),
                          onSelected: (v) {
                            setState(() {
                              if (v) {
                                _selectedAreas.add(area);
                              } else {
                                _selectedAreas.remove(area);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'MENTORSHIP GOALS',
                      style: TextStyle(
                        color: subColor,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _goalsController,
                      minLines: 3,
                      maxLines: 5,
                      maxLength: 600,
                      style: TextStyle(color: textColor, fontSize: 14),
                      decoration: InputDecoration(
                        hintText:
                            'Describe what you want to achieve with a mentor (e.g., target roles, interview preparation, portfolio feedback)...',
                        hintStyle: TextStyle(color: subColor, fontSize: 13),
                        filled: true,
                        fillColor: cardColor,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: borderColor),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            );
          },
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          decoration: BoxDecoration(
            color: bgColor,
            border: Border(top: BorderSide(color: borderColor)),
          ),
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _saving ? null : _save,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryBrand,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(
                _saving ? 'SAVING...' : 'SAVE PREFERENCES',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
