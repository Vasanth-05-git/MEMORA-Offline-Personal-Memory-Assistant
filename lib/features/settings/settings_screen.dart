import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../../core/theme/app_colors.dart';
import '../../core/constants/app_strings.dart';
import '../../core/services/wake_word_service.dart';
import '../../core/widgets/glass_card.dart';

/// MEMORA Settings Screen
///
/// App configuration, AI model management, privacy controls.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final WakeWordService _wakeWordService = WakeWordService();
  bool _offlineOnly = true;
  String _selectedWakeWord = 'all';

  @override
  void initState() {
    super.initState();
    _loadWakeWordPref();
  }

  Future<void> _loadWakeWordPref() async {
    final pref = await _wakeWordService.loadPreferredWakeWord();
    if (mounted) {
      setState(() => _selectedWakeWord = pref);
    }
  }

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
                subtitle: 'Active: ${WakeWordService.labelForWakeWord(_selectedWakeWord)}',
                trailing: const Icon(
                  Iconsax.arrow_right_3,
                  color: AppColors.textTertiary,
                  size: 18,
                ),
                delay: 400,
                onTap: _showWakeWordSelector,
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

  void _showWakeWordSelector() {
    final options = [
      (
        key: 'hey_jarvis',
        title: 'Hey Jarvis',
        subtitle: 'Pre-trained offline ONNX model — low false-activation rate',
      ),
      (
        key: 'alexa',
        title: 'Alexa',
        subtitle: 'Pre-trained offline ONNX model — fast phonetic trigger',
      ),
      (
        key: 'hey_mycroft',
        title: 'Hey Mycroft',
        subtitle: 'Pre-trained offline ONNX model — privacy-focused assistant trigger',
      ),
      (
        key: 'hey_rhasspy',
        title: 'Hey Rhasspy',
        subtitle: 'Lightweight offline ONNX model (~204 KB) — ultra-fast detection',
      ),
      (
        key: 'all',
        title: 'All Built-In Wake Words',
        subtitle: 'Listen for Hey Jarvis, Alexa, Hey Mycroft, or Hey Rhasspy',
      ),
    ];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.backgroundLight,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Iconsax.microphone, color: AppColors.warning, size: 20),
                  const SizedBox(width: 10),
                  Text(
                    'Select Wake Word',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Choose from pre-trained offline acoustic models for reliable detection and consistent performance.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              ...options.map((opt) {
                final isSelected = _selectedWakeWord == opt.key ||
                    (opt.key == 'all' && _selectedWakeWord == 'both');
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: InkWell(
                    onTap: () async {
                      Navigator.pop(ctx);
                      setState(() => _selectedWakeWord = opt.key);
                      await _wakeWordService.setPreferredWakeWord(opt.key);
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Wake word set to "${opt.title}"'),
                            backgroundColor: AppColors.primary,
                          ),
                        );
                      }
                    },
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? AppColors.warning.withValues(alpha: 0.14)
                            : AppColors.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isSelected ? AppColors.warning : AppColors.surfaceBorder,
                          width: isSelected ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  opt.title,
                                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                        color: isSelected
                                            ? AppColors.warning
                                            : AppColors.textPrimary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  opt.subtitle,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          if (isSelected)
                            const Icon(Iconsax.tick_circle, color: AppColors.warning, size: 20),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ],
          ),
        );
      },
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
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: GlassCard(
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
    ),
    ).animate().fadeIn(delay: Duration(milliseconds: delay), duration: 400.ms).slideX(
          begin: 0.05,
          end: 0,
          delay: Duration(milliseconds: delay),
          duration: 400.ms,
        );
  }
}

