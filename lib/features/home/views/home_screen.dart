import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../ai_assistant/views/ai_assistant_screen.dart';
import 'tabs/home_tab.dart';
import 'tabs/activity_tab.dart';
import 'tabs/explore_tab.dart';
import '../../candidate/views/profile_screen.dart';
import '../../mentorship/views/mentorship_home_screen.dart';
import '../../settings/views/settings_screen.dart';
import '../../../core/widgets/ad_banner_widget.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  static const List<HomeNavItem> defaultNavItems = [
    HomeNavItem(icon: Icons.home_outlined, activeIcon: Icons.home, label: 'Home'),
    HomeNavItem(
      icon: Icons.rocket_launch_outlined,
      activeIcon: Icons.rocket_launch,
      label: 'Activity',
    ),
    HomeNavItem(
      icon: Icons.assessment_outlined,
      activeIcon: Icons.assessment,
      label: 'Explore',
    ),
    HomeNavItem(
      icon: Icons.school_outlined,
      activeIcon: Icons.school,
      label: 'Mentorship',
    ),
    HomeNavItem(
      icon: Icons.person_outline,
      activeIcon: Icons.person,
      label: 'Profile',
    ),
    HomeNavItem(
      icon: Icons.settings_outlined,
      activeIcon: Icons.settings,
      label: 'More',
    ),
  ];

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentIndex = 0;

  final List<Widget> _tabs = [
    const HomeTab(),
    const ActivityTab(),
    const ExploreTab(),
    const MentorshipHomeScreen(isEmbeddedTab: true),
    const ProfileScreen(),
    const SettingsScreen(),
  ];

  @override
  void initState() {
    super.initState();
    debugPrint('[HOME_TRACE] HomeScreen initState executed');
  }

  void _onItemTapped(int index) {
    if (_currentIndex != index) {
      setState(() {
        _currentIndex = index;
      });
    }
  }

  Future<void> _openAiAssistant() async {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      final result = await router.push<Object?>('/ai-assistant');
      if (result == 'open_activity' && mounted) {
        _onItemTapped(1);
      }
      return;
    }
    final result = await Navigator.of(context).push<Object?>(
      MaterialPageRoute(
        builder: (_) => AiAssistantScreen(
          onOpenActivityTab: () {
            if (mounted) _onItemTapped(1);
          },
        ),
      ),
    );
    if (result == 'open_activity' && mounted) {
      _onItemTapped(1);
    }
  }

  @override
  Widget build(BuildContext context) {
    debugPrint('[HOME_TRACE] HomeScreen build called (currentIndex: $_currentIndex)');

    return Scaffold(
      body: IndexedStack(index: _currentIndex, children: _tabs),
      extendBody: false,
      floatingActionButton: FloatingActionButton.small(
        heroTag: 'talentbay_ai_assistant_fab',
        tooltip: 'Tara',
        backgroundColor: AppColors.primaryBrand,
        foregroundColor: Colors.white,
        elevation: 4,
        onPressed: _openAiAssistant,
        child: const Icon(Icons.auto_awesome, size: 20),
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const AdBannerWidget(),
          HomeBottomNavBar(
            items: HomeScreen.defaultNavItems,
            currentIndex: _currentIndex,
            onItemTapped: _onItemTapped,
          ),
        ],
      ),
    );
  }
}

class HomeBottomNavBar extends StatelessWidget {
  final List<HomeNavItem> items;
  final int currentIndex;
  final ValueChanged<int> onItemTapped;

  const HomeBottomNavBar({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onItemTapped,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final navBarColor = isDark ? Colors.black : Colors.white;
    final borderColor = isDark ? Colors.grey[800]! : Colors.grey.shade300;
    final activeColor = isDark ? Colors.white : Colors.black;
    final inactiveColor = isDark ? Colors.grey[600] : Colors.grey.shade500;

    return Container(
      decoration: BoxDecoration(
        color: navBarColor,
        border: Border(top: BorderSide(color: borderColor, width: 1)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: List.generate(items.length, (index) {
              final item = items[index];
              final isSelected = currentIndex == index;
              return Expanded(
                child: GestureDetector(
                  onTap: () => onItemTapped(index),
                  behavior: HitTestBehavior.opaque,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isSelected ? item.activeIcon : item.icon,
                          color: isSelected ? activeColor : inactiveColor,
                          size: 22,
                        ),
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            item.label.toUpperCase(),
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight:
                                  isSelected ? FontWeight.w800 : FontWeight.w600,
                              letterSpacing: 0.25,
                              color: isSelected ? activeColor : inactiveColor,
                            ),
                            maxLines: 1,
                            softWrap: false,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}

class HomeNavItem {
  final IconData icon;
  final IconData activeIcon;
  final String label;

  const HomeNavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });
}
