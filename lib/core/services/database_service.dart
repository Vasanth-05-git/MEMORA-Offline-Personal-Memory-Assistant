import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/memory.dart';
import 'embedding_service.dart';

/// Encrypted Local Database & Semantic Vector Store for MEMORA (Sections III-F, IV-C, IV-E).
///
/// Manages AES-256 encrypted Hive local storage with:
/// - Long-Term vs Temporary Memory partitioning
/// - Reminders Subsystem (Pending/Active vs Completed, recurring support)
/// - Offline 256-dim dense embedding cosine similarity search (Eq. 2)
/// - Seamless one-time migration from legacy unencrypted Hive box
class DatabaseService {
  static final DatabaseService _instance = DatabaseService._internal();
  factory DatabaseService() => _instance;
  DatabaseService._internal();

  static const String _legacyBoxName = 'memories_box';
  static const String _encryptedBoxName = 'memories_box_enc';

  bool _isEncrypted = false;
  bool get isEncrypted => _isEncrypted;

  Future<Uint8List> _loadOrCreateAesKey() async {
    final supportDir = await getApplicationSupportDirectory();
    final keyFile = File(p.join(supportDir.path, '.memora_aes.key'));
    if (await keyFile.exists()) {
      final bytes = await keyFile.readAsBytes();
      if (bytes.length == 32) {
        return Uint8List.fromList(bytes);
      }
    }
    final rng = Random.secure();
    final newKey = Uint8List.fromList(List.generate(32, (_) => rng.nextInt(256)));
    await keyFile.writeAsBytes(newKey, flush: true);
    return newKey;
  }

  Future<void> initialize() async {
    await Hive.initFlutter();
    final key = await _loadOrCreateAesKey();
    final cipher = HiveAesCipher(key);

    final encBox = await Hive.openBox<Map<dynamic, dynamic>>(
      _encryptedBoxName,
      encryptionCipher: cipher,
    );
    _isEncrypted = true;

    // One-time migration from unencrypted legacy box without data loss
    try {
      final legacyBox = await Hive.openBox<Map<dynamic, dynamic>>(_legacyBoxName);
      if (legacyBox.isNotEmpty) {
        for (final keyId in legacyBox.keys) {
          if (!encBox.containsKey(keyId)) {
            final raw = legacyBox.get(keyId);
            if (raw != null) {
              var mem = Memory.fromJson(Map<String, dynamic>.from(raw));
              if (mem.embedding == null || mem.embedding!.isEmpty) {
                mem = mem.copyWith(embedding: EmbeddingService.embed('${mem.title} ${mem.summary}'));
              }
              await encBox.put(keyId, mem.toJson());
            }
          }
        }
        await legacyBox.clear();
      }
      await legacyBox.close();
    } catch (_) {}
  }

  Box<Map<dynamic, dynamic>> get _box =>
      Hive.box<Map<dynamic, dynamic>>(_encryptedBoxName);

  /// Reactive Hive listenable so screens auto-refresh counts & lists when memories change
  ValueListenable<Box<Map<dynamic, dynamic>>> get boxListenable =>
      _box.listenable();

  /// Save a new memory (ensuring its semantic embedding vector is indexed)
  Future<void> saveMemory(Memory memory) async {
    final withEmbedding = (memory.embedding == null || memory.embedding!.isEmpty)
        ? memory.copyWith(embedding: EmbeddingService.embed('${memory.title} ${memory.summary}'))
        : memory;
    await _box.put(withEmbedding.id, withEmbedding.toJson());
  }

  /// Update an existing memory (re-computes semantic embedding for updated text)
  Future<void> updateMemory(Memory memory) async {
    final updated = memory.copyWith(
      updatedAt: DateTime.now(),
      embedding: EmbeddingService.embed('${memory.title} ${memory.summary}'),
    );
    await _box.put(updated.id, updated.toJson());
  }

  /// Delete a memory by ID
  Future<void> deleteMemory(String id) async {
    await _box.delete(id);
  }

  /// Get all stored memories (sorted newest first)
  List<Memory> getAllMemories() {
    final List<Memory> memories = _box.values.map((map) {
      return Memory.fromJson(Map<String, dynamic>.from(map));
    }).toList();

    memories.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return memories;
  }

  /// Get Long-Term (Permanent) memories (permanent facts, preferences, permanent reminders)
  List<Memory> getLongTermMemories() {
    final all = getAllMemories();
    return all.where((m) {
      if (m.decisionAction == DecisionAction.discard) return false;
      if (m.decisionAction == DecisionAction.storeTemporary) return false;
      if (m.memoryType == MemoryType.temporaryTask) return false;
      if (m.expiresAt != null) return false;
      return m.decisionAction == DecisionAction.storeLongTerm ||
          m.memoryType == MemoryType.longTerm ||
          m.memoryType == MemoryType.preference;
    }).toList();
  }

  /// Get Temporary memories (time-bound tasks, transient info, temporary reminders)
  List<Memory> getTemporaryMemories() {
    final all = getAllMemories();
    return all.where((m) {
      if (m.decisionAction == DecisionAction.discard) return false;
      if (m.decisionAction == DecisionAction.storeLongTerm) return false;
      if (m.memoryType == MemoryType.longTerm) return false;
      return m.decisionAction == DecisionAction.storeTemporary ||
          m.memoryType == MemoryType.temporaryTask ||
          m.expiresAt != null;
    }).toList();
  }

