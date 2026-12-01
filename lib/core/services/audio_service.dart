import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// Audio recording and playback service for MEMORA.
///
/// Records audio in Whisper-compatible format:
/// - 16kHz sample rate
/// - Mono channel
/// - 16-bit PCM WAV
///
/// Features an Adaptive Voice Activity Detector (VAD) that automatically
/// detects when the user finishes speaking and stops recording in hands-free mode.
class AudioService {
  static final AudioService _instance = AudioService._internal();
  factory AudioService() => _instance;
  AudioService._internal();

  final AudioRecorder _recorder = AudioRecorder();
  final AudioPlayer _player = AudioPlayer();

  bool _isRecording = false;
  bool _isPlaying = false;
  String? _lastRecordingPath;
  DateTime? _recordingStartTime;

  // Stream controllers
  final _recordingStateController = StreamController<bool>.broadcast();
  final _playbackStateController = StreamController<bool>.broadcast();
  final _amplitudeController = StreamController<double>.broadcast();
  Timer? _amplitudeTimer;
  Timer? _maxDurationTimer;
  Timer? _initialSilenceTimer;

  // VAD (Voice Activity Detection) state
  bool _autoStopEnabled = false;
  VoidCallback? _onAutoStop;
  bool _hasSpoken = false;
  int _consecutiveSpeechTicks = 0;
  int _consecutiveSilenceTicks = 0;
  int _initialSilenceTicks = 0;
  double _noiseFloor = 0.05;
  double _peakSpeechAmp = 0.0;
  int _calibrationTicks = 0;
  Duration _silenceDuration = const Duration(milliseconds: 450);
  Duration _maxRecordingDuration = const Duration(seconds: 15);
  Duration _initialSilenceDuration = const Duration(milliseconds: 2800);

  /// Stream of recording state changes (true = recording, false = stopped).
  Stream<bool> get recordingState => _recordingStateController.stream;

  /// Stream of playback state changes.
  Stream<bool> get playbackState => _playbackStateController.stream;

  /// Stream of amplitude values (0.0 to 1.0) for waveform visualization.
  Stream<double> get amplitudeStream => _amplitudeController.stream;

  /// Whether currently recording.
  bool get isRecording => _isRecording;

  /// Whether currently playing back.
  bool get isPlaying => _isPlaying;

  /// Path to the last recorded file.
  String? get lastRecordingPath => _lastRecordingPath;

  /// Duration of the current/last recording.
  Duration get recordingDuration {
    if (_recordingStartTime == null) return Duration.zero;
    if (_isRecording) {
      return DateTime.now().difference(_recordingStartTime!);
    }
    return _lastDuration;
  }

  Duration _lastDuration = Duration.zero;

  /// Start recording audio.
  ///
  /// Set [autoStopOnSilence] to true for hands-free mode to automatically
  /// trigger [onAutoStop] when speech finishes or max duration is reached.
  Future<bool> startRecording({
    bool autoStopOnSilence = true,
    VoidCallback? onAutoStop,
    Duration silenceDuration = const Duration(milliseconds: 450),
    Duration maxDuration = const Duration(seconds: 15),
    Duration initialSilenceDuration = const Duration(milliseconds: 2800),
  }) async {
    try {
      if (_isRecording) return true;

      // Check if recording is supported
      if (!await _recorder.hasPermission()) {
        return false;
      }

      _autoStopEnabled = autoStopOnSilence;
      _onAutoStop = onAutoStop;
      _silenceDuration = silenceDuration;
      _maxRecordingDuration = maxDuration;
      _initialSilenceDuration = initialSilenceDuration;
      _hasSpoken = false;
      _consecutiveSpeechTicks = 0;
      _consecutiveSilenceTicks = 0;
      _initialSilenceTicks = 0;
      _noiseFloor = 0.05;
      _peakSpeechAmp = 0.0;
      _calibrationTicks = 0;

      // Generate unique filename
      final dir = await getTemporaryDirectory();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      _lastRecordingPath = p.join(dir.path, 'memora_recording_$timestamp.wav');

      // Configure for Whisper compatibility:
      // 16kHz sample rate, mono, 16-bit PCM WAV
      const config = RecordConfig(
        encoder: AudioEncoder.wav,
        sampleRate: 16000,
        numChannels: 1,
        bitRate: 256000,
        autoGain: false,
        echoCancel: true,
        noiseSuppress: true,
      );

      await _recorder.start(config, path: _lastRecordingPath!);

      _isRecording = true;
      _recordingStartTime = DateTime.now();
      _recordingStateController.add(true);

      if (_autoStopEnabled) {
        // Independent safety timer: hard max limit
        _maxDurationTimer?.cancel();
        _maxDurationTimer = Timer(_maxRecordingDuration, () {
          if (_isRecording && _autoStopEnabled) {
            print('[AudioService:VAD] Safety timer: max recording duration (${_maxRecordingDuration.inSeconds}s) reached.');
            _triggerAutoStop();
          }
        });

        // Initial silence timer: auto-stop if no speech within [_initialSilenceDuration]
        _initialSilenceTimer?.cancel();
        _initialSilenceTimer = Timer(_initialSilenceDuration, () {
          if (_isRecording && _autoStopEnabled && !_hasSpoken) {
            print('[AudioService:VAD] Safety timer: no speech detected in first ${_initialSilenceDuration.inMilliseconds}ms.');
            _triggerAutoStop();
          }
        });
      }

      // Start amplitude polling & VAD
      _startAmplitudePolling();

      return true;
    } catch (e) {
      _isRecording = false;
      _recordingStateController.add(false);
      return false;
    }
  }

