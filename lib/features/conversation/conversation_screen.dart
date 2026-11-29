import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_colors.dart';
import '../../core/models/memory.dart';
import '../../core/services/audio_service.dart';
import '../../core/services/ai_service.dart';
import '../../core/services/llm_service.dart';
import '../../core/services/database_service.dart';
import '../../core/services/tts_service.dart';
import '../../core/services/wake_word_service.dart';
import '../../core/services/permission_service.dart';
import '../../core/widgets/glass_card.dart';

class ChatMessage {
  final String id;
  final String text;
  final bool isUser;
  final DateTime timestamp;
  final bool isVoice;

  ChatMessage({
    required this.id,
    required this.text,
    required this.isUser,
    required this.timestamp,
    this.isVoice = false,
  });
}

/// MEMORA Conversation Screen â€” "Ask MEMORA"
///
/// Offline Voice-to-Voice and Text Q&A with your personal memory bank.
/// Uses Local RAG: Retrieves memories from Hive, passes context to Qwen 0.5B,
/// and synthesizes natural speech answers with Piper TTS.
class ConversationScreen extends StatefulWidget {
  const ConversationScreen({super.key});

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final AudioService _audioService = AudioService();
  final AiService _aiService = AiService();
  final LlmService _llmService = LlmService();
  final DatabaseService _dbService = DatabaseService();
  final TtsService _ttsService = TtsService();
  final WakeWordService _wakeWordService = WakeWordService();
  bool _isHandsFreeChat = false;

  final List<ChatMessage> _messages = [];
  bool _isProcessing = false;
  bool _isRecordingVoice = false;
  String _statusText = '';
  String? _currentlySpeakingId;

  final List<String> _suggestions = [
    'What do I need to buy?',
    'What are my reminders?',
    'What was my last idea?',
    'Summarize my memories',
  ];

