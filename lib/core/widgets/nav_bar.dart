import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../theme/app_colors.dart';
import '../constants/app_strings.dart';

/// Custom bottom navigation bar with glow indicator on active tab.
class MemoraNavBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;

  const MemoraNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  static final _items = [
    _NavItem(icon: Iconsax.home_2, activeIcon: Iconsax.home_2, label: AppStrings.navHome),
    _NavItem(icon: Iconsax.message, activeIcon: Iconsax.message, label: AppStrings.navChat),
    _NavItem(icon: Iconsax.cpu_charge, activeIcon: Iconsax.cpu_charge, label: AppStrings.navMemories),
    _NavItem(icon: Iconsax.clock, activeIcon: Iconsax.clock, label: AppStrings.navReminders),
    _NavItem(icon: Iconsax.setting_2, activeIcon: Iconsax.setting_2, label: AppStrings.navSettings),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.navBarBackground,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: AppColors.glassBorder,
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.3),
            blurRadius: 20,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: List.generate(_items.length, (index) {
          final item = _items[index];
          final isActive = index == currentIndex;

          return Expanded(
            child: GestureDetector(
              onTap: () => onTap(index),
              behavior: HitTestBehavior.opaque,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Icon with glow
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 300),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: isActive
                            ? AppColors.primarySubtle
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        isActive ? item.activeIcon : item.icon,
                        color: isActive
                            ? AppColors.navBarActive
                            : AppColors.navBarInactive,
                        size: 22,
                      ),
                    ),
                    const SizedBox(height: 4),
                    // Label
                    AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 200),
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight:
                            isActive ? FontWeight.w600 : FontWeight.w400,
                        color: isActive
                            ? AppColors.navBarActive
                            : AppColors.navBarInactive,
                      ),
                      child: Text(item.label),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    ).animate().fadeIn(duration: 400.ms).slideY(begin: 0.3, end: 0, duration: 400.ms);
  }
}

class _NavItem {
  final IconData icon;
  final IconData activeIcon;
  final String label;

  const _NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });
}