  /// Stop recording and return the file path.
  Future<String?> stopRecording() async {
    try {
      _autoStopEnabled = false;
      _onAutoStop = null;
      _stopAmplitudePolling();

      if (!_isRecording) return _lastRecordingPath;

      final path = await _recorder.stop();
      _isRecording = false;
      _lastDuration = DateTime.now().difference(_recordingStartTime!);
      _recordingStateController.add(false);

      return path ?? _lastRecordingPath;
    } catch (e) {
      _isRecording = false;
      _recordingStateController.add(false);
      return null;
    }
  }

  /// Play back the last recorded audio.
  Future<void> playRecording([String? path]) async {
    final filePath = path ?? _lastRecordingPath;
    if (filePath == null) return;

    try {
      await _player.play(DeviceFileSource(filePath));
      _isPlaying = true;
      _playbackStateController.add(true);

      // Listen for playback completion
      _player.onPlayerComplete.listen((_) {
        _isPlaying = false;
        _playbackStateController.add(false);
      });
    } catch (e) {
      _isPlaying = false;
      _playbackStateController.add(false);
    }
  }

  /// Stop audio playback.
  Future<void> stopPlayback() async {
    await _player.stop();
    _isPlaying = false;
    _playbackStateController.add(false);
  }

  /// Poll microphone amplitude for waveform visualization and VAD (50ms ticks).
  void _startAmplitudePolling() {
    _amplitudeTimer?.cancel();
    _amplitudeTimer = Timer.periodic(
      const Duration(milliseconds: 50),
      (_) async {
        try {
          if (!_isRecording) return;

          final amplitude = await _recorder.getAmplitude();
          double ampVal = amplitude.current;
          if (ampVal.isNaN || ampVal.isInfinite || ampVal < -60.0) {
            ampVal = -60.0;
          }
          // Normalize dBFS (-60 to 0) to 0.0-1.0 range
          final normalized = ((ampVal + 60.0) / 60.0).clamp(0.0, 1.0);
          _amplitudeController.add(normalized);

          if (_autoStopEnabled && _isRecording) {
            _processVAD(normalized);
          }
        } catch (e) {
          _amplitudeController.add(0.0);
          if (_autoStopEnabled && _isRecording) {
            _processVAD(0.0);
          }
        }
      },
    );
  }

