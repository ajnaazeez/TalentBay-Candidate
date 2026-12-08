import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../candidate/controllers/candidate_controller.dart';
import '../controllers/mentorship_controller.dart';
import '../models/mentorship_models.dart';
import 'widgets/mentorship_widgets.dart';

class FindMentorsScreen extends ConsumerStatefulWidget {
  const FindMentorsScreen({super.key});

  @override
  ConsumerState<FindMentorsScreen> createState() => _FindMentorsScreenState();
}

class _FindMentorsScreenState extends ConsumerState<FindMentorsScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String? _selectedExpertise;
  int _minExperience = 0;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _selectedExpertise = null;
      _minExperience = 0;
    });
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
    if (candidate != null && !candidate.hasMentorshipAccess) {
      return const MentorshipLockedScreen(
        title: 'FIND MENTORS',
        description:
            'Discovering and connecting with verified TalentBay industry mentors requires an active TalentBay Premium subscription.',
      );
    }

    final mentorsAsync = ref.watch(availableMentorsProvider);
    final requests =
        ref.watch(candidateMentorshipRequestsProvider).value ?? const <MentorshipRequestModel>[];
    final requestByMentorId = <String, MentorshipRequestModel>{
      for (final req in requests) req.mentorId: req,
    };

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        title: Text(
          'FIND MENTORS',
          style: TextStyle(
            color: textColor,
            fontSize: 18,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.5,
            fontFamily: 'Futura',
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh mentors',
            icon: Icon(Icons.refresh, color: textColor),
            onPressed: () {
              ref.invalidate(availableMentorsProvider);
            },
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(color: borderColor, height: 1),
        ),
      ),
      body: mentorsAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.primaryBrand),
        ),
        error: (err, _) => MentorshipErrorState(
          message: 'Unable to load available mentors. Please check your connection and try again.',
          onRetry: () => ref.invalidate(availableMentorsProvider),
        ),
        data: (mentors) {
          final expertiseOptions = <String>{
            for (final m in mentors) ...m.expertiseAreas,
          }.toList()
            ..sort();

          final filtered = filterAvailableMentors(
            mentors,
            query: _searchQuery,
            expertiseFilter: _selectedExpertise,
            minExperienceYears: _minExperience,
          );

          return Column(
            children: [
              // Search & Filter controls
              Container(
                color: bgColor,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Column(
                  children: [
                    TextField(
                      controller: _searchController,
                      onChanged: (val) => setState(() => _searchQuery = val),
                      style: TextStyle(color: textColor, fontSize: 14),
                      decoration: InputDecoration(
                        hintText: 'Search mentors by name, role, company, or skill...',
                        hintStyle: TextStyle(color: subColor, fontSize: 13),
                        prefixIcon: Icon(Icons.search, color: subColor),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                icon: Icon(Icons.close, color: subColor),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _searchQuery = '');
                                },
                              )
                            : null,
                        filled: true,
                        fillColor: cardColor,
                        contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: borderColor),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: borderColor),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final years in [0, 3, 5, 10])
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: Text(
                                  years == 0 ? 'All Exp' : '$years+ yrs',
                                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                                ),
                                selected: _minExperience == years,
                                selectedColor: AppColors.primaryBrand.withValues(alpha: 0.18),
                                onSelected: (_) => setState(() => _minExperience = years),
                              ),
                            ),
                          for (final exp in expertiseOptions.take(8))
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: FilterChip(
                                label: Text(
                                  exp,
                                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                                ),
                                selected: _selectedExpertise == exp,
                                selectedColor: AppColors.primaryBrand.withValues(alpha: 0.18),
                                onSelected: (selected) => setState(() {
                                  _selectedExpertise = selected ? exp : null;
                                }),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? MentorshipEmptyState(
                        icon: Icons.person_search_outlined,
                        title: mentors.isEmpty
                            ? 'No Mentors Available Right Now'
                            : 'No Matching Mentors',
                        subtitle: mentors.isEmpty
                            ? 'Registered mentors who are actively accepting requests will appear here.'
                            : 'Try broadening your search keywords or clearing filters.',
                        actionLabel: mentors.isNotEmpty ? 'CLEAR FILTERS' : null,
                        onAction: mentors.isNotEmpty ? _clearFilters : null,
                      )
                    : RefreshIndicator(
                        onRefresh: () async {
                          ref.invalidate(availableMentorsProvider);
                        },
                        child: ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                          itemCount: filtered.length,
                          itemBuilder: (context, index) {
                            final mentor = filtered[index];
                            final existingReq = requestByMentorId[mentor.uid];
                            return _MentorCard(
                              mentor: mentor,
                              existingRequest: existingReq,
                              cardColor: cardColor,
                              borderColor: borderColor,
                              textColor: textColor,
                              subColor: subColor,
                              onTap: () => context.push(
                                '/mentorship/mentor/${mentor.uid}',
                                extra: mentor,
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _MentorCard extends StatelessWidget {
  final MentorPublicProfile mentor;
  final MentorshipRequestModel? existingRequest;
  final Color cardColor;
  final Color borderColor;
  final Color textColor;
  final Color subColor;
  final VoidCallback onTap;

  const _MentorCard({
    required this.mentor,
    required this.existingRequest,
    required this.cardColor,
    required this.borderColor,
    required this.textColor,
    required this.subColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MentorAvatarBadge(
                  fullName: mentor.fullName,
                  avatarUrl: mentor.avatarUrl,
                  size: 52,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        mentor.fullName,
                        style: TextStyle(
                          color: textColor,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (mentor.headline.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          mentor.headline,
                          style: TextStyle(color: subColor, fontSize: 13),
                        ),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        '${mentor.experienceYears} yrs experience • ${mentor.languages.isNotEmpty ? mentor.languages.join(", ") : "English"}',
                        style: TextStyle(
                          color: AppColors.primaryBrand,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                if (existingRequest != null &&
                    (existingRequest!.isPending || existingRequest!.isAccepted))
                  MentorshipStatusChip(status: existingRequest!.status),
              ],
            ),
            if (mentor.bio.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                mentor.bio,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: subColor, fontSize: 12.5, height: 1.4),
              ),
            ],
            if (mentor.expertiseAreas.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: mentor.expertiseAreas
                    .take(4)
                    .map(
                      (area) => Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppColors.primaryBrand.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          area,
                          style: const TextStyle(
                            color: AppColors.primaryBrand,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
