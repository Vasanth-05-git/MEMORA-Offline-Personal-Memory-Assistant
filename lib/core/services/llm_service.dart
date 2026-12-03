import 'dart:async';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:flutter_llama/flutter_llama.dart';

import '../models/memory.dart';
import 'database_service.dart';

class LlmService {
  static final LlmService _instance = LlmService._internal();
  factory LlmService() => _instance;
  LlmService._internal();
  static const String _modelFileName = 'qwen2.5-0.5b-instruct-q4_k_m.gguf';
  static const String _legacyModelFileName = 'qwen1_5-0_5b-chat-q4_k_m.gguf';
  static const String _modelUrl =
      'https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/main/qwen2.5-0.5b-instruct-q4_k_m.gguf';

  bool _isModelReady = false;
  bool _isDownloading = false;
  bool _isAnalyzing = false;
  String _loadedModelLabel = 'Qwen 2.5 (0.5B Q4_K_M)';

  final _downloadProgressController = StreamController<double>.broadcast();
  final _statusController = StreamController<String>.broadcast();

  Stream<double> get downloadProgress => _downloadProgressController.stream;
  Stream<String> get statusStream => _statusController.stream;
  bool get isModelReady => _isModelReady;
  bool get isDownloading => _isDownloading;
  bool get isAnalyzing => _isAnalyzing;
  String get activeModelLabel => _loadedModelLabel;

  Future<String> get _modelPath async {
    final dir = await getApplicationDocumentsDirectory();
    return p.join(dir.path, _modelFileName);
  }

  Future<String> get _legacyModelPath async {
    final dir = await getApplicationDocumentsDirectory();
    return p.join(dir.path, _legacyModelFileName);
  }

  Future<bool> initialize() async {
    try {
      final modelPath = await _modelPath;
      final modelFile = File(modelPath);

      if (await modelFile.exists()) {
        final fileSize = await modelFile.length();
        if (fileSize > 350 * 1024 * 1024) {
          _loadedModelLabel = 'Qwen 2.5 (0.5B Q4_K_M)';
          _statusController.add('Loading Qwen 2.5 Language Model...');
          await _initializeEngine(modelPath);
          return true;
        } else {
          print('Model file is too small ($fileSize bytes). Deleting corrupted file.');
          await modelFile.delete();
        }
      }

      // If an earlier Qwen 1.5 GGUF is already cached offline, load it without forcing re-download
      final legacyPath = await _legacyModelPath;
      final legacyFile = File(legacyPath);
      if (await legacyFile.exists() && await legacyFile.length() > 350 * 1024 * 1024) {
        _loadedModelLabel = 'Qwen 1.5 (0.5B Q4_K_M cached)';
        _statusController.add('Loading cached Language Model...');
        await _initializeEngine(legacyPath);
        return true;
      }

      _statusController.add('Downloading Qwen 2.5 Language Model...');
      final downloaded = await _downloadModel(modelPath);
      if (!downloaded) return false;

      _loadedModelLabel = 'Qwen 2.5 (0.5B Q4_K_M)';
      _statusController.add('Loading Qwen 2.5 Language Model...');
      await _initializeEngine(modelPath);
      return true;
    } catch (e) {
      _statusController.add('LLM initialization failed');
      _isModelReady = false;
      return false;
    }
  }

