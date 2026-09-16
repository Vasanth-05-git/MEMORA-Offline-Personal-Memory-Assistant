import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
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
/// This ensures Phase 3 (Whisper.cpp) can directly consume
/// the recorded audio without re-encoding.
class AudioService {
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
  /// Records to a temporary WAV file in Whisper-compatible format.
  Future<bool> startRecording() async {
    try {
      if (_isRecording) return true;

      // Check if recording is supported
      if (!await _recorder.hasPermission()) {
        return false;
      }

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
      );

      await _recorder.start(config, path: _lastRecordingPath!);

      _isRecording = true;
      _recordingStartTime = DateTime.now();
      _recordingStateController.add(true);

      // Start amplitude polling for waveform visualization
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
      if (!_isRecording) return _lastRecordingPath;

      _stopAmplitudePolling();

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

  /// Poll microphone amplitude for waveform visualization.
  void _startAmplitudePolling() {
    _amplitudeTimer = Timer.periodic(
      const Duration(milliseconds: 100),
      (_) async {
        try {
          final amplitude = await _recorder.getAmplitude();
          // Normalize dBFS to 0.0-1.0 range
          // Typical range: -60 dBFS (silence) to 0 dBFS (max)
          final normalized = ((amplitude.current + 60) / 60).clamp(0.0, 1.0);
          _amplitudeController.add(normalized);
        } catch (_) {
          _amplitudeController.add(0.0);
        }
      },
    );
  }

  void _stopAmplitudePolling() {
    _amplitudeTimer?.cancel();
    _amplitudeTimer = null;
  }

  /// Release all resources.
  Future<void> dispose() async {
    _stopAmplitudePolling();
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
