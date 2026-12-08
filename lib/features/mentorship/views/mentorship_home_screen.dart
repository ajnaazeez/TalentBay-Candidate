import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../candidate/controllers/candidate_controller.dart';
import '../controllers/mentorship_controller.dart';
import '../models/mentorship_models.dart';
import 'widgets/mentorship_widgets.dart';

class MentorshipHomeScreen extends ConsumerStatefulWidget {
  final bool isEmbeddedTab;

  const MentorshipHomeScreen({
    super.key,
    this.isEmbeddedTab = false,
  });

  @override
  ConsumerState<MentorshipHomeScreen> createState() =>
      _MentorshipHomeScreenState();
}

class _MentorshipHomeScreenState extends ConsumerState<MentorshipHomeScreen> {
  bool _togglingOptIn = false;
  bool? _optimisticOpenToMentorship;

  Future<void> _handleOptInToggle({
    required bool nextValue,
    required bool hasAccess,
    required String existingGoals,
    required List<String> existingAreas,
  }) async {
    if (_togglingOptIn) return;

    if (nextValue && !hasAccess) {
      openMentorshipUpgradeDialog(context);
      return;
    }

    setState(() {
      _togglingOptIn = true;
      _optimisticOpenToMentorship = nextValue;
    });

    try {
      await ref
          .read(mentorshipRepositoryProvider)
          .updateCandidateMentorshipProfile(
            openToMentorship: nextValue,
            mentorshipGoals: existingGoals,
            guidanceAreas: existingAreas,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            nextValue
                ? 'Your profile is now visible to verified TalentBay mentors.'
                : 'Your mentorship profile is now hidden from mentor discovery.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _optimisticOpenToMentorship = !nextValue;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update mentorship visibility: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _togglingOptIn = false);
      }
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
    final hasAccess = candidate?.hasMentorshipAccess ?? false;
    final serverOpen = candidate?.openToMentorship ?? false;
    final openToMentorship = _optimisticOpenToMentorship ?? serverOpen;

    // Clear optimistic override once Firestore stream converges to the same value
    if (!_togglingOptIn &&
        _optimisticOpenToMentorship != null &&
        serverOpen == _optimisticOpenToMentorship) {
      _optimisticOpenToMentorship = null;
    }

    final mentorsAsync = hasAccess ? ref.watch(availableMentorsProvider) : null;
    final requests = hasAccess
        ? (ref.watch(candidateMentorshipRequestsProvider).value ??
            const <MentorshipRequestModel>[])
        : const <MentorshipRequestModel>[];
    final chats = hasAccess
        ? (ref.watch(candidateMentorChatsProvider).value ??
            const <MentorChatThreadModel>[])
        : const <MentorChatThreadModel>[];

    final pendingCount = requests.where((r) => r.isPending).length;
    final unreadChats =
        chats.fold<int>(0, (sum, c) => sum + c.unreadCountCandidate);

    return Scaffold(
      backgroundColor: bgColor,
      appBar: widget.isEmbeddedTab
          ? null
          : AppBar(
              backgroundColor: bgColor,
              elevation: 0,
              scrolledUnderElevation: 0,
              title: Text(
                'MENTORSHIP',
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
        top: widget.isEmbeddedTab,
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final horizontalPad = constraints.maxWidth < 360 ? 14.0 : 20.0;
            final isWide = constraints.maxWidth >= 600;

            Future<void> handleRefresh() async {
              if (hasAccess) {
                ref.invalidate(availableMentorsProvider);
              }
            }

            final bodyContent = RefreshIndicator(
              onRefresh: handleRefresh,
              child: ListView(
                padding:
                    EdgeInsets.fromLTRB(horizontalPad, 16, horizontalPad, 28),
                children: [
                  if (widget.isEmbeddedTab) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'MENTORSHIP',
                            style: TextStyle(
                              color: textColor,
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.5,
                              fontFamily: 'Futura',
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color:
                                AppColors.primaryBrand.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color:
                                  AppColors.primaryBrand.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Text(
                            hasAccess ? 'PREMIUM ACTIVE' : 'PREMIUM FEATURE',
                            style: const TextStyle(
                              color: AppColors.primaryBrand,
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                  ],

                  // 1. Hero Introduction & Status Card
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: AppColors.primaryBrand.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(11),
                              decoration: BoxDecoration(
                                color: AppColors.primaryBrand
                                    .withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(
                                Icons.school_outlined,
                                color: AppColors.primaryBrand,
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '1-on-1 Career Mentorship',
                                    style: TextStyle(
                                      color: textColor,
                                      fontSize: 17,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Direct, structured guidance from experienced industry mentors tailored to your skills, interviews, and career goals.',
                                    style: TextStyle(
                                      color: subColor,
                                      fontSize: 12.5,
                                      height: 1.45,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        if (hasAccess)
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color:
                                  AppColors.statusAccept.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: AppColors.statusAccept
                                    .withValues(alpha: 0.35),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.verified_outlined,
                                  size: 18,
                                  color: AppColors.statusAccept,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'Premium Active • Full access to mentor discovery, requests, opt-in visibility, and 1-on-1 mentor chat.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: textColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                        else ...[
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: AppColors.warning.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: AppColors.warning.withValues(alpha: 0.4),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Row(
                                  children: [
                                    Icon(
                                      Icons.lock_outline_rounded,
                                      size: 18,
                                      color: AppColors.warning,
                                    ),
                                    SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Premium Feature – Upgrade to Unlock',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.warning,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Preview how TalentBay Mentorship works below. Upgrade to Premium to activate mentor discovery visibility, browse mentors, and chat 1-on-1.',
                                  style: TextStyle(
                                    color: textColor,
                                    fontSize: 12,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: () =>
                                  openMentorshipUpgradeDialog(context),
                              icon: const Icon(Icons.workspace_premium, size: 18),
                              label: const Text(
                                'UPGRADE TO PREMIUM',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.8,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primaryBrand,
                                foregroundColor: Colors.white,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  // 2. PROMINENT OPT-IN CARD: Become Visible to Mentors
                  // Placed immediately after the page introduction/status section
                  _BecomeVisibleToMentorsCard(
                    hasAccess: hasAccess,
                    isVisible: openToMentorship,
                    isBusy: _togglingOptIn,
                    guidanceCount: candidate?.guidanceAreas.length ?? 0,
                    hasGoals: (candidate?.mentorshipGoals ?? '').trim().isNotEmpty,
                    cardColor: cardColor,
                    textColor: textColor,
                    subColor: subColor,
                    onToggleChanged: (val) => _handleOptInToggle(
                      nextValue: val,
                      hasAccess: hasAccess,
                      existingGoals: candidate?.mentorshipGoals ?? '',
                      existingAreas: candidate?.guidanceAreas ?? const [],
                    ),
                    onEditPreferences: () {
                      if (!hasAccess) {
                        openMentorshipUpgradeDialog(context);
                        return;
                      }
                      context.push('/mentorship/profile');
                    },
                  ),

                  const SizedBox(height: 18),

                  // 3. Premium Workspace Dashboard OR Non-Premium Locked Previews
                  if (hasAccess) ...[
                    Row(
                      children: [
                        Expanded(
                          child: _StatTile(
                            label: 'MENTORS',
                            value: mentorsAsync!.when(
                              data: (list) => '${list.length}',
                              loading: () => '...',
                              error: (_, _) => '--',
                            ),
                            accentColor: AppColors.primaryBrand,
                            cardColor: cardColor,
                            borderColor: borderColor,
                            textColor: textColor,
                            subColor: subColor,
                            onTap: () => context.push('/mentorship/discover'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _StatTile(
                            label: 'REQUESTS',
                            value: '${requests.length}',
                            subLabel:
                                pendingCount > 0 ? '$pendingCount pending' : null,
                            accentColor: pendingCount > 0
                                ? AppColors.warning
                                : AppColors.primaryBrand,
                            cardColor: cardColor,
                            borderColor: borderColor,
                            textColor: textColor,
                            subColor: subColor,
                            onTap: () => context.push('/mentorship/requests'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _StatTile(
                            label: 'CHATS',
                            value: '${chats.length}',
                            subLabel:
                                unreadChats > 0 ? '$unreadChats unread' : null,
                            accentColor: unreadChats > 0
                                ? AppColors.statusAccept
                                : AppColors.primaryBrand,
                            cardColor: cardColor,
                            borderColor: borderColor,
                            textColor: textColor,
                            subColor: subColor,
                            onTap: () => context.push('/mentorship/chats'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: () => context.push('/mentorship/discover'),
                        icon: const Icon(Icons.search, size: 18),
                        label: const Text(
                          'FIND MENTORS',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryBrand,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    _SectionHeader(
                      title: 'YOUR MENTORSHIP WORKSPACE',
                      subColor: subColor,
                    ),
                    const SizedBox(height: 10),
                    _MenuActionTile(
                      icon: Icons.person_search_outlined,
                      title: 'Discover Registered Mentors',
                      subtitle: 'Filter by expertise, experience, and language',
                      trailingBadge: mentorsAsync.when(
                        data: (l) => '${l.length} LIVE',
                        loading: () => null,
                        error: (_, _) => null,
                      ),
                      trailingBadgeColor: AppColors.primaryBrand,
                      cardColor: cardColor,
                      borderColor: borderColor,
                      textColor: textColor,
                      subColor: subColor,
                      onTap: () => context.push('/mentorship/discover'),
                    ),
                    const SizedBox(height: 10),
                    _MenuActionTile(
                      icon: Icons.mark_email_read_outlined,
                      title: 'Mentorship Requests',
                      subtitle: 'Track sent requests & respond to mentor invites',
                      trailingBadge: pendingCount > 0 ? '$pendingCount PENDING' : null,
                      trailingBadgeColor: AppColors.warning,
                      cardColor: cardColor,
                      borderColor: borderColor,
                      textColor: textColor,
                      subColor: subColor,
                      onTap: () => context.push('/mentorship/requests'),
                    ),
                    const SizedBox(height: 10),
                    _MenuActionTile(
                      icon: Icons.forum_outlined,
                      title: 'Mentor Conversations',
                      subtitle: 'Real-time 1-on-1 chat with accepted mentors',
                      trailingBadge: unreadChats > 0 ? '$unreadChats NEW' : null,
                      trailingBadgeColor: AppColors.statusAccept,
                      cardColor: cardColor,
                      borderColor: borderColor,
                      textColor: textColor,
                      subColor: subColor,
                      onTap: () => context.push('/mentorship/chats'),
                    ),
                    const SizedBox(height: 10),
                    _MenuActionTile(
                      icon: Icons.tune_outlined,
                      title: 'My Mentorship Profile',
                      subtitle: openToMentorship
                          ? 'Visible to mentors • Update goals & guidance areas'
                          : 'Hidden • Set goals & opt in when ready',
                      trailingBadge: openToMentorship ? 'VISIBLE' : 'HIDDEN',
                      trailingBadgeColor: openToMentorship
                          ? AppColors.statusAccept
                          : subColor,
                      cardColor: cardColor,
                      borderColor: borderColor,
                      textColor: textColor,
                      subColor: subColor,
                      onTap: () => context.push('/mentorship/profile'),
                    ),
                    if (requests.isNotEmpty) ...[
                      const SizedBox(height: 22),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text(
                              'RECENT REQUEST ACTIVITY',
                              style: TextStyle(
                                color: subColor,
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.2,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () =>
                                context.push('/mentorship/requests'),
                            child: const Text('VIEW ALL'),
                          ),
                        ],
                      ),
                      ...requests.take(2).map(
                            (req) => InkWell(
                              onTap: () {
                                if (req.isAccepted) {
                                  context.push('/mentorship/chat/${req.chatId}');
                                } else {
                                  context.push('/mentorship/requests');
                                }
                              },
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                margin: const EdgeInsets.only(bottom: 10),
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: cardColor,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: borderColor),
                                ),
                                child: Row(
                                  children: [
                                    LiveMentorAvatarBadge(
                                      mentorId: req.mentorId,
                                      fullName: req.mentorName.isNotEmpty
                                          ? req.mentorName
                                          : 'Mentor',
                                      size: 40,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            req.mentorName.isNotEmpty
                                                ? req.mentorName
                                                : 'Mentor #${req.mentorId.substring(0, req.mentorId.length.clamp(0, 8))}',
                                            style: TextStyle(
                                              color: textColor,
                                              fontWeight: FontWeight.w700,
                                              fontSize: 14,
                                            ),
                                          ),
                                          if (req.mentorHeadline.isNotEmpty)
                                            Text(
                                              req.mentorHeadline,
                                              style: TextStyle(
                                                color: subColor,
                                                fontSize: 12,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    MentorshipStatusChip(status: req.status),
                                  ],
                                ),
                              ),
                            ),
                          ),
                    ],
                  ] else ...[
                    _SectionHeader(
                      title: 'MENTORSHIP TOOLS (PREMIUM)',
                      subColor: subColor,
                    ),
                    const SizedBox(height: 8),
                    _MenuActionTile(
                      icon: Icons.person_search_outlined,
                      title: 'Discover Registered Mentors',
                      subtitle:
                          'Search mentors by skills, experience, and language',
                      trailingBadge: 'LOCKED',
                      trailingBadgeColor: AppColors.warning,
                      leadingLock: true,
                      cardColor: cardColor,
                      borderColor: borderColor,
                      textColor: textColor,
                      subColor: subColor,
                      onTap: () => openMentorshipUpgradeDialog(context),
                    ),
                    const SizedBox(height: 10),
                    _MenuActionTile(
                      icon: Icons.mark_email_read_outlined,
                      title: 'Mentorship Requests & Invites',
                      subtitle: 'Send requests and respond to mentor outreach',
                      trailingBadge: 'LOCKED',
                      trailingBadgeColor: AppColors.warning,
                      leadingLock: true,
                      cardColor: cardColor,
                      borderColor: borderColor,
                      textColor: textColor,
                      subColor: subColor,
                      onTap: () => openMentorshipUpgradeDialog(context),
                    ),
                    const SizedBox(height: 10),
                    _MenuActionTile(
                      icon: Icons.forum_outlined,
                      title: '1-on-1 Mentor Chat',
                      subtitle: 'Collaborate directly once accepted',
                      trailingBadge: 'LOCKED',
                      trailingBadgeColor: AppColors.warning,
                      leadingLock: true,
                      cardColor: cardColor,
                      borderColor: borderColor,
                      textColor: textColor,
                      subColor: subColor,
                      onTap: () => openMentorshipUpgradeDialog(context),
                    ),
                    const SizedBox(height: 20),
                    _SectionHeader(
                      title: 'SAMPLE MENTOR PROFILES (PREVIEW)',
                      subColor: subColor,
                    ),
                    const SizedBox(height: 8),
                    _IllustrativeMentorPreviewCard(
                      initials: 'SE',
                      roleTitle: 'Senior Engineering Mentor',
                      domain:
                          'System Design • Backend Architecture • 10+ yrs exp',
                      focusSummary:
                          'Helps candidates prepare for technical interviews, architecture rounds, and portfolio reviews.',
                      cardColor: cardColor,
                      borderColor: borderColor,
                      textColor: textColor,
                      subColor: subColor,
                      onUnlockTap: () => openMentorshipUpgradeDialog(context),
                    ),
                    const SizedBox(height: 10),
                    _IllustrativeMentorPreviewCard(
                      initials: 'PL',
                      roleTitle: 'Product & Career Mentor',
                      domain:
                          'Career Transition • Interview Prep • 8+ yrs exp',
                      focusSummary:
                          'Guides candidates on role positioning, practical project feedback, and career roadmaps.',
                      cardColor: cardColor,
                      borderColor: borderColor,
                      textColor: textColor,
                      subColor: subColor,
                      onUnlockTap: () => openMentorshipUpgradeDialog(context),
                    ),
                  ],

                  const SizedBox(height: 24),

                  // 4. How Mentorship Works
                  _SectionHeader(
                    title: 'HOW MENTORSHIP WORKS',
                    subColor: subColor,
                  ),
                  const SizedBox(height: 10),
                  _ProcessStepCard(
                    stepNumber: '1',
                    title: 'Become Visible & Set Your Goals',
                    description:
                        'Turn on "Become Visible to Mentors" and select your guidance areas so verified mentors understand what support you need.',
                    cardColor: cardColor,
                    borderColor: borderColor,
                    textColor: textColor,
                    subColor: subColor,
                  ),
                  const SizedBox(height: 10),
                  _ProcessStepCard(
                    stepNumber: '2',
                    title: 'Send or Accept Requests',
                    description:
                        'Request guidance from available verified mentors or accept direct outreach invites from subscribed mentors.',
                    cardColor: cardColor,
                    borderColor: borderColor,
                    textColor: textColor,
                    subColor: subColor,
                  ),
                  const SizedBox(height: 10),
                  _ProcessStepCard(
                    stepNumber: '3',
                    title: 'Collaborate in Private 1-on-1 Chat',
                    description:
                        'Once accepted, a dedicated mentor chat unlocks while keeping your email, phone, and resume strictly private.',
                    cardColor: cardColor,
                    borderColor: borderColor,
                    textColor: textColor,
                    subColor: subColor,
                  ),

                  const SizedBox(height: 24),

                  // 5. Benefits of Mentorship
                  _SectionHeader(
                    title: 'BENEFITS OF 1-ON-1 MENTORSHIP',
                    subColor: subColor,
                  ),
                  const SizedBox(height: 10),
                  _BenefitsGrid(
                    isWide: isWide,
                    cardColor: cardColor,
                    borderColor: borderColor,
                    textColor: textColor,
                    subColor: subColor,
                  ),
                ],
              ),
            );

            if (constraints.maxWidth > 720) {
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: bodyContent,
                ),
              );
            }
            return bodyContent;
          },
        ),
      ),
    );
  }
}

class _BecomeVisibleToMentorsCard extends StatelessWidget {
  final bool hasAccess;
  final bool isVisible;
  final bool isBusy;
  final int guidanceCount;
  final bool hasGoals;
  final Color cardColor;
  final Color textColor;
  final Color subColor;
  final ValueChanged<bool> onToggleChanged;
  final VoidCallback onEditPreferences;

  const _BecomeVisibleToMentorsCard({
    required this.hasAccess,
    required this.isVisible,
    required this.isBusy,
    required this.guidanceCount,
    required this.hasGoals,
    required this.cardColor,
    required this.textColor,
    required this.subColor,
    required this.onToggleChanged,
    required this.onEditPreferences,
  });

  @override
  Widget build(BuildContext context) {
    final activeBorderColor = !hasAccess
        ? AppColors.primaryBrand.withValues(alpha: 0.45)
        : (isVisible ? AppColors.statusAccept : AppColors.primaryBrand);

    return Material(
      color: cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: activeBorderColor, width: 1.4),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header + Toggle Row
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: (isVisible && hasAccess
                            ? AppColors.statusAccept
                            : AppColors.primaryBrand)
                        .withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    isVisible && hasAccess
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    color: isVisible && hasAccess
                        ? AppColors.statusAccept
                        : AppColors.primaryBrand,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Become Visible to Mentors',
                            style: TextStyle(
                              color: textColor,
                              fontSize: 15.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          if (!hasAccess)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color:
                                    AppColors.warning.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Text(
                                'PREMIUM ONLY',
                                style: TextStyle(
                                  color: AppColors.warning,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'My Mentorship Profile • Opt In',
                        style: TextStyle(
                          color: AppColors.primaryBrand,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (isBusy)
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: AppColors.primaryBrand,
                    ),
                  )
                else
                  Switch.adaptive(
                    value: hasAccess && isVisible,
                    activeTrackColor:
                        AppColors.statusAccept.withValues(alpha: 0.5),
                    activeThumbColor: AppColors.statusAccept,
                    onChanged: onToggleChanged,
                  ),
              ],
            ),

            const SizedBox(height: 12),

            Text(
              'Enable this option to let subscribed mentors discover your mentorship profile and send you mentorship requests.',
              style: TextStyle(
                color: textColor,
                fontSize: 13,
                height: 1.4,
              ),
            ),

            const SizedBox(height: 12),

            // Status Indicator Callout
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: (hasAccess && isVisible
                        ? AppColors.statusAccept
                        : AppColors.warning)
                    .withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: (hasAccess && isVisible
                          ? AppColors.statusAccept
                          : AppColors.warning)
                      .withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    hasAccess && isVisible
                        ? Icons.check_circle_outline
                        : Icons.info_outline,
                    size: 17,
                    color: hasAccess && isVisible
                        ? AppColors.statusAccept
                        : AppColors.warning,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      !hasAccess
                          ? 'Upgrade to Premium to make your profile discoverable to verified TalentBay mentors.'
                          : isVisible
                              ? 'Your Profile is Visible to Mentors • Verified mentors can discover your goals and invite you.'
                              : 'Currently Hidden • Mentors cannot discover your profile until you turn this ON.',
                      style: TextStyle(
                        color: textColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 10),

            // Privacy Note
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lock_outline, size: 14, color: subColor),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Privacy protected: Personal contact details (email, phone, and resume) are never publicly exposed.',
                    style: TextStyle(
                      color: subColor,
                      fontSize: 11.5,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            // Customize Goals & Guidance CTA
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: onEditPreferences,
                icon: Icon(
                  hasAccess ? Icons.tune_outlined : Icons.lock_outline,
                  size: 16,
                ),
                label: Text(
                  !hasAccess
                      ? 'UPGRADE TO ENABLE OPT-IN'
                      : (hasGoals || guidanceCount > 0)
                          ? 'EDIT GOALS & GUIDANCE AREAS ($guidanceCount SELECTED)'
                          : 'SET GOALS & GUIDANCE AREAS',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primaryBrand,
                  side: BorderSide(
                    color: AppColors.primaryBrand.withValues(alpha: 0.55),
                  ),
                  padding: const EdgeInsets.symmetric(
                    vertical: 11,
                    horizontal: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final Color subColor;

  const _SectionHeader({required this.title, required this.subColor});

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: TextStyle(
        color: subColor,
        fontSize: 11,
        fontWeight: FontWeight.w900,
        letterSpacing: 1.2,
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final String value;
  final String? subLabel;
  final Color accentColor;
  final Color cardColor;
  final Color borderColor;
  final Color textColor;
  final Color subColor;
  final VoidCallback onTap;

  const _StatTile({
    required this.label,
    required this.value,
    this.subLabel,
    required this.accentColor,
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
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: TextStyle(
                  color: textColor,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: TextStyle(
                  color: subColor,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
                maxLines: 1,
              ),
            ),
            if (subLabel != null) ...[
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  subLabel!,
                  style: TextStyle(
                    color: accentColor,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                  maxLines: 1,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MenuActionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? trailingBadge;
  final Color? trailingBadgeColor;
  final bool leadingLock;
  final Color cardColor;
  final Color borderColor;
  final Color textColor;
  final Color subColor;
  final VoidCallback onTap;

  const _MenuActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailingBadge,
    this.trailingBadgeColor,
    this.leadingLock = false,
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
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: (leadingLock ? AppColors.warning : AppColors.primaryBrand)
                    .withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                leadingLock ? Icons.lock_outline : icon,
                color: leadingLock ? AppColors.warning : AppColors.primaryBrand,
                size: 22,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: textColor,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(color: subColor, fontSize: 12),
                  ),
                ],
              ),
            ),
            if (trailingBadge != null) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: (trailingBadgeColor ?? AppColors.primaryBrand)
                      .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  trailingBadge!,
                  style: TextStyle(
                    color: trailingBadgeColor ?? AppColors.primaryBrand,
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, color: subColor),
          ],
        ),
      ),
    );
  }
}

class _IllustrativeMentorPreviewCard extends StatelessWidget {
  final String initials;
  final String roleTitle;
  final String domain;
  final String focusSummary;
  final Color cardColor;
  final Color borderColor;
  final Color textColor;
  final Color subColor;
  final VoidCallback onUnlockTap;

  const _IllustrativeMentorPreviewCard({
    required this.initials,
    required this.roleTitle,
    required this.domain,
    required this.focusSummary,
    required this.cardColor,
    required this.borderColor,
    required this.textColor,
    required this.subColor,
    required this.onUnlockTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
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
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.primaryBrand.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  initials,
                  style: const TextStyle(
                    color: AppColors.primaryBrand,
                    fontWeight: FontWeight.w900,
                    fontSize: 15,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      roleTitle,
                      style: TextStyle(
                        color: textColor,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      domain,
                      style: const TextStyle(
                        color: AppColors.primaryBrand,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            focusSummary,
            style: TextStyle(color: subColor, fontSize: 12.5, height: 1.4),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              onPressed: onUnlockTap,
              icon: const Icon(Icons.lock_outline, size: 15),
              label: const Text(
                'UNLOCK TO CONNECT',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primaryBrand,
                side: BorderSide(
                  color: AppColors.primaryBrand.withValues(alpha: 0.45),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProcessStepCard extends StatelessWidget {
  final String stepNumber;
  final String title;
  final String description;
  final Color cardColor;
  final Color borderColor;
  final Color textColor;
  final Color subColor;

  const _ProcessStepCard({
    required this.stepNumber,
    required this.title,
    required this.description,
    required this.cardColor,
    required this.borderColor,
    required this.textColor,
    required this.subColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: const BoxDecoration(
              color: AppColors.primaryBrand,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              stepNumber,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  description,
                  style: TextStyle(
                    color: subColor,
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BenefitsGrid extends StatelessWidget {
  final bool isWide;
  final Color cardColor;
  final Color borderColor;
  final Color textColor;
  final Color subColor;

  const _BenefitsGrid({
    required this.isWide,
    required this.cardColor,
    required this.borderColor,
    required this.textColor,
    required this.subColor,
  });

  static const _benefits = [
    (
      Icons.engineering_outlined,
      'Guidance from Industry Professionals',
      'Learn directly from experienced engineers, architects, and hiring leaders.',
    ),
    (
      Icons.code_outlined,
      'Improve Technical & Practical Skills',
      'Turn theoretical knowledge into real-world architecture and delivery.',
    ),
    (
      Icons.record_voice_over_outlined,
      'Career Direction & Interview Prep',
      'Prepare for technical interviews, portfolio reviews, and role transitions.',
    ),
    (
      Icons.route_outlined,
      'Personalized Learning Direction',
      'Focus on the highest-impact skills and projects for your target roles.',
    ),
    (
      Icons.hub_outlined,
      'Goal-Aligned Mentor Matching',
      'Connect with mentors based on domain expertise, experience, and language.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    if (!isWide) {
      return Column(
        children: [
          for (var i = 0; i < _benefits.length; i++) ...[
            _benefitTile(_benefits[i]),
            if (i != _benefits.length - 1) const SizedBox(height: 10),
          ],
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final itemWidth = (constraints.maxWidth - 12) / 2;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: _benefits
              .map(
                (b) => SizedBox(
                  width: itemWidth,
                  child: _benefitTile(b),
                ),
              )
              .toList(),
        );
      },
    );
  }

  Widget _benefitTile((IconData, String, String) item) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(item.$1, color: AppColors.primaryBrand, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.$2,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  item.$3,
                  style: TextStyle(
                    color: subColor,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
