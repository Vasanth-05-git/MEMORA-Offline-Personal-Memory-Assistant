import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:piper_tts_plugin/piper_tts_plugin.dart';
import 'package:piper_tts_plugin/enums/piper_voice_pack.dart';

/// Service for offline neural text-to-speech using Piper TTS.
/// Completes the voice-to-voice loop: Speak -> Transcribe -> Analyze -> Speak Back.
class TtsService {
  static final TtsService _instance = TtsService._internal();
  factory TtsService() => _instance;
  TtsService._internal();
  final PiperTtsPlugin _tts = PiperTtsPlugin();
  final AudioPlayer _player = AudioPlayer();

  bool _isReady = false;
  bool _isInitializing = false;
  final ValueNotifier<bool> isSpeakingNotifier = ValueNotifier<bool>(false);

  bool get isReady => _isReady;
  bool get isSpeaking => isSpeakingNotifier.value;

  /// Clean text before feeding to Piper neural TTS
  /// Removes markdown formatting, quotes, and symbols so TTS sounds completely natural.
  static String cleanForSpeech(String input) {
    var text = input;
    // Remove markdown symbols (asterisks, hashtags, backticks, tildes, underscores)
    text = text.replaceAll(RegExp(r'[*#`~_]'), '');
    // Remove quotes and brackets
    text = text.replaceAll(RegExp(r'["â€œâ€â€˜â€™\[\]{}]'), '');
    // Replace multiple spaces or newlines with a single space
    text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return text;
  }

  /// Initialize Piper TTS with the Norman voice pack.
  Future<void> initialize() async {
    if (_isReady || _isInitializing) return;
    _isInitializing = true;

    try {
      // Load the Norman voice (clear, natural male voice)
      await _tts.loadViaVoicePack(PiperVoicePack.norman);
      _isReady = true;
      print('[TtsService] Piper TTS initialized with Norman voice.');
    } catch (e) {
      print('[TtsService] Failed to initialize Piper TTS: $e');
      _isReady = false;
    } finally {
      _isInitializing = false;
    }
  }

  /// Speak the given text using Piper TTS.
  /// Cleans the text first for smooth neural speech playback.
  Future<bool> speak(String text) async {
    final cleaned = cleanForSpeech(text);
    if (cleaned.isEmpty) return false;

    if (!_isReady) {
      print('[TtsService] TTS not ready, attempting to initialize...');
      await initialize();
      if (!_isReady) return false;
    }

    try {
      isSpeakingNotifier.value = true;

      // Generate a WAV file
      final dir = await getTemporaryDirectory();
      final outputPath = '${dir.path}/memora_tts_output.wav';

      final file = await _tts.synthesizeToFile(
        text: cleaned,
        outputPath: outputPath,
      );

      // Play the generated audio at a natural, comfortable speaking rate
      await _player.setFilePath(file.path);
      await _player.setSpeed(0.85);
      await _player.play();

      // Wait for playback to complete
      await _player.playerStateStream.firstWhere(
        (state) => state.processingState == ProcessingState.completed,
      );

      isSpeakingNotifier.value = false;
      return true;
    } catch (e) {
      print('[TtsService] Speech synthesis failed: $e');
      isSpeakingNotifier.value = false;
      return false;
    }
  }

  /// Stop any ongoing speech.
  Future<void> stop() async {
    await _player.stop();
    isSpeakingNotifier.value = false;
  }

  /// Dispose resources.
  void dispose() {
    _player.dispose();
    isSpeakingNotifier.dispose();
  }
}