import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme/app_colors.dart';
import '../../core/constants/app_strings.dart';
import '../../core/services/audio_service.dart';
import '../../core/services/ai_service.dart';
import '../../core/services/llm_service.dart';
import '../../core/services/tts_service.dart';
import '../../core/services/wake_word_service.dart';
import '../../core/models/memory.dart';
import '../../core/services/database_service.dart';
import '../../core/services/permission_service.dart';
import '../../core/services/hands_free_platform_service.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/glow_button.dart';
import '../../core/widgets/recording_indicator.dart';

/// Recording state machine for the home screen.
/// idle -> recording -> transcribing -> analyzing -> result
/// idle -> recording -> recorded (if AI not ready)
enum HomeState { initializing, downloading, idle, recording, transcribing, analyzing, result, recorded }

/// MEMORA Home Screen
///
/// Central hub with push-to-talk mic button.
/// Now includes AI model download + Whisper transcription + Qwen2 Memory Understanding.
class HomeScreen extends StatefulWidget {
  final ValueChanged<int>? onNavigateToTab;

  const HomeScreen({super.key, this.onNavigateToTab});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  final AudioService _audioService = AudioService();
  final AiService _aiService = AiService();
  final LlmService _llmService = LlmService();
  final DatabaseService _dbService = DatabaseService();
  final TtsService _ttsService = TtsService();
  final WakeWordService _wakeWordService = WakeWordService();
  bool _isHandsFree = false;
  bool _isStoppingRecording = false;
  bool _isListeningForConfirmation = false;
  Memory? _pendingConfirmationMemory;
  bool _isListeningForReminderMethod = false;
  Memory? _pendingReminderMethodMemory;
  Memory? _structuredMemory;
  String? _queryAnswer;
  List<Memory> _queryMatchedMemories = [];
  final List<String> _contextWindow = [];
  bool _lastTriggeredByWakeWord = false;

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
      if (mounted && _state == HomeState.downloading) {
        setState(() => _downloadProgress = progress);
      }
    });
    
    _llmService.downloadProgress.listen((progress) {
      if (mounted && _state == HomeState.downloading) {
        setState(() => _downloadProgress = progress);
      }
    });

    // Listen to AI status messages
    _aiService.statusStream.listen((status) {
      if (mounted && (_state == HomeState.initializing || _state == HomeState.downloading || _state == HomeState.transcribing)) {
        setState(() => _statusMessage = status);
      }
    });
    
    _llmService.statusStream.listen((status) {
      if (mounted && (_state == HomeState.initializing || _state == HomeState.downloading || _state == HomeState.analyzing)) {
        setState(() => _statusMessage = status);
      }
    });

    // Initialize AI services
    _initializeAI();
  }

  Future<void> _initializeAI() async {
    setState(() => _state = HomeState.initializing);

    bool aiSuccess = false;
    
    // Attempt Ai Service (Whisper) init
    bool aiReady = await _aiService.initialize();
    if (!aiReady && _aiService.isDownloading) {
      setState(() => _state = HomeState.downloading);
      // wait for it
      while(_aiService.isDownloading) {
        await Future.delayed(const Duration(milliseconds: 500));
      }
      aiReady = _aiService.isModelReady;
    }
    
    // Attempt LLM Service (Qwen) init
    bool llmReady = await _llmService.initialize();
    if (!llmReady && _llmService.isDownloading) {
      setState(() => _state = HomeState.downloading);
      // wait for it
      while(_llmService.isDownloading) {
        await Future.delayed(const Duration(milliseconds: 500));
      }
      llmReady = _llmService.isModelReady;
    }

    aiSuccess = aiReady;

    if (mounted) {
      setState(() => _state = HomeState.idle);
    }

    // Restore persistent Hands-Free Wake Word mode if previously enabled
    try {
      final prefs = await SharedPreferences.getInstance();
      final keepHandsFree = prefs.getBool('hands_free_enabled') ?? false;
      if (keepHandsFree && mounted) {
        await _enableHandsFree(persist: false);
      }
    } catch (e) {
      print('[HomeScreen] Failed to restore hands-free preference: $e');
    }
  }

  @override
  void dispose() {
    _durationTimer?.cancel();
    _audioService.dispose();
    _aiService.dispose();
    _llmService.dispose();
    super.dispose();
  }

  /// Handle mic button tap or wake word trigger
  Future<void> _onMicTap({bool fromWakeWord = false}) async {
    _lastTriggeredByWakeWord = fromWakeWord;
    switch (_state) {
      case HomeState.idle:
      case HomeState.recorded:
      case HomeState.result:
        await _startRecording();
        break;
      case HomeState.recording:
        if (_isListeningForConfirmation && _pendingConfirmationMemory != null) {
          await _handleConfirmationReply(_pendingConfirmationMemory!);
        } else if (_isListeningForReminderMethod && _pendingReminderMethodMemory != null) {
          await _handleReminderMethodReply(_pendingReminderMethodMemory!);
        } else {
          await _stopRecording();
        }
        break;
      case HomeState.initializing:
      case HomeState.downloading:
      case HomeState.transcribing:
      case HomeState.analyzing:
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

    await _ttsService.stop();

    final started = await _audioService.startRecording(
      autoStopOnSilence: true,
      silenceDuration: const Duration(milliseconds: 450),
      maxDuration: const Duration(seconds: 15),
      onAutoStop: () {
        if (mounted && _state == HomeState.recording) {
          print('[HomeScreen] VAD requested auto-stop. Stopping recording...');
          _stopRecording();
        }
      },
    );
    if (started && mounted) {
      setState(() {
        _state = HomeState.recording;
        _recordingDuration = Duration.zero;
        _transcribedText = null;
        _structuredMemory = null;
        _queryAnswer = null;
        _queryMatchedMemories = [];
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
    if (_isStoppingRecording) return;
    _isStoppingRecording = true;
    _durationTimer?.cancel();

    try {
      final path = await _audioService.stopRecording();

      if (path == null || !mounted) {
        if (mounted) setState(() => _state = HomeState.idle);
        _resumeHandsFreeIfActive();
        return;
      }

      if (mounted) {
        setState(() {
          _recordingDuration = _audioService.recordingDuration;
        });
      }

      // If Whisper AI is ready, transcribe automatically
      if (_aiService.isModelReady) {
        if (mounted) setState(() => _state = HomeState.transcribing);
        final text = await _aiService.transcribe(path);

        if (mounted) {
          if (text != null && text.trim().isNotEmpty) {
            _transcribedText = text.trim();

            // ── QUESTION / RETRIEVAL INTENT (e.g. "where is my car", "what are my reminders") ──
            if (Memory.isQueryIntent(_transcribedText!)) {
              setState(() {
                _state = HomeState.analyzing;
                _statusMessage = 'Searching your memories...';
              });

              await _dbService.cleanExpiredMemories();
              var matched = _dbService.searchMemories(_transcribedText!);
              if (matched.isEmpty) {
                matched = _dbService
                    .getAllMemories()
                    .where((m) => m.decisionAction != DecisionAction.discard && !m.isExpired)
                    .take(3)
                    .toList();
              }

              final answer = await _llmService.answerQuery(
                query: _transcribedText!,
                memories: matched,
              );

              if (mounted) {
                setState(() {
                  _structuredMemory = null;
                  _queryAnswer = answer;
                  _queryMatchedMemories = matched.take(2).toList();
                  _state = HomeState.result;
                });
                try {
                  await _ttsService.speak(answer);
                } catch (_) {}
                _resumeHandsFreeIfActive();
              }
              return;
            }

            // Push into rolling 3-turn short conversational context window (Section III-C)
            final prevTurns = List<String>.from(_contextWindow);
            _contextWindow.add(_transcribedText!);
            if (_contextWindow.length > 3) {
              _contextWindow.removeAt(0);
            }

            // Fast deterministic intent/entity/memory extraction (< 2ms, avoids 5-8s Qwen JSON overhead)
            final finalMemory = Memory.buildFromTranscript(
              transcript: _transcribedText!,
              existingMemories: _dbService.getAllMemories(),
              recentUtterances: prevTurns,
              source: _lastTriggeredByWakeWord ? 'wake_word' : 'voice',
            );

            if (mounted) {
              // ── TASK 1 & TASK 3: REMINDER WITH VOICE-BASED TEMPORARY/PERMANENT SELECTION ──
              if (finalMemory.decisionAction == DecisionAction.executeReminder && finalMemory.dueTime != null) {
                if (finalMemory.needsNotifyMethodChoice) {
                  setState(() {
                    _structuredMemory = finalMemory;
                    _state = HomeState.result;
                  });
                  try {
                    await _ttsService.speak(finalMemory.naturalSpokenResponse);
                  } catch (_) {}
                  await _listenForReminderMethodReply(finalMemory);
                } else {
                  await HandsFreePlatformService.scheduleNativeReminder(
                    id: finalMemory.id,
                    title: finalMemory.title,
                    summary: finalMemory.summary,
                    triggerAt: finalMemory.dueTime!,
                    notifyMode: finalMemory.reminderNotifyMode.name,
                    recurrenceRule: finalMemory.recurrenceRule ?? '',
                  );
                  await _dbService.saveMemory(finalMemory);
                  setState(() {
                    _structuredMemory = finalMemory;
                    _state = HomeState.result;
                  });
                  try {
                    await _ttsService.speak(finalMemory.naturalSpokenResponse);
                  } catch (_) {}
                  _resumeHandsFreeIfActive();
                }
              }
              // ── TASK 2: CONFIRMATION DIALOGUE WITH AUTOMATIC FOLLOW-UP LISTENING ──
              else if (finalMemory.decisionAction == DecisionAction.askConfirmation) {
                setState(() {
                  _structuredMemory = finalMemory;
                  _state = HomeState.result;
                });
                try {
                  await _ttsService.speak(finalMemory.naturalSpokenResponse);
                } catch (_) {}
                await _listenForConfirmationReply(finalMemory);
              }
              // ── TASK 3: REDUNDANCY CORRECTION / UPDATE (e.g. "actually my car is in slot B7") ──
              else if (finalMemory.decisionAction == DecisionAction.updateMemory && finalMemory.targetMemoryId != null) {
                final target = _dbService.getAllMemories().firstWhere(
                  (m) => m.id == finalMemory.targetMemoryId,
                  orElse: () => finalMemory,
                );
                final updated = target.copyWith(
                  title: finalMemory.title,
                  summary: finalMemory.summary,
                  originalTranscript: finalMemory.originalTranscript,
                  updatedAt: DateTime.now(),
                );
                await _dbService.updateMemory(updated);
                setState(() {
                  _structuredMemory = updated;
                  _state = HomeState.result;
                });
                try {
                  await _ttsService.speak(finalMemory.naturalSpokenResponse);
                } catch (_) {}
                _resumeHandsFreeIfActive();
              }
              // ── DISCARD M < 0.25 ──
              else if (finalMemory.decisionAction == DecisionAction.discard) {
                print('[HomeScreen] MDE Discard (M < 0.25). Acknowledged verbally, storage kept clean.');
                setState(() {
                  _structuredMemory = finalMemory;
                  _state = HomeState.result;
                });
                try {
                  await _ttsService.speak(finalMemory.naturalSpokenResponse);
                } catch (_) {}
                _resumeHandsFreeIfActive();
              }
              // ── DEFAULT STORE (LONG-TERM OR TEMPORARY) ──
              else {
                await _dbService.saveMemory(finalMemory);
                setState(() {
                  _structuredMemory = finalMemory;
                  _state = HomeState.result;
                });
                try {
                  await _ttsService.speak(finalMemory.naturalSpokenResponse);
                } catch (_) {}
                _resumeHandsFreeIfActive();
              }
            }
          } else {
            // No clear words detected
            print('[HomeScreen] No speech transcribed. Returning to idle state.');
            setState(() {
              _transcribedText = null;
              _state = HomeState.recorded;
            });
            _resumeHandsFreeIfActive();
          }
        }
      } else {
        setState(() => _state = HomeState.recorded);
        _resumeHandsFreeIfActive();
      }
    } finally {
      _isStoppingRecording = false;
    }
  }

  Future<void> _listenForConfirmationReply(Memory pendingMemory) async {
    if (!mounted) return;
    _isListeningForConfirmation = true;
    _pendingConfirmationMemory = pendingMemory;
    setState(() {
      _statusMessage = 'Listening... say "Temporary", "Permanent", or "Not save"';
      _state = HomeState.result;
    });

    final started = await _audioService.startRecording(
      autoStopOnSilence: true,
      silenceDuration: const Duration(milliseconds: 450),
      initialSilenceDuration: const Duration(milliseconds: 3000),
      maxDuration: const Duration(seconds: 5),
      onAutoStop: () {
        if (mounted && _isListeningForConfirmation) {
          _handleConfirmationReply(pendingMemory);
        }
      },
    );

    if (!started && mounted) {
      await _resolveConfirmationChoice(pendingMemory, choice: 'temporary');
    }
  }

  Future<void> _resolveConfirmationChoice(
    Memory pendingMemory, {
    required String choice, // 'permanent', 'temporary', 'discard'
  }) async {
    _isListeningForConfirmation = false;
    _pendingConfirmationMemory = null;
    await _audioService.stopRecording();

    final Memory resolvedMemory;
    final String ackSpeech;

    if (choice == 'discard') {
      resolvedMemory = pendingMemory.copyWith(
        decisionAction: DecisionAction.discard,
        clearExpiresAt: true,
      );
      ackSpeech = "Okay, I didn't save that message.";
    } else if (choice == 'permanent') {
      resolvedMemory = pendingMemory.copyWith(
        decisionAction: DecisionAction.storeLongTerm,
        memoryType: MemoryType.longTerm,
        clearExpiresAt: true,
        spokenResponse: "Saved to your permanent memories.",
      );
      await _dbService.saveMemory(resolvedMemory);
      ackSpeech = "Saved to your permanent memories.";
    } else {
      resolvedMemory = pendingMemory.copyWith(
        decisionAction: DecisionAction.storeTemporary,
        memoryType: MemoryType.temporaryTask,
        expiresAt: DateTime.now().add(const Duration(hours: 24)),
        spokenResponse: "Saved as a temporary note for today.",
      );
      await _dbService.saveMemory(resolvedMemory);
      ackSpeech = "Saved as a temporary note for today.";
    }

    if (mounted) {
      setState(() {
        _structuredMemory = resolvedMemory;
        _state = HomeState.result;
      });
    }

    try {
      await _ttsService.speak(ackSpeech);
    } catch (_) {}

    _resumeHandsFreeIfActive();
  }

  Future<void> _handleConfirmationReply(Memory pendingMemory) async {
    if (!_isListeningForConfirmation) return;
    final replyAudioPath = await _audioService.stopRecording();
    _isListeningForConfirmation = false;
    _pendingConfirmationMemory = null;

    if (replyAudioPath == null || !mounted) {
      await _resolveConfirmationChoice(pendingMemory, choice: 'temporary');
      return;
    }

    String replyText = '';
    if (_aiService.isModelReady) {
      final transcribed = await _aiService.transcribe(replyAudioPath);
      replyText = transcribed?.toLowerCase().trim() ?? '';
    }

    final lower = replyText.toLowerCase();
    final isDiscard = RegExp(
      r"\b(not\s+save|don't\s+save|do\s+not\s+save|don't|dont|discard|cancel|ignore|skip|forget|never\s*mind|no)\b",
    ).hasMatch(lower);
    final isPermanent = RegExp(
      r'\b(permanent|permanently|long\s*term|forever|yes|save\s+it)\b',
    ).hasMatch(lower);

    final String choice = isDiscard
        ? 'discard'
        : (isPermanent ? 'permanent' : 'temporary');

    await _resolveConfirmationChoice(pendingMemory, choice: choice);
  }

  Future<void> _listenForReminderMethodReply(Memory pendingReminder) async {
    if (!mounted) return;
    _isListeningForReminderMethod = true;
    _pendingReminderMethodMemory = pendingReminder;
    setState(() {
      _statusMessage = 'Listening for "Temporary" or "Permanent"...';
      _state = HomeState.result;
    });

    final started = await _audioService.startRecording(
      autoStopOnSilence: true,
      silenceDuration: const Duration(milliseconds: 400),
      initialSilenceDuration: const Duration(milliseconds: 4500),
      maxDuration: const Duration(milliseconds: 5000),
      onAutoStop: () {
        if (mounted && _isListeningForReminderMethod) {
          _handleReminderMethodReply(pendingReminder);
        }
      },
    );

    if (!started && mounted) {
      // Timeout/unavailable fallback: automatically save as permanent
      await _resolveReminderTypeChoice(pendingReminder, isTemporary: false);
    }
  }

  Future<void> _resolveReminderTypeChoice(
    Memory pendingReminder, {
    required bool isTemporary,
  }) async {
    _isListeningForReminderMethod = false;
    _pendingReminderMethodMemory = null;
    await _audioService.stopRecording();

    final resolved = pendingReminder.copyWith(
      memoryType: isTemporary ? MemoryType.temporaryTask : MemoryType.longTerm,
      expiresAt: isTemporary && pendingReminder.dueTime != null
          ? pendingReminder.dueTime!.add(const Duration(hours: 24))
          : null,
      needsNotifyMethodChoice: false,
      spokenResponse: isTemporary
          ? "Saved as a temporary reminder: ${pendingReminder.summary}."
          : "Saved as a permanent reminder: ${pendingReminder.summary}.",
    );

    if (resolved.dueTime != null) {
      await HandsFreePlatformService.scheduleNativeReminder(
        id: resolved.id,
        title: resolved.title,
        summary: resolved.summary,
        triggerAt: resolved.dueTime!,
        notifyMode: resolved.reminderNotifyMode.name,
        recurrenceRule: resolved.recurrenceRule ?? '',
      );
    }
    await _dbService.saveMemory(resolved);

    if (mounted) {
      setState(() {
        _structuredMemory = resolved;
        _state = HomeState.result;
      });
    }

    try {
      await _ttsService.speak(resolved.naturalSpokenResponse);
    } catch (_) {}

    _resumeHandsFreeIfActive();
  }

  Future<void> _handleReminderMethodReply(Memory pendingReminder) async {
    if (!_isListeningForReminderMethod) return;
    final replyAudioPath = await _audioService.stopRecording();
    _isListeningForReminderMethod = false;
    _pendingReminderMethodMemory = null;

    if (replyAudioPath == null || !mounted) {
      // No response received within timeout -> save as permanent automatically
      await _resolveReminderTypeChoice(pendingReminder, isTemporary: false);
      return;
    }

    String replyText = '';
    if (_aiService.isModelReady) {
      final transcribed = await _aiService.transcribe(replyAudioPath);
      replyText = transcribed?.toLowerCase().trim() ?? '';
    }

    final lower = replyText.toLowerCase();
    final isTemporary = RegExp(r'\b(temporary|temp|short|today|one\s+time)\b').hasMatch(lower);
    // If user said temporary -> temporary; if permanent OR empty/timeout -> permanent
    await _resolveReminderTypeChoice(pendingReminder, isTemporary: isTemporary);
  }

  Future<void> _playRecording() async {
    if (_isPlaying) {
      await _audioService.stopPlayback();
    } else {
      await _audioService.playRecording();
    }
  }

  void _resumeHandsFreeIfActive() {
    if (_isHandsFree && mounted && _state != HomeState.recording) {
      _wakeWordService.startListening(
        onTriggered: () {
          if (mounted && (_state == HomeState.idle || _state == HomeState.result || _state == HomeState.recorded)) {
            _onMicTap(fromWakeWord: true);
          }
        },
      );
    }
  }

  void _discardRecording() {
    _audioService.stopPlayback();
    _isListeningForConfirmation = false;
    _pendingConfirmationMemory = null;
    _isListeningForReminderMethod = false;
    _pendingReminderMethodMemory = null;
    setState(() {
      _state = HomeState.idle;
      _recordingDuration = Duration.zero;
      _transcribedText = null;
      _structuredMemory = null;
      _queryAnswer = null;
      _queryMatchedMemories = [];
    });
    _resumeHandsFreeIfActive();
  }

  Color _getDecisionColor(DecisionAction action) {
    switch (action) {
      case DecisionAction.executeReminder:
        return AppColors.warning;
      case DecisionAction.storeLongTerm:
        return AppColors.primary;
      case DecisionAction.storeTemporary:
        return AppColors.secondary;
      case DecisionAction.updateMemory:
        return AppColors.success;
      case DecisionAction.discard:
        return AppColors.textTertiary;
      case DecisionAction.askConfirmation:
        return Colors.orangeAccent;
    }
  }

  String _getDecisionLabel(DecisionAction action) {
    switch (action) {
      case DecisionAction.executeReminder:
        return 'REMINDER';
      case DecisionAction.storeLongTerm:
        return 'LONG-TERM';
      case DecisionAction.storeTemporary:
        return 'TEMPORARY';
      case DecisionAction.updateMemory:
        return 'UPDATED';
      case DecisionAction.discard:
        return 'DISCARDED';
      case DecisionAction.askConfirmation:
        return 'CONFIRM';
    }
  }

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  Future<void> _enableHandsFree({bool persist = true}) async {
    final hasPermission = await PermissionService.requestHandsFreePermissions();
    if (!hasPermission) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Microphone permission is required for hands-free mode'),
            backgroundColor: AppColors.error,
          ),
        );
      }
      return;
    }

    if (persist) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('hands_free_enabled', true);
      } catch (_) {}
    }

    if (mounted) {
      setState(() => _isHandsFree = true);
    }

    final started = await _wakeWordService.startListening(
      onTriggered: () {
        if (mounted && (_state == HomeState.idle || _state == HomeState.result || _state == HomeState.recorded)) {
          _onMicTap(fromWakeWord: true);
        }
      },
    );
    if (!started && mounted) {
      final err = _wakeWordService.lastError ?? 'Failed to activate hands-free mode';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(err),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  void _toggleHandsFree() async {
    if (!_isHandsFree) {
      await _enableHandsFree(persist: true);
    } else {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('hands_free_enabled', false);
      } catch (_) {}
      setState(() => _isHandsFree = false);
      await _wakeWordService.stopListening();
    }
  }

  Widget _buildHandsFreeToggle() {
    return ValueListenableBuilder<bool>(
      valueListenable: _wakeWordService.isListeningNotifier,
      builder: (context, isListening, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: _wakeWordService.isTriggeredNotifier,
          builder: (context, isTriggered, _) {
            final activeColor = isTriggered ? AppColors.secondary : AppColors.primary;
            return GestureDetector(
              onTap: _toggleHandsFree,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: isListening
                      ? AppColors.primary.withValues(alpha: 0.12)
                      : AppColors.surfaceLight,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isListening ? activeColor : AppColors.border,
                    width: isListening ? 1.5 : 1,
                  ),
                  boxShadow: isTriggered
                      ? [
                          BoxShadow(
                            color: AppColors.secondary.withValues(alpha: 0.4),
                            blurRadius: 12,
                            spreadRadius: 2,
                          )
                        ]
                      : [],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isListening ? Iconsax.radar_2 : Iconsax.microphone_slash,
                      color: isListening ? activeColor : AppColors.textTertiary,
                      size: 16,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      isTriggered
                          ? 'Wake Word Detected!'
                          : (isListening
                              ? 'Hands-Free Active (${WakeWordService.labelForWakeWord(_wakeWordService.preferredWakeWord)})'
                              : 'Hands-Free Wake Word: Off (Tap to Enable)'),
                      style: TextStyle(
                        color: isListening ? activeColor : AppColors.textTertiary,
                        fontSize: 12,
                        fontWeight: isListening ? FontWeight.w600 : FontWeight.normal,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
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

            const SizedBox(height: 16),
            _buildHandsFreeToggle(),
            const SizedBox(height: 24),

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
              child: ValueListenableBuilder(
                valueListenable: _dbService.boxListenable,
                builder: (context, _, __) {
                  final savedMemoriesCount = _dbService.getSavedMemoriesCount();
                  final pendingTasksCount = _dbService.getPendingTasksCount();
                  return Row(
                    children: [
                      // Memories Card
                      Expanded(
                        child: GestureDetector(
                          onTap: () => widget.onNavigateToTab?.call(2),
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
                                  '$savedMemoriesCount ${AppStrings.memoriesSaved}',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(color: AppColors.textTertiary),
                                ),
                              ],
                            ),
                          ),
                        )
                            .animate()
                            .fadeIn(delay: 700.ms, duration: 500.ms)
                            .slideX(begin: -0.1, end: 0, duration: 500.ms),
                      ),
                      const SizedBox(width: 12),

                      // Reminders / Upcoming Tasks Card
                      Expanded(
                        child: GestureDetector(
                          onTap: () => widget.onNavigateToTab?.call(3),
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
                                  '$pendingTasksCount tasks pending',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(color: AppColors.textTertiary),
                                ),
                              ],
                            ),
                          ),
                        )
                            .animate()
                            .fadeIn(delay: 800.ms, duration: 500.ms)
                            .slideX(begin: 0.1, end: 0, duration: 500.ms),
                      ),
                    ],
                  );
                },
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
      case HomeState.analyzing:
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
      case HomeState.analyzing:
        return _buildAnalyzingState(context);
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
          'Downloading Resources',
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
          'One-time download',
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
                  _llmService.isModelReady ? 'AI & LLM Ready' : 'AI Ready',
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

  /// Analyzing state â€” LLM processing
  Widget _buildAnalyzingState(BuildContext context) {
    return Column(
      key: const ValueKey('analyzing'),
      children: [
        SizedBox(
          width: 28,
          height: 28,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: AppColors.primary,
          ),
        )
            .animate(onPlay: (c) => c.repeat())
            .shimmer(
              duration: 1500.ms,
              color: AppColors.primary.withValues(alpha: 0.3),
            ),
        const SizedBox(height: 12),
        Text(
          'Understanding Memory...',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: AppColors.primary,
                fontWeight: FontWeight.w600,
              ),
        ),
        const SizedBox(height: 4),
        Text(
          _statusMessage,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.textTertiary,
                fontStyle: FontStyle.italic,
              ),
        ),
      ],
    ).animate().fadeIn(duration: 300.ms);
  }

  /// Result state â€” shows structured memory or transcribed text
  Widget _buildResultState(BuildContext context) {
    return Column(
      key: const ValueKey('result'),
      children: [
        // Success header
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              _queryAnswer != null ? Iconsax.message_text : Iconsax.tick_circle,
              color: _queryAnswer != null ? AppColors.primary : AppColors.success,
              size: 18,
            ),
            const SizedBox(width: 8),
            Text(
              _queryAnswer != null ? 'MEMORA Answer' : 'Memory Captured',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: _queryAnswer != null ? AppColors.primary : AppColors.success,
                  ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Query Answer Card (Siri/Alexa style Q&A response)
        if (_queryAnswer != null) ...[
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
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppColors.primarySubtle,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'ANSWER',
                          style: TextStyle(
                            color: AppColors.primary,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Icon(Iconsax.voice_cricle, color: AppColors.primary, size: 16),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _queryAnswer!,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w600,
                          height: 1.4,
                        ),
                  ),
                  if (_transcribedText != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Asked: "$_transcribedText"',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppColors.textTertiary,
                            fontStyle: FontStyle.italic,
                          ),
                    ),
                  ],
                  if (_queryMatchedMemories.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Divider(color: AppColors.border),
                    const SizedBox(height: 8),
                    Text(
                      'Based on:',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppColors.textTertiary,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    const SizedBox(height: 6),
                    ..._queryMatchedMemories.map((m) => Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            '• ${m.summary}',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: AppColors.textSecondary,
                                ),
                          ),
                        )),
                  ],
                ],
              ),
            ),
          ),
        ] else if (_structuredMemory != null) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: GlassCard(
              glowColor: AppColors.primary,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: AppColors.primarySubtle,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              _structuredMemory!.type,
                              style: TextStyle(
                                color: AppColors.primary,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: _getDecisionColor(_structuredMemory!.decisionAction).withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: _getDecisionColor(_structuredMemory!.decisionAction).withValues(alpha: 0.4),
                                width: 0.8,
                              ),
                            ),
                            child: Text(
                              _getDecisionLabel(_structuredMemory!.decisionAction),
                              style: TextStyle(
                                color: _getDecisionColor(_structuredMemory!.decisionAction),
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Icon(
                        _structuredMemory!.isReminder ? Iconsax.clock : Iconsax.document_text,
                        color: _getDecisionColor(_structuredMemory!.decisionAction),
                        size: 16,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _structuredMemory!.title,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _structuredMemory!.summary,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: AppColors.textSecondary,
                          height: 1.4,
                        ),
                  ),
                  const SizedBox(height: 12),
                  // Assistant Voice Confirmation Quote
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.primary.withOpacity(0.2)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Iconsax.voice_cricle, color: AppColors.primary, size: 16),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '"' + _structuredMemory!.naturalSpokenResponse + '"',
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 12,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Voice-based Reminder Type Status (Temporary vs Permanent)
                  if (_structuredMemory!.decisionAction == DecisionAction.executeReminder &&
                      _structuredMemory!.needsNotifyMethodChoice) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.warning.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.warning.withValues(alpha: 0.35)),
                      ),
                      child: Row(
                        children: [
                          Icon(Iconsax.microphone, color: AppColors.warning, size: 16),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _isListeningForReminderMethod
                                  ? 'Listening... say "Temporary" or "Permanent" (defaults to Permanent in 4.5s)'
                                  : 'Saving reminder...',
                              style: TextStyle(
                                color: AppColors.warning,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  // Confirmation Action Buttons (Task 2: Interactive Choice)
                  if (_structuredMemory!.decisionAction == DecisionAction.askConfirmation) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.orangeAccent.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.35)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(
                                _isListeningForConfirmation ? Iconsax.microphone : Iconsax.message_question,
                                color: Colors.orangeAccent,
                                size: 16,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _isListeningForConfirmation
                                      ? 'Listening... say "Temporary", "Permanent", or "Not save":'
                                      : 'Choose how to handle this message:',
                                  style: const TextStyle(
                                    color: Colors.orangeAccent,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton.icon(
                                  onPressed: () => _resolveConfirmationChoice(
                                    _structuredMemory!,
                                    choice: 'permanent',
                                  ),
                                  icon: const Icon(Iconsax.archive_tick, size: 14),
                                  label: const Text('Permanent', style: TextStyle(fontSize: 11)),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.primary,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () => _resolveConfirmationChoice(
                                    _structuredMemory!,
                                    choice: 'temporary',
                                  ),
                                  icon: const Icon(Iconsax.timer_1, size: 14),
                                  label: const Text('Temporary', style: TextStyle(fontSize: 11)),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppColors.secondary,
                                    side: const BorderSide(color: AppColors.secondary),
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () => _resolveConfirmationChoice(
                                    _structuredMemory!,
                                    choice: 'discard',
                                  ),
                                  icon: const Icon(Iconsax.close_circle, size: 14),
                                  label: const Text("Don't Save", style: TextStyle(fontSize: 11)),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppColors.error,
                                    side: const BorderSide(color: AppColors.error),
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  // Tags
                  if (_structuredMemory!.tags.isNotEmpty) ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _structuredMemory!.tags.map((tag) {
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceLight,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Text(
                            '#$tag',
                            style: TextStyle(
                              color: AppColors.textTertiary,
                              fontSize: 11,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                  ],
                  const Divider(color: AppColors.border),
                  const SizedBox(height: 12),
                  Text(
                    'Transcript: "${_structuredMemory!.originalTranscript}"',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.textTertiary,
                          fontStyle: FontStyle.italic,
                        ),
                  ),
                ],
              ),
            ),
          ),
        ] else ...[
          // Fallback if LLM wasn't ready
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
        // Replay Voice Response button
        ValueListenableBuilder<bool>(
          valueListenable: _ttsService.isSpeakingNotifier,
          builder: (context, isSpeaking, _) {
            return GlassCard(
              borderRadius: 14,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              glowColor: isSpeaking ? AppColors.secondary : AppColors.primary,
              onTap: () {
                if (_structuredMemory != null) {
                  if (isSpeaking) {
                    _ttsService.stop();
                  } else {
                    _ttsService.speak(_structuredMemory!.naturalSpokenResponse);
                  }
                }
              },
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isSpeaking ? Iconsax.pause : Iconsax.volume_high,
                    color: isSpeaking ? AppColors.secondary : AppColors.primary,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    isSpeaking ? 'Speaking...' : 'Replay Voice',
                    style: TextStyle(
                      color: isSpeaking ? AppColors.secondary : AppColors.primary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(width: 12),

        // Play original recording button
        GlassCard(
          borderRadius: 14,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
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
                _isPlaying ? 'Stop' : 'Original',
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