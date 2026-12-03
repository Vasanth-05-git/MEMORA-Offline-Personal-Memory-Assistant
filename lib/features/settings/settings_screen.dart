import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme/app_colors.dart';
import '../../core/constants/app_strings.dart';
import '../../core/services/ai_service.dart';
import '../../core/services/backup_service.dart';
import '../../core/services/database_service.dart';
import '../../core/services/llm_service.dart';
import '../../core/services/tts_service.dart';
import '../../core/services/wake_word_service.dart';
import '../../core/widgets/glass_card.dart';

/// MEMORA Settings Screen
///
/// App configuration, AI model status (OpenWakeWord, Whisper.cpp, Qwen 2.5,
/// Piper TTS, Embedding Index), AES-256 local encryption status, and
/// password-protected `.memora` backup export/restore (Section IV-E).
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final WakeWordService _wakeWordService = WakeWordService();
  final AiService _aiService = AiService();
  final LlmService _llmService = LlmService();
  final TtsService _ttsService = TtsService();
  final DatabaseService _dbService = DatabaseService();

  bool _offlineOnly = true;
  String _selectedWakeWord = 'all';

  @override
  void initState() {
    super.initState();
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final pref = await _wakeWordService.loadPreferredWakeWord();
    bool offline = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      offline = prefs.getBool('offline_only_mode') ?? true;
    } catch (_) {}
    if (mounted) {
      setState(() {
        _selectedWakeWord = pref;
        _offlineOnly = offline;
      });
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
                subtitle: 'Whisper, ${_llmService.activeModelLabel}, Piper, Embeddings',
                trailing: const Icon(
                  Iconsax.arrow_right_3,
                  color: AppColors.textTertiary,
                  size: 18,
                ),
                delay: 100,
                onTap: _showAiModelsSheet,
              ),

              const SizedBox(height: 12),

              // Privacy Mode & Encrypted Backup (.memora)
              _buildSettingTile(
                context,
                icon: Iconsax.shield_tick,
                iconColor: AppColors.success,
                title: AppStrings.privacyMode,
                subtitle: _dbService.isEncrypted
                    ? 'AES-256 Encrypted Store & .memora Backup'
                    : AppStrings.privacyModeDesc,
                trailing: const Icon(
                  Iconsax.arrow_right_3,
                  color: AppColors.textTertiary,
                  size: 18,
                ),
                delay: 200,
                onTap: _showPrivacyBackupSheet,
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
                  onChanged: (value) async {
                    setState(() => _offlineOnly = value);
                    try {
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setBool('offline_only_mode', value);
                    } catch (_) {}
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

  void _showAiModelsSheet() {
    final models = [
      (
        name: 'OpenWakeWord (ONNX)',
        detail: '4 pre-trained offline wake models (Jarvis, Alexa, Mycroft, Rhasspy)',
        ready: _wakeWordService.isInitialized || _wakeWordService.isListening,
      ),
      (
        name: 'Whisper.cpp (tiny.en)',
        detail: 'On-device offline speech-to-text transcription (~75 MB)',
        ready: _aiService.isModelReady,
      ),
      (
        name: _llmService.activeModelLabel,
        detail: 'On-device Q4_K_M quantized LLM for Q&A synthesis',
        ready: _llmService.isModelReady,
      ),
      (
        name: 'Piper TTS (Norman)',
        detail: 'Offline neural speech synthesis (0.85x natural rate)',
        ready: _ttsService.isReady,
      ),
      (
        name: 'Semantic Vector Index',
        detail: '256-dim L2-normalized offline embedding & cosine retrieval (Eq. 2)',
        ready: true,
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
                  const Icon(Iconsax.cpu, color: AppColors.primary, size: 20),
                  const SizedBox(width: 10),
                  Text('On-Device AI Models', style: Theme.of(context).textTheme.titleLarge),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'All models run 100% locally on your Android device.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              ...models.map((m) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.surfaceBorder),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            m.ready ? Iconsax.tick_circle : Iconsax.timer_1,
                            color: m.ready ? AppColors.success : AppColors.warning,
                            size: 20,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  m.name,
                                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14,
                                      ),
                                ),
                                const SizedBox(height: 2),
                                Text(m.detail, style: Theme.of(context).textTheme.bodySmall),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: (m.ready ? AppColors.success : AppColors.warning)
                                  .withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              m.ready ? 'READY' : 'STANDBY',
                              style: TextStyle(
                                color: m.ready ? AppColors.success : AppColors.warning,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )),
            ],
          ),
        );
      },
    );
  }

  void _showPrivacyBackupSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.backgroundLight,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Iconsax.shield_tick, color: AppColors.success, size: 20),
                  const SizedBox(width: 10),
                  Text('Privacy & Encrypted Backup',
                      style: Theme.of(context).textTheme.titleLarge),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.success.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.success.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    const Icon(Iconsax.lock_1, color: AppColors.success, size: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _dbService.isEncrypted
                            ? 'Local database is protected with AES-256 encryption.'
                            : 'Local storage is initializing encryption.',
                        style: const TextStyle(
                          color: AppColors.success,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.warning.withValues(alpha: 0.3)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Iconsax.info_circle, color: AppColors.warning, size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Important: Data stored locally cannot be recovered after a factory reset unless you export an encrypted .memora backup and move it to external storage.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: AppColors.textSecondary,
                              height: 1.35,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _promptExportBackup();
                  },
                  icon: const Icon(Iconsax.export_1, size: 18),
                  label: const Text('Export Encrypted Backup (.memora)',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _promptRestoreBackup();
                  },
                  icon: const Icon(Iconsax.import, size: 18),
                  label: const Text('Restore from .memora Backup',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.secondary,
                    side: const BorderSide(color: AppColors.secondary),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _promptExportBackup() async {
    final passController = TextEditingController();
    final confirmController = TextEditingController();
    String? errorMsg;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: AppColors.backgroundLight,
          title: const Text('Create Encrypted Backup'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Enter a password to encrypt your .memora archive. You will need this password to restore.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: passController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Backup Password',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: confirmController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Confirm Password',
                  border: OutlineInputBorder(),
                ),
              ),
              if (errorMsg != null) ...[
                const SizedBox(height: 8),
                Text(errorMsg!, style: const TextStyle(color: AppColors.error, fontSize: 12)),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                if (passController.text.length < 4) {
                  setDialogState(() => errorMsg = 'Password must be at least 4 characters');
                  return;
                }
                if (passController.text != confirmController.text) {
                  setDialogState(() => errorMsg = 'Passwords do not match');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Export'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) return;
    try {
      final result = await BackupService.exportEncryptedBackup(
        password: passController.text,
        dbService: _dbService,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Exported ${result.count} memories to ${p.basename(result.file.path)} (${result.file.parent.path})',
            ),
            backgroundColor: AppColors.success,
            duration: const Duration(seconds: 5),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Backup failed: $e'), backgroundColor: AppColors.error),
        );
      }
    }
  }

  Future<void> _promptRestoreBackup() async {
    final backups = await BackupService.listAvailableBackups();
    if (!mounted) return;

    if (backups.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No .memora backup files found in Downloads or app storage.'),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    File selectedFile = backups.first;
    final passController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: AppColors.backgroundLight,
          title: const Text('Restore Encrypted Backup'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Select .memora file:',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              const SizedBox(height: 6),
              DropdownButtonFormField<File>(
                value: selectedFile,
                isExpanded: true,
                decoration: const InputDecoration(border: OutlineInputBorder()),
                items: backups.map((f) {
                  final stamp = DateFormat('MMM d, h:mm a').format(f.lastModifiedSync());
                  return DropdownMenuItem(
                    value: f,
                    child: Text('${p.basename(f.path)} ($stamp)',
                        overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                  );
                }).toList(),
                onChanged: (val) {
                  if (val != null) setDialogState(() => selectedFile = val);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: passController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Backup Password',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Restore'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) return;
    try {
      final restored = await BackupService.restoreEncryptedBackup(
        backupFile: selectedFile,
        password: passController.text,
        dbService: _dbService,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Restored $restored memories from ${p.basename(selectedFile.path)}!'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Restore failed: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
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