  /// Total saved memories shown in Memories section
  int getSavedMemoriesCount() {
    return getLongTermMemories().length + getTemporaryMemories().length;
  }

  /// Get all Reminders & Tasks (sorted by due time ascending, then creation time)
  List<Memory> getReminders({bool activeOnly = false}) {
    final all = getAllMemories();
    final reminders = all.where((m) {
      if (m.decisionAction == DecisionAction.discard) return false;
      final isTask = m.isReminder ||
          m.category == MemoryCategory.task ||
          m.type.toLowerCase() == 'task' ||
          m.type.toLowerCase() == 'todo';
      if (!isTask) return false;
      if (activeOnly) {
        return m.status == MemoryStatus.active || m.status == MemoryStatus.pending;
      }
      return true;
    }).toList();

    reminders.sort((a, b) {
      if (a.dueTime != null && b.dueTime != null) {
        return a.dueTime!.compareTo(b.dueTime!);
      }
      if (a.dueTime != null) return -1;
      if (b.dueTime != null) return 1;
      return b.createdAt.compareTo(a.createdAt);
    });

    return reminders;
  }

  /// Number of active/pending tasks remaining
  int getPendingTasksCount() => getReminders(activeOnly: true).length;

  /// Toggle reminder completion status
  Future<void> toggleReminderStatus(String id) async {
    final raw = _box.get(id);
    if (raw == null) return;

    final mem = Memory.fromJson(Map<String, dynamic>.from(raw));
    final newStatus = mem.status == MemoryStatus.completed
        ? MemoryStatus.active
        : MemoryStatus.completed;

    final updated = mem.copyWith(
      status: newStatus,
      updatedAt: DateTime.now(),
    );
    await _box.put(id, updated.toJson());
  }

  /// Hybrid Context-Aware Semantic + Lexical Retrieval (Section III-F, Eq. 2).
  ///
  /// Embeds [query] into the offline 256-dim vector space, computes Cosine Similarity
  /// against stored memory embeddings, and combines with keyword match signals.
  List<Memory> searchMemories(String query) {
    final active = getAllMemories()
        .where((m) =>
            m.decisionAction != DecisionAction.discard &&
            m.status != MemoryStatus.expired &&
            !m.isExpired)
        .toList();

    if (query.trim().isEmpty) return active;

    final queryEmb = EmbeddingService.embed(query);

    const stopWords = {
      'where', 'what', 'when', 'who', 'which', 'how', 'why',
      'is', 'are', 'was', 'were', 'did', 'do', 'does', 'have', 'has', 'had',
      'can', 'could', 'would', 'will', 'should', 'am',
      'the', 'a', 'an', 'my', 'your', 'our', 'i', 'me', 'you',
      'in', 'on', 'at', 'to', 'for', 'of', 'from', 'by', 'with', 'about',
      'it', 'this', 'that', 'there', 'here', 'tell', 'find', 'search',
      'check', 'show', 'recall', 'please', 'any', 'choose', 'chose', 'technology',
    };

    final words = query
        .toLowerCase()
        .replaceAll(RegExp(r'[^\w\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length > 1 && !stopWords.contains(w))
        .toSet();

    final scored = <({Memory memory, double score})>[];
    for (final m in active) {
      final memEmb = (m.embedding != null && m.embedding!.isNotEmpty)
          ? m.embedding!
          : EmbeddingService.embed('${m.title} ${m.summary} ${m.tags.join(" ")}');

      final cosSim = EmbeddingService.cosineSimilarity(queryEmb, memEmb).clamp(0.0, 1.0);

      double lexScore = 0.0;
      if (words.isNotEmpty) {
        final combined =
            '${m.title} ${m.summary} ${m.originalTranscript} ${m.tags.join(" ")} ${m.type}'.toLowerCase();
        int hits = 0;
        for (final word in words) {
          if (combined.contains(word)) hits++;
        }
        lexScore = hits / words.length;
      }

      // Weighted fusion: 65% cosine semantic similarity + 35% lexical coverage
      final totalScore = (cosSim * 0.65) + (lexScore * 0.35);
      if (totalScore >= 0.14 || lexScore > 0.0) {
        scored.add((memory: m, score: totalScore));
      }
    }

    scored.sort((a, b) {
      final cmp = b.score.compareTo(a.score);
      if (cmp != 0) return cmp;
      final aTime = a.memory.updatedAt ?? a.memory.createdAt;
      final bTime = b.memory.updatedAt ?? b.memory.createdAt;
      return bTime.compareTo(aTime);
    });

    return scored.map((e) => e.memory).toList();
  }

  /// Automatically marks expired memories
  Future<void> cleanExpiredMemories() async {
    final now = DateTime.now();
    final all = getAllMemories();
    for (final m in all) {
      if (m.expiresAt != null && now.isAfter(m.expiresAt!) && m.status != MemoryStatus.expired) {
        await updateMemory(m.copyWith(status: MemoryStatus.expired));
      }
    }
  }
}
