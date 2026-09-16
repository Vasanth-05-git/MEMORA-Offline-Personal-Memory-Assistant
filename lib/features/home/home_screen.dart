import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../../core/theme/app_colors.dart';
import '../../core/constants/app_strings.dart';
import '../../core/services/audio_service.dart';
import '../../core/services/permission_service.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glow_button.dart';
import '../../core/widgets/recording_indicator.dart';

/// Recording state machine for the home screen.
enum RecordingState { idle, recording, recorded }

/// MEMORA Home Screen
///
/// Central hub with push-to-talk mic button.
/// States: Idle â†’ Recording â†’ Recorded
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final AudioService _audioService = AudioService();

  RecordingState _state = RecordingState.idle;
  Duration _recordingDuration = Duration.zero;
  Timer? _durationTimer;
  bool _isPlaying = false;

  @override
  void initState() {
    super.initState();
    _audioService.playbackState.listen((playing) {
      if (mounted) {
        setState(() => _isPlaying = playing);
      }
    });
  }

  @override
  void dispose() {
    _durationTimer?.cancel();
    _audioService.dispose();
    super.dispose();
  }

  /// Handle mic button tap â€” transitions between states.
  Future<void> _onMicTap() async {
    switch (_state) {
      case RecordingState.idle:
      case RecordingState.recorded:
        await _startRecording();
        break;
      case RecordingState.recording:
        await _stopRecording();
        break;
    }
  }

  Future<void> _startRecording() async {
    // Request permission first
    final hasPermission = await PermissionService.requestMicrophonePermission();
    if (!hasPermission) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Microphone permission is required'),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            action: SnackBarAction(
              label: 'Settings',
              textColor: AppColors.textPrimary,
              onPressed: () => PermissionService.requestMicrophonePermission(),
            ),
          ),
        );
      }
      return;
    }

    // Stop any active playback
    if (_isPlaying) {
      await _audioService.stopPlayback();
    }

    final started = await _audioService.startRecording();
    if (started && mounted) {
      setState(() {
        _state = RecordingState.recording;
        _recordingDuration = Duration.zero;
      });

      // Start duration timer
      _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) {
          setState(() {
            _recordingDuration = _audioService.recordingDuration;
          });
        }
      });
    }
  }

  Future<void> _stopRecording() async {
    _durationTimer?.cancel();
    final path = await _audioService.stopRecording();

    if (mounted) {
      setState(() {
        _state = path != null ? RecordingState.recorded : RecordingState.idle;
        _recordingDuration = _audioService.recordingDuration;
      });
    }
  }

  Future<void> _playRecording() async {
    if (_isPlaying) {
      await _audioService.stopPlayback();
    } else {
      await _audioService.playRecording();
    }
  }

  void _discardRecording() {
    _audioService.stopPlayback();
    setState(() {
      _state = RecordingState.idle;
      _recordingDuration = Duration.zero;
    });
  }

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppColors.backgroundDark,
            AppColors.backgroundLight,
            AppColors.backgroundDark,
          ],
        ),
      ),
      child: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 24),

            // MEMORA Title
            Text(
              AppStrings.appName,
              style: Theme.of(context).textTheme.displayLarge?.copyWith(
                    letterSpacing: 6,
                    fontWeight: FontWeight.w700,
                  ),
            )
                .animate()
                .fadeIn(duration: 600.ms)
                .slideY(begin: -0.2, end: 0, duration: 600.ms),

            const SizedBox(height: 4),

            Text(
              AppStrings.appTagline,
              style: Theme.of(context).textTheme.bodyMedium,
            ).animate().fadeIn(delay: 200.ms, duration: 500.ms),

            // Mic Button Area
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // â”€â”€ Mic Button (changes color based on state) â”€â”€
                    GlowButton(
                      icon: _state == RecordingState.recording
                          ? Iconsax.stop
                          : Iconsax.microphone,
                      size: 85,
                      color: _state == RecordingState.recording
                          ? AppColors.error
                          : AppColors.primary,
                      onTap: _onMicTap,
                    ),

                    const SizedBox(height: 24),

                    // â”€â”€ State-specific content â”€â”€
                    if (_state == RecordingState.recording)
                      RecordingIndicator(
                        amplitudeStream: _audioService.amplitudeStream,
                        duration: _recordingDuration,
                      )
                    else if (_state == RecordingState.recorded)
                      _buildRecordedState(context)
                    else
                      _buildIdleState(context),
                  ],
                ),
              ),
            ),

            // Recent Activity Section
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  AppStrings.recentActivity,
                  style: Theme.of(context).textTheme.titleLarge,
                ).animate().fadeIn(delay: 600.ms, duration: 500.ms),
              ),
            ),
            const SizedBox(height: 12),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  // Memories Card
                  Expanded(
                    child: GlassCard(
                      glowColor: AppColors.primary,
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppColors.primarySubtle,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              Iconsax.cpu_charge,
                              color: AppColors.primary,
                              size: 20,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            AppStrings.memoriesCaptured,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontSize: 13),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '0 ${AppStrings.memoriesSaved}',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: AppColors.textTertiary),
                          ),
                        ],
                      ),
                    )
                        .animate()
                        .fadeIn(delay: 700.ms, duration: 500.ms)
                        .slideX(begin: -0.1, end: 0, duration: 500.ms),
                  ),
                  const SizedBox(width: 12),

                  // Reminders Card
                  Expanded(
                    child: GlassCard(
                      glowColor: AppColors.secondary,
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppColors.secondaryGlow,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              Iconsax.clock,
                              color: AppColors.secondary,
                              size: 20,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            AppStrings.upcomingTasks,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontSize: 13),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '0 ${AppStrings.remindersActive}',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: AppColors.textTertiary),
                          ),
                        ],
                      ),
                    )
                        .animate()
                        .fadeIn(delay: 800.ms, duration: 500.ms)
                        .slideX(begin: 0.1, end: 0, duration: 500.ms),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  /// Idle state: "Ready to listen..." + "Tap to speak"
  Widget _buildIdleState(BuildContext context) {
    return Column(
      children: [
        Text(
          AppStrings.readyToListen,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
        ).animate().fadeIn(delay: 400.ms, duration: 500.ms),
        const SizedBox(height: 8),
        Text(
          AppStrings.tapToSpeak,
          style: Theme.of(context).textTheme.bodySmall,
        ).animate().fadeIn(delay: 500.ms, duration: 500.ms),
      ],
    );
  }

  /// Recorded state: playback + discard buttons
  Widget _buildRecordedState(BuildContext context) {
    return Column(
      children: [
        // Success indicator
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Iconsax.tick_circle, color: AppColors.success, size: 18),
            const SizedBox(width: 8),
            Text(
              'Recorded ${_formatDuration(_recordingDuration)}',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: AppColors.success,
                  ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Action buttons
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Play/Stop button
            GlassCard(
              borderRadius: 14,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              glowColor: AppColors.primary,
              onTap: _playRecording,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _isPlaying ? Iconsax.stop : Iconsax.play,
                    color: AppColors.primary,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _isPlaying ? 'Stop' : 'Play',
                    style: TextStyle(
                      color: AppColors.primary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),

            // Discard button
            GlassCard(
              borderRadius: 14,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              onTap: _discardRecording,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Iconsax.close_circle,
                    color: AppColors.error,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Discard',
                    style: TextStyle(
                      color: AppColors.error,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),

        const SizedBox(height: 16),

        Text(
          'Whisper transcription coming in Phase 3',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.textTertiary,
                fontStyle: FontStyle.italic,
              ),
        ),
      ],
    ).animate().fadeIn(duration: 300.ms);
  }
}
