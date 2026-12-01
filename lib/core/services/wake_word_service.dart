import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:open_wake_word/open_wake_word.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'hands_free_platform_service.dart';
import 'permission_service.dart';

/// Wake Word Service for MEMORA
///
/// Continuous offline wake-word detection using OpenWakeWord (ONNX Runtime).
/// Listens for the wake words "Hey Jarvis" and "Alexa" to activate hands-free mode.
///
/// Features:
///  - Android Foreground Service + WakeLock to continue listening with screen off.
///  - Automatic screen turn-on and lock screen bypass on wake word detection.
///  - 1.2s initial warmup grace period to ignore microphone startup pops/clicks.
///  - Flushes any stale activations or probability scores before starting.
///  - Dual-model support: recognizes both "Hey Jarvis" and "Alexa".
class WakeWordService {
  static final WakeWordService _instance = WakeWordService._internal();
  factory WakeWordService() => _instance;
  WakeWordService._internal();

  final AudioRecorder _recorder = AudioRecorder();
  StreamSubscription<Uint8List>? _streamSub;
  Timer? _pollingTimer;

  bool _isInitialized = false;
  bool _isListening = false;
  String? _lastError;
  String _preferredWakeWord = 'both'; // 'hey_jarvis', 'alexa', 'both'

  static const String _prefKey = 'preferred_wake_word';

  // Threshold to trigger when prob spikes on real wake words (0.60)
  static const double _triggerThreshold = 0.60;

  final ValueNotifier<bool> isListeningNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isTriggeredNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<double> scoreNotifier = ValueNotifier<double>(0.0);

  bool get isListening => _isListening;
  bool get isInitialized => _isInitialized;
  String? get lastError => _lastError;
  String get preferredWakeWord => _preferredWakeWord;

  static String labelForWakeWord(String key) {
    switch (key) {
      case 'hey_jarvis':
        return 'Hey Jarvis';
      case 'alexa':
        return 'Alexa';
      case 'hey_mycroft':
        return 'Hey Mycroft';
      case 'hey_rhasspy':
        return 'Hey Rhasspy';
      case 'all':
      case 'both':
      default:
        return 'All Wake Words';
    }
  }

  List<String> _modelPathsFor(String key) {
    switch (key) {
      case 'hey_jarvis':
        return const ['assets/models/hey_jarvis.onnx'];
      case 'alexa':
        return const ['assets/models/alexa.onnx'];
      case 'hey_mycroft':
        return const ['assets/models/hey_mycroft.onnx'];
      case 'hey_rhasspy':
        return const ['assets/models/hey_rhasspy.onnx'];
      case 'all':
      case 'both':
      default:
        return const [
          'assets/models/hey_jarvis.onnx',
          'assets/models/alexa.onnx',
          'assets/models/hey_mycroft.onnx',
          'assets/models/hey_rhasspy.onnx',
        ];
    }
  }