  @override
  void initState() {
    super.initState();
    // Warm up services if not already initialized
    _llmService.initialize();
    _aiService.initialize();
    _ttsService.initialize();
  }

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    _ttsService.stop();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  /// Handle submitting a question (from text or voice)
  Future<void> _submitQuery(String query, {bool isVoice = false}) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty || _isProcessing) return;

    _textController.clear();
    FocusScope.of(context).unfocus();

    final userMsg = ChatMessage(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      text: cleanQuery,
      isUser: true,
      timestamp: DateTime.now(),
      isVoice: isVoice,
    );

    setState(() {
      _messages.add(userMsg);
      _isProcessing = true;
      _statusText = 'Searching memories...';
    });
    _scrollToBottom();

    // 1. Fetch relevant memories (Local RAG - limit to top 5)
    List<Memory> contextMemories = _dbService.searchMemories(cleanQuery);
    if (contextMemories.isEmpty) {
      contextMemories = _dbService.getAllMemories().take(5).toList();
    } else {
      contextMemories = contextMemories.take(5).toList();
    }

    // 2. Query Qwen 0.5B with retrieved memories as context
    setState(() => _statusText = 'Reasoning with Qwen...');
    final answer = await _llmService.answerQuery(
      query: cleanQuery,
      memories: contextMemories,
    );

    final assistantMsgId = (DateTime.now().millisecondsSinceEpoch + 1).toString();
    final assistantMsg = ChatMessage(
      id: assistantMsgId,
      text: answer,
      isUser: false,
      timestamp: DateTime.now(),
    );

    if (mounted) {
      setState(() {
        _messages.add(assistantMsg);
        _isProcessing = false;
        _statusText = '';
        _currentlySpeakingId = assistantMsgId;
      });
      _scrollToBottom();

      // 3. Automatically speak answer using Piper TTS
      await _ttsService.speak(answer);
      if (mounted) {
        setState(() {
          if (_currentlySpeakingId == assistantMsgId) {
            _currentlySpeakingId = null;
          }
        });
      }
    }
  }

  /// Toggle push-to-talk voice query
  Future<void> _toggleVoiceRecording() async {
    if (_isProcessing) return;

    if (!_isRecordingVoice) {
      // Stop any active TTS
      await _ttsService.stop();
      final started = await _audioService.startRecording(
        autoStopOnSilence: true,
        silenceDuration: const Duration(milliseconds: 450),
        maxDuration: const Duration(seconds: 15),
        onAutoStop: () {
          if (mounted && _isRecordingVoice) {
            print('[ConversationScreen] VAD requested auto-stop.');
            _toggleVoiceRecording();
          }
        },
      );
      if (started) {
        setState(() {
          _isRecordingVoice = true;
          _statusText = 'Listening to your question...';
        });
      }
    } else {
      // Stop recording
      setState(() {
        _isRecordingVoice = false;
        _statusText = 'Transcribing voice...';
      });

      final path = await _audioService.stopRecording();
      if (path != null) {
        final text = await _aiService.transcribe(path);
        if (text != null && text.trim().isNotEmpty) {
          await _submitQuery(text, isVoice: true);
        } else {
          setState(() {
            _statusText = 'Could not understand voice. Please try again.';
          });
          Future.delayed(const Duration(seconds: 3), () {
            if (mounted && _statusText.contains('Could not understand')) {
              setState(() => _statusText = '');
            }
          });
        }
      }
    }
  }

  void _toggleHandsFreeChat() async {
    if (!_isHandsFreeChat) {
      final hasPermission = await PermissionService.requestMicrophonePermission();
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

      setState(() => _isHandsFreeChat = true);

      final started = await _wakeWordService.startListening(
        onTriggered: () {
          if (mounted && !_isRecordingVoice && !_isProcessing) {
            _toggleVoiceRecording();
          }
        },
      );
      if (!started && mounted) {
        setState(() => _isHandsFreeChat = false);
        final err = _wakeWordService.lastError ?? 'Failed to activate hands-free mode';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(err),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } else {
      setState(() => _isHandsFreeChat = false);
      await _wakeWordService.stopListening();
    }
  }

  void _clearChat() {
    _ttsService.stop();
    setState(() {
      _messages.clear();
      _currentlySpeakingId = null;
      _statusText = '';
    });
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
        child: Column(
          children: [
            _buildHeader(),
            Expanded(
              child: _messages.isEmpty ? _buildEmptyState() : _buildMessageList(),
            ),
            if (_statusText.isNotEmpty) _buildStatusIndicator(),
            _buildInputBar(),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 16, 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.primarySubtle,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Iconsax.message, color: AppColors.primary, size: 20),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Ask MEMORA',
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.success,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Offline Memory Intelligence',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: AppColors.textTertiary,
                              fontSize: 11,
                            ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: _wakeWordService.isListeningNotifier,
                builder: (context, isListening, _) {
                  return IconButton(
                    icon: Icon(
                      isListening ? Iconsax.radar_2 : Iconsax.microphone_slash,
                      color: isListening ? AppColors.primary : AppColors.textTertiary,
                      size: 20,
                    ),
                    onPressed: _toggleHandsFreeChat,
                    tooltip: isListening ? 'Hands-Free Active' : 'Enable Hands-Free',
                  );
                },
              ),
              if (_messages.isNotEmpty)
                IconButton(
                  icon: const Icon(Iconsax.trash, color: AppColors.textTertiary, size: 20),
                  onPressed: _clearChat,
                  tooltip: 'Clear conversation',
                ),
            ],
          ),
        ],
      ),
    ).animate().fadeIn(duration: 300.ms);
  }

  Widget _buildEmptyState() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.primarySubtle,
                border: Border.all(color: AppColors.primary.withOpacity(0.2), width: 1.5),
              ),
              child: const Icon(
                Iconsax.cpu_charge,
                color: AppColors.primary,
                size: 44,
              ),
            ).animate().scale(duration: 400.ms, curve: Curves.easeOutBack),
            const SizedBox(height: 18),
            Text(
              'Query Your Second Brain',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              'Ask anything about your saved memories, notes, or ideas using voice or text.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
            ),
            const SizedBox(height: 28),

            // Suggestion chips
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Try asking:',
                style: TextStyle(
                  color: AppColors.textTertiary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _suggestions.map((s) {
                return GestureDetector(
                  onTap: () => _submitQuery(s),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceLight,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Iconsax.magic_star, color: AppColors.primary, size: 14),
                        const SizedBox(width: 8),
                        Text(
                          s,
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageList() {
    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      itemCount: _messages.length,
      itemBuilder: (context, index) {
        final msg = _messages[index];
        return _buildMessageBubble(msg);
      },
    );
  }

  Widget _buildMessageBubble(ChatMessage msg) {
    final isUser = msg.isUser;
    final isSpeaking = _currentlySpeakingId == msg.id;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isUser) ...[
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.primarySubtle,
                border: Border.all(color: AppColors.primary.withOpacity(0.3)),
              ),
              child: const Icon(Iconsax.cpu_charge, color: AppColors.primary, size: 16),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Container(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * 0.78,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: isUser ? AppColors.secondary.withOpacity(0.18) : AppColors.surfaceLight,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(16),
                  topRight: const Radius.circular(16),
                  bottomLeft: isUser ? const Radius.circular(16) : const Radius.circular(4),
                  bottomRight: isUser ? const Radius.circular(4) : const Radius.circular(16),
                ),
                border: Border.all(
                  color: isUser
                      ? AppColors.secondary.withOpacity(0.35)
                      : (isSpeaking ? AppColors.primary : AppColors.border),
                  width: isSpeaking ? 1.5 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        isUser ? 'You' : 'MEMORA',
                        style: TextStyle(
                          color: isUser ? AppColors.secondary : AppColors.primary,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (msg.isVoice) ...[
                        const SizedBox(width: 4),
                        const Icon(Iconsax.microphone, color: AppColors.textTertiary, size: 12),
                      ],
                      const SizedBox(width: 8),
                      Text(
                        DateFormat('h:mm a').format(msg.timestamp),
                        style: TextStyle(
                          color: AppColors.textTertiary,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    msg.text,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 14,
                      height: 1.45,
                    ),
                  ),
                  if (!isUser) ...[
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        GestureDetector(
                          onTap: () async {
                            if (isSpeaking) {
                              await _ttsService.stop();
                              setState(() => _currentlySpeakingId = null);
                            } else {
                              setState(() => _currentlySpeakingId = msg.id);
                              await _ttsService.speak(msg.text);
                              if (mounted && _currentlySpeakingId == msg.id) {
                                setState(() => _currentlySpeakingId = null);
                              }
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: isSpeaking ? AppColors.primarySubtle : Colors.transparent,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  isSpeaking ? Iconsax.pause : Iconsax.volume_high,
                                  color: isSpeaking ? AppColors.primary : AppColors.textTertiary,
                                  size: 14,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  isSpeaking ? 'Speaking...' : 'Listen',
                                  style: TextStyle(
                                    color: isSpeaking ? AppColors.primary : AppColors.textTertiary,
                                    fontSize: 11,
                                    fontWeight: isSpeaking ? FontWeight.w600 : FontWeight.normal,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (isUser) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.secondary.withOpacity(0.15),
                border: Border.all(color: AppColors.secondary.withOpacity(0.3)),
              ),
              child: const Icon(Iconsax.user, color: AppColors.secondary, size: 16),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStatusIndicator() {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primary.withOpacity(0.2)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            _statusText,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInputBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: GlassCard(
        borderRadius: 28,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _textController,
                style: const TextStyle(color: AppColors.textPrimary, fontSize: 14),
                decoration: InputDecoration(
                  hintText: _isRecordingVoice ? 'Listening...' : 'Ask MEMORA anything...',
                  hintStyle: TextStyle(
                    color: _isRecordingVoice ? AppColors.error : AppColors.textTertiary,
                    fontSize: 14,
                  ),
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                ),
                onSubmitted: (val) => _submitQuery(val),
              ),
            ),

            // Send Text Button
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _textController,
              builder: (context, val, _) {
                final hasText = val.text.trim().isNotEmpty;
                if (!hasText) return const SizedBox.shrink();

                return GestureDetector(
                  onTap: () => _submitQuery(_textController.text),
                  child: Container(
                    margin: const EdgeInsets.only(right: 6),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.primarySubtle,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Iconsax.send_1, color: AppColors.primary, size: 20),
                  ),
                );
              },
            ),

            // Push-to-Talk Mic Button
            GestureDetector(
              onTap: _toggleVoiceRecording,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _isRecordingVoice ? AppColors.error : AppColors.primarySubtle,
                  boxShadow: _isRecordingVoice
                      ? [
                          BoxShadow(
                            color: AppColors.error.withOpacity(0.5),
                            blurRadius: 12,
                            spreadRadius: 2,
                          )
                        ]
                      : [],
                ),
                child: Icon(
                  _isRecordingVoice ? Iconsax.stop : Iconsax.microphone,
                  color: _isRecordingVoice ? Colors.white : AppColors.primary,
                  size: 20,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}