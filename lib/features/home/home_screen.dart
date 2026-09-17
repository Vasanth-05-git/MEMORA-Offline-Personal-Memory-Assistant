import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

import '../../core/theme/app_colors.dart';
import '../../core/constants/app_strings.dart';
import '../../core/services/audio_service.dart';
import '../../core/services/ai_service.dart';
import '../../core/services/permission_service.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glow_button.dart';
import '../../core/widgets/recording_indicator.dart';

/// Recording state machine for the home screen.
/// idle -> recording -> transcribing -> result
/// idle -> recording -> recorded (if AI not ready)
enum HomeState { initializing, downloading, idle, recording, transcribing, result, recorded }

/// MEMORA Home Screen
///
/// Central hub with push-to-talk mic button.
/// Now includes AI model download + Whisper transcription.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  final AudioService _audioService = AudioService();
  final AiService _aiService = AiService();

  HomeState _state = HomeState.initializing;
  Duration _recordingDuration = Duration.zero;
  Timer? _durationTimer;
  bool _isPlaying = false;
  double _downloadProgress = 0.0;
  String _statusMessage = 'Initializing...';
  String? _transcribedText;

  @override
  void initState() {
    super.initState();

    // Listen to playback state changes
    _audioService.playbackState.listen((playing) {
      if (mounted) {
        setState(() => _isPlaying = playing);
      }
    });

    // Listen to download progress
    _aiService.downloadProgress.listen((progress) {
      if (mounted) {
        setState(() => _downloadProgress = progress);
      }
    });

    // Listen to AI status messages
    _aiService.statusStream.listen((status) {
      if (mounted) {
        setState(() => _statusMessage = status);
      }
    });

    // Initialize AI service
    _initializeAI();
  }

  Future<void> _initializeAI() async {
    setState(() => _state = HomeState.initializing);

    final success = await _aiService.initialize();

    if (mounted) {
      if (success) {
        setState(() => _state = HomeState.idle);
      } else if (_aiService.isDownloading) {
        setState(() => _state = HomeState.downloading);
      } else {
        // Failed but still allow recording (without transcription)
        setState(() => _state = HomeState.idle);
      }
    }
  }

  @override
  void dispose() {
    _durationTimer?.cancel();
    _audioService.dispose();
    _aiService.dispose();
    super.dispose();
  }

  /// Handle mic button tap
  Future<void> _onMicTap() async {
    switch (_state) {
      case HomeState.idle:
      case HomeState.recorded:
      case HomeState.result:
        await _startRecording();
        break;
      case HomeState.recording:
        await _stopRecording();
        break;
      case HomeState.initializing:
      case HomeState.downloading:
      case HomeState.transcribing:
        // Ignore taps during these states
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
        _state = HomeState.recording;
        _recordingDuration = Duration.zero;
        _transcribedText = null;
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

    if (path == null || !mounted) {
      setState(() => _state = HomeState.idle);
      return;
    }

    setState(() {
      _recordingDuration = _audioService.recordingDuration;
    });

    // If AI is ready, transcribe automatically
    if (_aiService.isModelReady) {
      setState(() => _state = HomeState.transcribing);

      final text = await _aiService.transcribe(path);

      if (mounted) {
        if (text != null && text.isNotEmpty) {
          setState(() {
            _transcribedText = text;
            _state = HomeState.result;
          });
        } else {
          setState(() {
            _transcribedText = null;
            _state = HomeState.recorded;
          });
        }
      }
    } else {
      // AI not ready â€” fall back to manual recorded state
      setState(() => _state = HomeState.recorded);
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
      _state = HomeState.idle;
      _recordingDuration = Duration.zero;
      _transcribedText = null;
    });
  }

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 100),
        child: Column(
          children: [
            const SizedBox(height: 20),

            // App title
            Text(
              AppStrings.appName,
              style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 4,
                    foreground: Paint()
                      ..shader = LinearGradient(
                        colors: [AppColors.primary, AppColors.secondary],
                      ).createShader(const Rect.fromLTWH(0, 0, 200, 40)),
                  ),
            ).animate().fadeIn(duration: 600.ms).slideY(begin: -0.2, end: 0),
            const SizedBox(height: 4),
            Text(
              AppStrings.appTagline,
              style: Theme.of(context).textTheme.bodySmall,
            ).animate().fadeIn(delay: 200.ms, duration: 500.ms),

            const SizedBox(height: 40),

            // State-dependent content above the mic button
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: _buildStateContent(context),
            ),

            const SizedBox(height: 24),

            // Mic button (always visible, changes appearance per state)
            _buildMicButton(context),

            const SizedBox(height: 24),

            // State-dependent content below the mic button
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: _buildBelowMicContent(context),
            ),

            const SizedBox(height: 32),

            // Recent Activity section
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

  /// Build the mic button based on current state.
  Widget _buildMicButton(BuildContext context) {
    // Determine button properties based on state
    Color buttonColor;
    IconData buttonIcon;
    bool isEnabled;

    switch (_state) {
      case HomeState.initializing:
      case HomeState.downloading:
        buttonColor = AppColors.textTertiary;
        buttonIcon = Iconsax.cpu;
        isEnabled = false;
        break;
      case HomeState.idle:
      case HomeState.result:
      case HomeState.recorded:
        buttonColor = AppColors.primary;
        buttonIcon = Iconsax.microphone;
        isEnabled = true;
        break;
      case HomeState.recording:
        buttonColor = AppColors.error;
        buttonIcon = Iconsax.stop;
        isEnabled = true;
        break;
      case HomeState.transcribing:
        buttonColor = AppColors.secondary;
        buttonIcon = Iconsax.cpu_charge;
        isEnabled = false;
        break;
    }

    return GlowButton(
      onTap: isEnabled ? _onMicTap : null,
      color: buttonColor,
      icon: buttonIcon,
      size: 80,
    ).animate().fadeIn(delay: 300.ms, duration: 500.ms).scale(
          begin: const Offset(0.8, 0.8),
          end: const Offset(1, 1),
          duration: 500.ms,
          curve: Curves.easeOutBack,
        );
  }

  /// Build state-dependent content ABOVE the mic button.
  Widget _buildStateContent(BuildContext context) {
    switch (_state) {
      case HomeState.initializing:
        return _buildInitializingState(context);
      case HomeState.downloading:
        return _buildDownloadingState(context);
      case HomeState.idle:
        return _buildIdleState(context);
      case HomeState.recording:
        return RecordingIndicator(
          amplitudeStream: _audioService.amplitudeStream,
          duration: _recordingDuration,
        );
      case HomeState.transcribing:
        return _buildTranscribingState(context);
      case HomeState.result:
        return _buildResultState(context);
      case HomeState.recorded:
        return _buildRecordedState(context);
    }
  }

  /// Build state-dependent content BELOW the mic button.
  Widget _buildBelowMicContent(BuildContext context) {
    switch (_state) {
      case HomeState.result:
        return _buildResultActions(context);
      case HomeState.recorded:
        return _buildRecordedActions(context);
      default:
        return const SizedBox.shrink();
    }
  }

  /// Initializing state
  Widget _buildInitializingState(BuildContext context) {
    return Column(
      key: const ValueKey('initializing'),
      children: [
        SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: AppColors.primary,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          _statusMessage,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
        ),
      ],
    );
  }

  /// Downloading state â€” progress bar + percentage
  Widget _buildDownloadingState(BuildContext context) {
    final percent = (_downloadProgress * 100).toInt();
    return Column(
      key: const ValueKey('downloading'),
      children: [
        Icon(Iconsax.arrow_down, color: AppColors.primary, size: 28),
        const SizedBox(height: 12),
        Text(
          'Downloading AI Model',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: AppColors.textPrimary,
              ),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 60),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: _downloadProgress,
              minHeight: 6,
              backgroundColor: AppColors.surfaceLight,
              valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '$percent% â€” $_statusMessage',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.textTertiary,
              ),
        ),
        const SizedBox(height: 4),
        Text(
          'One-time download (~75 MB)',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.textTertiary,
                fontStyle: FontStyle.italic,
                fontSize: 11,
              ),
        ),
      ],
    ).animate().fadeIn(duration: 300.ms);
  }

  /// Idle state
  Widget _buildIdleState(BuildContext context) {
    return Column(
      key: const ValueKey('idle'),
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
        if (_aiService.isModelReady)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: AppColors.success,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  'AI Ready',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.success,
                        fontSize: 11,
                      ),
                ),
              ],
            ),
          ).animate().fadeIn(delay: 600.ms, duration: 400.ms),
      ],
    );
  }

  /// Transcribing state â€” pulsing AI indicator
  Widget _buildTranscribingState(BuildContext context) {
    return Column(
      key: const ValueKey('transcribing'),
      children: [
        SizedBox(
          width: 28,
          height: 28,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: AppColors.secondary,
          ),
        )
            .animate(onPlay: (c) => c.repeat())
            .shimmer(
              duration: 1500.ms,
              color: AppColors.secondary.withValues(alpha: 0.3),
            ),
        const SizedBox(height: 12),
        Text(
          'Transcribing...',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: AppColors.secondary,
                fontWeight: FontWeight.w600,
              ),
        ),
        const SizedBox(height: 4),
        Text(
          'Processing with Whisper AI',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.textTertiary,
                fontStyle: FontStyle.italic,
              ),
        ),
      ],
    ).animate().fadeIn(duration: 300.ms);
  }

  /// Result state â€” shows transcribed text
  Widget _buildResultState(BuildContext context) {
    return Column(
      key: const ValueKey('result'),
      children: [
        // Success header
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Iconsax.tick_circle, color: AppColors.success, size: 18),
            const SizedBox(width: 8),
            Text(
              'Transcription Complete',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: AppColors.success,
                  ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Transcribed text in a glass card
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: GlassCard(
            glowColor: AppColors.primary,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Iconsax.document_text, color: AppColors.primary, size: 16),
                    const SizedBox(width: 8),
                    Text(
                      'What you said:',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  _transcribedText ?? '',
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: AppColors.textPrimary,
                        height: 1.5,
                      ),
                ),
              ],
            ),
          ),
        ),
      ],
    ).animate().fadeIn(duration: 400.ms).slideY(begin: 0.05, end: 0);
  }

  /// Recorded state (no transcription available)
  Widget _buildRecordedState(BuildContext context) {
    return Column(
      key: const ValueKey('recorded'),
      children: [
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
        if (!_aiService.isModelReady)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'AI model not ready â€” transcription unavailable',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textTertiary,
                    fontStyle: FontStyle.italic,
                  ),
            ),
          ),
      ],
    );
  }

  /// Action buttons for result state
  Widget _buildResultActions(BuildContext context) {
    return Row(
      key: const ValueKey('result_actions'),
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        // Play button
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
    ).animate().fadeIn(duration: 300.ms);
  }

  /// Action buttons for recorded state (no AI)
  Widget _buildRecordedActions(BuildContext context) {
    return Row(
      key: const ValueKey('recorded_actions'),
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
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
    ).animate().fadeIn(duration: 300.ms);
  }
}