  Future<String> loadPreferredWakeWord() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _preferredWakeWord = prefs.getString(_prefKey) ?? 'all';
    } catch (_) {}
    return _preferredWakeWord;
  }

  Future<void> setPreferredWakeWord(String key) async {
    const validKeys = {'hey_jarvis', 'alexa', 'hey_mycroft', 'hey_rhasspy', 'all', 'both'};
    if (!validKeys.contains(key)) return;
    final wasListening = _isListening;
    final savedCallback = onWakeWordDetected;

    _preferredWakeWord = key;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, key);
    } catch (_) {}

    if (wasListening) {
      await stopListening(stopForeground: false);
    }
    if (_isInitialized) {
      try {
        OpenWakeWord.destroy();
      } catch (_) {}
      _isInitialized = false;
    }

    await initialize();
    if (wasListening && savedCallback != null) {
      await startListening(onTriggered: savedCallback);
    }
  }

  VoidCallback? onWakeWordDetected;

  /// Ensure all ONNX model assets are extracted and valid on device storage
  Future<bool> _ensureModelsExtracted() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final models = {
        'assets/models/melspectrogram.onnx': 1000000,
        'assets/models/embedding_model.onnx': 1200000,
        'assets/models/hey_jarvis.onnx': 1100000,
        'assets/models/alexa.onnx': 800000,
        'assets/models/hey_mycroft.onnx': 800000,
        'assets/models/hey_rhasspy.onnx': 180000,
      };

      for (final entry in models.entries) {
        final filename = entry.key.split('/').last;
        final f = File('${dir.path}/$filename');
        bool needsExtract = true;
        if (await f.exists()) {
          final len = await f.length();
          if (len >= entry.value) {
            needsExtract = false;
          } else {
            print('[WakeWordService] Incomplete model $filename ($len bytes). Re-extracting...');
            await f.delete();
          }
        }

        if (needsExtract) {
          print('[WakeWordService] Extracting ${entry.key}...');
          final byteData = await rootBundle.load(entry.key);
          final bytes = byteData.buffer.asUint8List(
            byteData.offsetInBytes,
            byteData.lengthInBytes,
          );
          await f.writeAsBytes(bytes, flush: true);
          print('[WakeWordService] Successfully extracted $filename (${bytes.length} bytes)');
        }
      }
      return true;
    } catch (e) {
      print('[WakeWordService] Error ensuring models extracted: $e');
      _lastError = 'Model asset extraction failed: $e';
      return false;
    }
  }

  /// Initialize the OpenWakeWord engine with bundled assets
  Future<bool> initialize() async {
    if (_isInitialized) return true;

    try {
      _lastError = null;
      print('[WakeWordService] Ensuring models are extracted and intact...');
      final extracted = await _ensureModelsExtracted();
      if (!extracted) return false;

      await loadPreferredWakeWord();
      final selectedModels = _modelPathsFor(_preferredWakeWord);
      print('[WakeWordService] Initializing OpenWakeWord native engine with: $selectedModels');
      final success = await OpenWakeWord.init(
        melModelAssetPath: 'assets/models/melspectrogram.onnx',
        embModelAssetPath: 'assets/models/embedding_model.onnx',
        wwModelAssetPaths: selectedModels,
      );

      _isInitialized = success;
      print('[WakeWordService] OpenWakeWord init result: $success');
      if (!success) {
        _lastError = 'Wake word ONNX engine initialization returned failure';
      }
      return success;
    } catch (e) {
      print('[WakeWordService] Failed to initialize OpenWakeWord: $e');
      _lastError = 'Engine error: $e';
      _isInitialized = false;
      return false;
    }
  }

  /// Start continuous background listening for wake word
  Future<bool> startListening({VoidCallback? onTriggered}) async {
    if (_isListening) return true;

    _lastError = null;

    // 1. Check & Request Permissions using PermissionService
    final hasPermissions = await PermissionService.requestHandsFreePermissions();
    if (!hasPermissions) {
      _lastError = 'Microphone permission required for hands-free mode';
      print('[WakeWordService] $_lastError');
      return false;
    }

    // 2. Initialize engine if not already done
    if (!_isInitialized) {
      final initialized = await initialize();
      if (!initialized) {
        _lastError ??= 'Failed to initialize wake word engine';
        return false;
      }
    }

    try {
      onWakeWordDetected = onTriggered;

      // 3. Start Android Foreground Service to maintain CPU & mic access when phone screen turns off
      await HandsFreePlatformService.startForegroundService();
        await HandsFreePlatformService.requestIgnoreBatteryOptimizations();

      // 4. Audio stream config: 16kHz PCM 16-bit mono
      const config = RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
      );

      final stream = await _recorder.startStream(config);
      _isListening = true;
      isListeningNotifier.value = true;
      print('[WakeWordService] Audio stream active. Listening for "Hey Jarvis" or "Alexa"...');

      // 5. Stream audio chunks into OpenWakeWord C++ engine
      _streamSub = stream.listen(
        (Uint8List bytes) {
          if (!_isListening) return;

          try {
            // Convert raw PCM bytes (little-endian 16-bit) to Int16List safely
            final int16List = Int16List(bytes.length ~/ 2);
            final byteData = ByteData.sublistView(bytes);
            for (int i = 0; i < int16List.length; i++) {
              int16List[i] = byteData.getInt16(i * 2, Endian.little);
            }

            OpenWakeWord.processAudio(int16List);
          } catch (e) {
            print('[WakeWordService] Audio processing error: $e');
          }
        },
        onError: (err) {
          print('[WakeWordService] Microphone stream error: $err');
          _lastError = 'Audio stream error: $err';
          stopListening();
        },
      );

      // Flush any residual states from prior sessions
      OpenWakeWord.getProbability();
      OpenWakeWord.isActivated();

      final listenStartTime = DateTime.now();

      // 6. Poll OpenWakeWord detection state periodically (every 80ms)
      _pollingTimer?.cancel();
      _pollingTimer = Timer.periodic(const Duration(milliseconds: 80), (timer) {
        if (!_isListening || !_isInitialized) return;

        try {
          final prob = OpenWakeWord.getProbability();
          final activated = OpenWakeWord.isActivated();

          scoreNotifier.value = prob;

          // Warmup grace period (1.2 seconds): ignore initial microphone open transients/clicks
          if (DateTime.now().difference(listenStartTime).inMilliseconds < 1200) {
            return;
          }

          if (activated || prob >= _triggerThreshold) {
            print('[WakeWordService] >>> WAKE WORD DETECTED! Prob: $prob, Activated: $activated');
            _handleWakeWordDetected();
          }
        } catch (e) {
          print('[WakeWordService] Polling error: $e');
        }
      });

      return true;
    } catch (e) {
      print('[WakeWordService] startListening error: $e');
      _lastError = 'Microphone start error: $e';
      _isListening = false;
      isListeningNotifier.value = false;
      return false;
    }
  }

  void _handleWakeWordDetected() async {
    // 1. Wake up device screen and show over lock screen
    await HandsFreePlatformService.wakeUpScreen();

    // 2. Temporarily pause wake word listener so recorder is released for voice query
    // Keep foreground service alive so microphone remains privileged in background
    await stopListening(stopForeground: false);

    isTriggeredNotifier.value = true;
    HapticFeedback.heavyImpact();

    onWakeWordDetected?.call();

    Future.delayed(const Duration(seconds: 2), () {
      isTriggeredNotifier.value = false;
    });
  }

  /// Stop listening for wake word.
  /// Set [stopForeground] to false when pausing temporarily for voice recording.
  Future<void> stopListening({bool stopForeground = true}) async {
    _isListening = false;
    isListeningNotifier.value = false;

    _pollingTimer?.cancel();
    _pollingTimer = null;

    try {
      await _streamSub?.cancel();
      _streamSub = null;
    } catch (e) {
      print('[WakeWordService] Error cancelling stream: $e');
    }

    try {
      if (await _recorder.isRecording()) {
        await _recorder.stop();
      }
    } catch (e) {
      print('[WakeWordService] Error stopping recorder: $e');
    }

    if (stopForeground) {
      await HandsFreePlatformService.stopForegroundService();
    }

    print('[WakeWordService] Stopped listening.');
  }

  /// Clean up all resources
  void dispose() {
    stopListening(stopForeground: true);
    OpenWakeWord.destroy();
    isListeningNotifier.dispose();
    isTriggeredNotifier.dispose();
    scoreNotifier.dispose();
  }
}

