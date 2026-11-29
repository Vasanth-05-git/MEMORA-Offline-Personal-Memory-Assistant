import 'dart:async';
import 'dart:io';
import 'package:whisper_cpp_flutter_plus/whisper_cpp_flutter_plus.dart';

/// AI Service for MEMORA â€” manages Whisper.cpp model lifecycle and transcription.
///
/// Handles:
/// - One-time model download (~75 MB tiny.en) via WhisperModelManager
/// - WhisperEngine initialization with the local model
/// - Transcription of WAV audio files to text
///
/// The model is stored in the app's support directory and persists
/// across app restarts, so the download only happens once.
class AiService {
  static final AiService _instance = AiService._internal();
  factory AiService() => _instance;
  AiService._internal();
  final WhisperModelManager _modelManager = WhisperModelManager();
  WhisperEngine? _engine;
  bool _isModelReady = false;
  bool _isDownloading = false;
  bool _isTranscribing = false;

  // Progress stream for UI updates during download
  final _downloadProgressController = StreamController<double>.broadcast();
  final _statusController = StreamController<String>.broadcast();

  /// Stream of download progress (0.0 to 1.0).
  Stream<double> get downloadProgress => _downloadProgressController.stream;

  /// Stream of status messages for UI display.
  Stream<String> get statusStream => _statusController.stream;

  /// Whether the AI model is ready for transcription.
  bool get isModelReady => _isModelReady;

  /// Whether the model is currently being downloaded.
  bool get isDownloading => _isDownloading;

  /// Whether transcription is in progress.
  bool get isTranscribing => _isTranscribing;

  /// Initialize the AI service.
  ///
  /// Checks if the model exists locally. If not, downloads it.
  /// Then loads the model into the WhisperEngine.
  Future<bool> initialize() async {
    try {
      // Check if model already exists in managed storage
      final existing = await _modelManager.find(WhisperModelCatalog.tinyEnglish.fileName);

      if (existing != null) {
        _statusController.add('Loading AI model...');
        await _initializeEngine(existing.path);
        return true;
      }

      // Model not found â€” need to download
      _statusController.add('Downloading AI model...');
      final downloaded = await _downloadModel();
      if (!downloaded) return false;

      // Find the freshly downloaded model
      final modelFile = await _modelManager.find(WhisperModelCatalog.tinyEnglish.fileName);
      if (modelFile == null) return false;

      _statusController.add('Loading AI model...');
      await _initializeEngine(modelFile.path);
      return true;
    } catch (e) {
      _statusController.add('AI initialization failed');
      _isModelReady = false;
      return false;
    }
  }

  /// Download the Whisper model using the built-in model manager.
  Future<bool> _downloadModel() async {
    try {
      _isDownloading = true;
      _downloadProgressController.add(0.0);

      final stream = _modelManager.downloadCatalogModel(
        WhisperModelCatalog.tinyEnglish,
      );

      await for (final progress in stream) {
        final fraction = progress.fraction;
        if (fraction != null) {
          _downloadProgressController.add(fraction);
        }
      }

      _isDownloading = false;
      _downloadProgressController.add(1.0);
      _statusController.add('Download complete');
      return true;
    } catch (e) {
      _isDownloading = false;
      _statusController.add('Download failed: check internet connection');
      return false;
    }
  }

  /// Initialize the WhisperEngine with the downloaded model.
  Future<void> _initializeEngine(String modelPath) async {
    _engine = await WhisperEngine.load(modelPath);
    _isModelReady = true;
    _statusController.add('AI ready');
  }

  /// Transcribe a WAV audio file to text.
  ///
  /// Takes the file path of a 16kHz mono WAV recorded by AudioService.
  /// Returns the transcribed text, or null if transcription fails.
  Future<String?> transcribe(String wavFilePath) async {
    if (_engine == null || !_isModelReady) {
      _statusController.add('AI not initialized');
      return null;
    }

    try {
      _isTranscribing = true;
      _statusController.add('Transcribing...');

      // Read the WAV file and convert to PCM samples
      final samples = await WhisperAudio.readWav(File(wavFilePath));

      // Run transcription with fast greedy decoding (bestOf=1 avoids 5x CPU overhead)
      final task = _engine!.transcribe(
        samples,
        options: const TranscribeOptions(
          language: 'en',
          strategy: WhisperSamplingStrategy.greedy,
          greedyBestOf: 1,
          temperature: 0.0,
          temperatureIncrement: 0.0,
          suppressBlank: true,
          suppressNonSpeechTokens: true,
          tokenTimestamps: false,
          noTimestamps: true,
        ),
      );

      final result = await task.result;
      final text = result.text.trim();

      _isTranscribing = false;
      _statusController.add('Transcription complete');

      return text.isEmpty ? null : text;
    } catch (e) {
      _isTranscribing = false;
      _statusController.add('Transcription failed');
      return null;
    }
  }

  /// Release all resources.
  Future<void> dispose() async {
    _engine?.dispose();
    _engine = null;
    _isModelReady = false;
    _modelManager.close();
    await _downloadProgressController.close();
    await _statusController.close();
  }
}