  Future<bool> _downloadModel(String savePath) async {
    try {
      _isDownloading = true;
      _downloadProgressController.add(0.0);

      final request = http.Request('GET', Uri.parse(_modelUrl));
      final response = await http.Client().send(request);

      if (response.statusCode != 200) {
        _statusController.add('LLM Download failed');
        _isDownloading = false;
        return false;
      }

      final contentLength = response.contentLength ?? 0;
      final file = File(savePath);
      final sink = file.openWrite();

      int received = 0;
      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;

        if (contentLength > 0) {
          _downloadProgressController.add(received / contentLength);
        }
      }

      await sink.flush();
      await sink.close();

      _isDownloading = false;
      _downloadProgressController.add(1.0);
      _statusController.add('LLM Download complete');
      return true;
    } catch (e) {
      _isDownloading = false;
      _statusController.add('LLM Download failed: network error');
      try {
        final file = File(savePath);
        if (await file.exists()) await file.delete();
      } catch (_) {}
      return false;
    }
  }

  Future<void> _initializeEngine(String modelPath) async {
    final config = LlamaConfig(
      modelPath: modelPath,
      contextSize: 2048,
    );
    await FlutterLlama.instance.loadModel(config);
    _isModelReady = true;
    _statusController.add('LLM ready');
  }

  Future<Memory?> analyzeTranscript(String transcript) async {
    if (!_isModelReady) { print("analyzeTranscript aborted: _isModelReady is false"); return null; }

    try {
      _isAnalyzing = true;
      _statusController.add('Analyzing Memory...');

      // Improved prompt: explicitly tells the model to use the EXACT words
      // from the transcript and not invent or paraphrase content.
      final prompt = "<|im_start|>system\n"
          "You are MEMORA, an AI memory assistant.\n"
          "Extract key information from the user's speech.\n"
          "CRITICAL RULES:\n"
          "1. The \"summary\" MUST use the EXACT words from the user's speech. Do NOT paraphrase or invent new content.\n"
          "2. The \"title\" MUST be 2-5 words taken directly from the speech.\n"
          "3. The \"tags\" MUST be relevant keywords from the speech (NOT generic like tag1, tag2).\n"
          "4. Output ONLY a valid JSON object in this format:\n"
          "{\"title\": \"2-5 word title from speech\", \"summary\": \"the user's speech in their own words\", \"spokenResponse\": \"A warm 1-sentence confirmation\", \"tags\": [\"relevant\", \"keywords\"], \"type\": \"Idea/Reminder/Note/Task\"}\n"
          "Do NOT output anything else.<|im_end|>\n"
          "<|im_start|>user\n"
          "Speech: \"$transcript\"<|im_end|>\n"
          "<|im_start|>assistant\n";
      
      final params = GenerationParams(
        prompt: prompt,
        maxTokens: 256,
        stopSequences: ["<|im_end|>"],
      );

      final response = await FlutterLlama.instance.generate(params);

      _isAnalyzing = false;
      _statusController.add('Memory Analysis Complete');

      final existingMemories = DatabaseService().getAllMemories();
      return Memory.tryParseLLMOutput(
        transcript, 
        response.text,
        existingMemories: existingMemories,
      );
    } catch (e) {
      _isAnalyzing = false;
      _statusController.add('Analysis failed');
      final existingMemories = DatabaseService().getAllMemories();
      return Memory.buildFromTranscript(
        transcript: transcript,
        existingMemories: existingMemories,
      );
    }
  }

  /// Deterministic offline answer builder when LLM is unavailable or returns no useful output.
  static String buildDeterministicAnswer(String query, List<Memory> memories) {
    if (memories.isEmpty) {
      return "I couldn't find anything about that in your saved memories.";
    }

    final lowerQuery = query.toLowerCase();
    if (lowerQuery.contains('remind') || lowerQuery.contains('alarm')) {
      final activeReminders = memories.where((m) => m.isReminder && m.status == MemoryStatus.active).toList();
      if (activeReminders.isNotEmpty) {
        final topRem = activeReminders.first;
        if (topRem.dueTime != null) {
          final dt = topRem.dueTime!;
          final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
          final min = dt.minute.toString().padLeft(2, '0');
          final ampm = dt.hour >= 12 ? 'PM' : 'AM';
          return "You have a reminder to ${topRem.summary} at $hour12:$min $ampm.";
        }
        return "You have a reminder: ${topRem.summary}.";
      }
    }

    final top = memories.first;
    var text = top.summary.trim();
    text = text.replaceFirst(RegExp(r'^(actually|actualy|instead|update|i mean)\s*,?\s*', caseSensitive: false), '');
    text = text.replaceAllMapped(RegExp(r'\bmy\b', caseSensitive: false), (m) {
      final orig = m.group(0)!;
      return orig[0] == 'M' ? 'Your' : 'your';
    });
    text = text.replaceAllMapped(RegExp(r'\bI\b'), (_) => 'You');

    if (text.isEmpty) {
      return "I found a related memory: ${top.title}.";
    }
    final capitalized = text[0].toUpperCase() + text.substring(1);
    return capitalized.endsWith('.') || capitalized.endsWith('!') ? capitalized : '$capitalized.';
  }

  /// Answer a question using the user's stored memories as context (Local RAG).
  Future<String> answerQuery({
    required String query,
    required List<Memory> memories,
  }) async {
    if (memories.isEmpty) {
      return "I couldn't find anything about that in your saved memories.";
    }

    if (!_isModelReady) {
      return buildDeterministicAnswer(query, memories);
    }

    // Fast path: for single-fact / direct location or reminder queries, answer instantaneously
    final lowerQ = query.toLowerCase();
    if (memories.length == 1 ||
        RegExp(r'\b(where\s+is|where\s+did|what\s+slot|when\s+is|remind|alarm)\b').hasMatch(lowerQ)) {
      return buildDeterministicAnswer(query, memories);
    }

    try {
      _isAnalyzing = true;
      _statusController.add('Searching memories & reasoning...');

      // Build compact context from top 3 most relevant memories
      final memoryContext = StringBuffer();
      for (final m in memories.take(3)) {
        final dueInfo = m.dueTime != null ? ' (Due: ${m.dueTime})' : '';
        memoryContext.writeln("- [${m.type}] ${m.title}: ${m.summary}$dueInfo");
      }

      final prompt = "<|im_start|>system\n"
          "You are MEMORA, a helpful offline voice assistant like Siri or Alexa.\n"
          "Answer the user's question directly and naturally in 1 short sentence using ONLY the saved memories below.\n"
          "Speak in second person (e.g., \"Your car is in slot B7.\").\n"
          "Do not invent facts not present in the memories.\n\n"
          "Saved Memories:\n"
          "${memoryContext.toString()}<|im_end|>\n"
          "<|im_start|>user\n"
          "$query<|im_end|>\n"
          "<|im_start|>assistant\n";

      final params = GenerationParams(
        prompt: prompt,
        maxTokens: 64,
        stopSequences: ["<|im_end|>", "\n\nSaved Memories:", "<|im_start|>"],
      );

      final response = await FlutterLlama.instance.generate(params);
      _isAnalyzing = false;
      _statusController.add('Answer complete');

      final answer = response.text.trim();
      if (answer.isEmpty || answer.toLowerCase().contains("couldn't find")) {
        return buildDeterministicAnswer(query, memories);
      }
      return answer;
    } catch (e) {
      _isAnalyzing = false;
      _statusController.add('Q&A failed');
      return buildDeterministicAnswer(query, memories);
    }
  }

  Future<void> dispose() async {
    _isModelReady = false;
    await _downloadProgressController.close();
    await _statusController.close();
  }
}
