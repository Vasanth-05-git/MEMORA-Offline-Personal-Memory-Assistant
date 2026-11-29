import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../../core/theme/app_colors.dart';
import '../../core/constants/app_strings.dart';
import '../../core/widgets/glass_card.dart';

/// MEMORA Settings Screen
///
/// App configuration, AI model management, privacy controls.
/// Phase 1: Placeholder tiles with non-functional toggles.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _offlineOnly = true;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.backgroundDark, AppColors.backgroundLight],
        ),
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 16),

              // Header
              Row(
                children: [
                  const Icon(Iconsax.setting_2,
                      color: AppColors.primary, size: 24),
                  const SizedBox(width: 12),
                  Text(
                    AppStrings.settingsTitle,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                ],
              ).animate().fadeIn(duration: 400.ms),

              const SizedBox(height: 24),

              // AI Models
              _buildSettingTile(
                context,
                icon: Iconsax.cpu,
                iconColor: AppColors.primary,
                title: AppStrings.aiModels,
                subtitle: AppStrings.aiModelsDesc,
                trailing: const Icon(
                  Iconsax.arrow_right_3,
                  color: AppColors.textTertiary,
                  size: 18,
                ),
                delay: 100,
              ),

              const SizedBox(height: 12),

              // Privacy Mode
              _buildSettingTile(
                context,
                icon: Iconsax.shield_tick,
                iconColor: AppColors.success,
                title: AppStrings.privacyMode,
                subtitle: AppStrings.privacyModeDesc,
                trailing: const Icon(
                  Iconsax.arrow_right_3,
                  color: AppColors.textTertiary,
                  size: 18,
                ),
                delay: 200,
              ),

              const SizedBox(height: 12),

              // Offline Only Toggle
              _buildSettingTile(
                context,
                icon: Iconsax.wifi_square,
                iconColor: AppColors.info,
                title: AppStrings.offlineOnly,
                subtitle: AppStrings.offlineOnlyDesc,
                trailing: Switch(
                  value: _offlineOnly,
                  onChanged: (value) {
                    setState(() => _offlineOnly = value);
                  },
                  activeColor: AppColors.primary,
                  activeTrackColor: AppColors.primarySubtle,
                  inactiveTrackColor: AppColors.surface,
                  inactiveThumbColor: AppColors.textTertiary,
                ),
                delay: 300,
              ),

              const SizedBox(height: 12),

              // Wake Word
              _buildSettingTile(
                context,
                icon: Iconsax.microphone,
                iconColor: AppColors.warning,
                title: AppStrings.wakeWord,
                subtitle: AppStrings.wakeWordDesc,
                trailing: const Icon(
                  Iconsax.arrow_right_3,
                  color: AppColors.textTertiary,
                  size: 18,
                ),
                delay: 400,
              ),

              const SizedBox(height: 12),

              // About
              _buildSettingTile(
                context,
                icon: Iconsax.info_circle,
                iconColor: AppColors.secondary,
                title: AppStrings.about,
                subtitle: AppStrings.aboutDesc,
                trailing: Text(
                  AppStrings.version,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                delay: 500,
              ),

              const SizedBox(height: 32),

              // Footer
              Center(
                child: Column(
                  children: [
                    Text(
                      AppStrings.appName,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            color: AppColors.primary,
                            letterSpacing: 4,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      AppStrings.aboutDesc,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ).animate().fadeIn(delay: 600.ms, duration: 500.ms),

              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSettingTile(
    BuildContext context, {
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    Widget? trailing,
    int delay = 0,
  }) {
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: iconColor, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          if (trailing != null) trailing,
        ],
      ),
    ).animate().fadeIn(delay: Duration(milliseconds: delay), duration: 400.ms).slideX(
          begin: 0.05,
          end: 0,
          delay: Duration(milliseconds: delay),
          duration: 400.ms,
        );
  }
}