  /// Voice Activity Detection state machine (50ms ticks):
  /// 1. Calibrates baseline ambient noise in first 250ms (5 ticks, capped at 0.35).
  /// 2. Requires 3 consecutive speech ticks (150ms) so wake-word/mic clicks never trigger early stop.
  /// 3. Tracks peak speech amplitude and triggers auto-stop immediately after [silenceDuration] of quiet.
  /// 4. Auto-stops if no speech occurs within [_initialSilenceDuration] (2.8s default) or max duration.
  void _processVAD(double amp) {
    final duration = recordingDuration;

    // 1. Hard maximum limit cap check
    if (duration >= _maxRecordingDuration) {
      print('[AudioService:VAD] Max duration (${_maxRecordingDuration.inSeconds}s) reached in VAD loop. Auto-stopping.');
      _triggerAutoStop();
      return;
    }

    // 2. Calibrate ambient noise floor & let wake-word tail settle during first 250ms (5 ticks at 50ms)
    if (_calibrationTicks < 5) {
      _calibrationTicks++;
      if (amp > _noiseFloor && amp < 0.35) {
        _noiseFloor = amp;
      }
      return;
    }

    // 3. Dynamic speech & silence thresholds
    final startThreshold = (_noiseFloor + 0.14).clamp(0.20, 0.50);
    final baseSustain = (_noiseFloor + 0.08).clamp(0.16, 0.42);
    final peakRelative = (_peakSpeechAmp * 0.42).clamp(0.16, 0.48);
    final sustainThreshold = _peakSpeechAmp > 0.35
        ? (baseSustain > peakRelative ? baseSustain : peakRelative)
        : baseSustain;
    final activeThreshold = _hasSpoken ? sustainThreshold : startThreshold;

    if (amp >= activeThreshold) {
      // Sustained speech check before marking _hasSpoken = true (prevents 1-tick transient false start)
      _consecutiveSpeechTicks++;
      if (amp > _peakSpeechAmp) {
        _peakSpeechAmp = amp;
      }
      if (!_hasSpoken && _consecutiveSpeechTicks >= 3) {
        print('[AudioService:VAD] Speech started! (amp: ${amp.toStringAsFixed(2)} >= thresh: ${activeThreshold.toStringAsFixed(2)})');
        _hasSpoken = true;
        _initialSilenceTimer?.cancel();
        _initialSilenceTimer = null;
      }
      _consecutiveSilenceTicks = 0; // Reset trailing silence counter
    } else {
      _consecutiveSpeechTicks = 0;
      if (_hasSpoken) {
        // User was speaking and is now silent
        _consecutiveSilenceTicks++;
        final requiredSilenceTicks = (_silenceDuration.inMilliseconds / 50).round();
        if (_consecutiveSilenceTicks >= requiredSilenceTicks && duration.inMilliseconds >= 500) {
          print('[AudioService:VAD] Speech ended! Silence detected for ${_silenceDuration.inMilliseconds}ms. Auto-stopping.');
          _triggerAutoStop();
          return;
        }
      } else {
        // Adapt noise floor slightly while waiting if quiet ambient hum is present
        if (amp < 0.32) {
          _noiseFloor = (_noiseFloor * 0.85) + (amp * 0.15);
        }
        // User hasn't spoken yet
        _initialSilenceTicks++;
        final maxInitialTicks = (_initialSilenceDuration.inMilliseconds / 50).round();
        if (_initialSilenceTicks >= maxInitialTicks) {
          print('[AudioService:VAD] No speech detected after ${_initialSilenceDuration.inMilliseconds}ms in VAD loop. Auto-stopping.');
          _triggerAutoStop();
          return;
        }
      }
    }
  }

  void _triggerAutoStop() {
    if (!_isRecording || !_autoStopEnabled) return;
    print('[AudioService:VAD] >>> Auto-stop triggered! hasSpoken: $_hasSpoken, duration: ${recordingDuration.inSeconds}s');
    _autoStopEnabled = false;
    _stopAmplitudePolling();
    _onAutoStop?.call();
  }

  void _stopAmplitudePolling() {
    _amplitudeTimer?.cancel();
    _amplitudeTimer = null;
    _maxDurationTimer?.cancel();
    _maxDurationTimer = null;
    _initialSilenceTimer?.cancel();
    _initialSilenceTimer = null;
  }

  /// Release all resources.
  Future<void> dispose() async {
    _stopAmplitudePolling();
    _autoStopEnabled = false;
    _onAutoStop = null;
    if (_isRecording) {
      await _recorder.stop();
    }
    await _player.dispose();
    _recorder.dispose();
    await _recordingStateController.close();
    await _playbackStateController.close();
    await _amplitudeController.close();
  }
}
