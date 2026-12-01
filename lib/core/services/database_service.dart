import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../models/memory.dart';

/// Database Service for MEMORA
///
/// Manages Hive local storage with support for:
/// - Long-Term vs Temporary Memory partitioning
/// - Reminders Subsystem (Active vs Completed)
/// - Redundancy checking and memory updating
/// - Auto-expiration of temporary memories
class DatabaseService {
  static final DatabaseService _instance = DatabaseService._internal();
  factory DatabaseService() => _instance;
  DatabaseService._internal();

  static const String _boxName = 'memories_box';

  Future<void> initialize() async {
    await Hive.initFlutter();
    await Hive.openBox<Map<dynamic, dynamic>>(_boxName);
  }

  /// Reactive Hive listenable so screens auto-refresh counts & lists when memories change
  ValueListenable<Box<Map<dynamic, dynamic>>> get boxListenable =>
      Hive.box<Map<dynamic, dynamic>>(_boxName).listenable();

  /// Save a new memory
  Future<void> saveMemory(Memory memory) async {
    final box = Hive.box<Map<dynamic, dynamic>>(_boxName);
    await box.put(memory.id, memory.toJson());
  }

  /// Update an existing memory
  Future<void> updateMemory(Memory memory) async {
    final box = Hive.box<Map<dynamic, dynamic>>(_boxName);
    final updated = memory.copyWith(updatedAt: DateTime.now());
    await box.put(updated.id, updated.toJson());
  }

  /// Delete a memory by ID
  Future<void> deleteMemory(String id) async {
    final box = Hive.box<Map<dynamic, dynamic>>(_boxName);
    await box.delete(id);
  }

  /// Get all stored memories (sorted newest first)
  List<Memory> getAllMemories() {
    final box = Hive.box<Map<dynamic, dynamic>>(_boxName);
    final List<Memory> memories = box.values.map((map) {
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
      if (activeOnly) return m.status == MemoryStatus.active;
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
    final box = Hive.box<Map<dynamic, dynamic>>(_boxName);
    final raw = box.get(id);
    if (raw == null) return;

    final mem = Memory.fromJson(Map<String, dynamic>.from(raw));
    final newStatus = mem.status == MemoryStatus.completed 
        ? MemoryStatus.active 
        : MemoryStatus.completed;

    final updated = mem.copyWith(
      status: newStatus,
      updatedAt: DateTime.now(),
    );
    await box.put(id, updated.toJson());
  }

  /// Search memories matching meaningful keywords in title, summary, transcript, or tags,
  /// ranked by relevance score (newest/updated first on ties).
  List<Memory> searchMemories(String query) {
    final active = getAllMemories()
        .where((m) =>
            m.decisionAction != DecisionAction.discard &&
            m.status != MemoryStatus.expired &&
            !m.isExpired)
        .toList();

    if (query.trim().isEmpty) return active;

    const stopWords = {
      'where', 'what', 'when', 'who', 'which', 'how', 'why',
      'is', 'are', 'was', 'were', 'did', 'do', 'does', 'have', 'has', 'had',
      'can', 'could', 'would', 'will', 'should', 'am',
      'the', 'a', 'an', 'my', 'your', 'our', 'i', 'me', 'you',
      'in', 'on', 'at', 'to', 'for', 'of', 'from', 'by', 'with', 'about',
      'it', 'this', 'that', 'there', 'here', 'tell', 'find', 'search',
      'check', 'show', 'recall', 'please', 'any',
    };

    final words = query
        .toLowerCase()
        .replaceAll(RegExp(r'[^\w\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length > 1 && !stopWords.contains(w))
        .toSet();

    if (words.isEmpty) return active;

    final scored = <({Memory memory, int score})>[];
    for (final m in active) {
      final titleLower = m.title.toLowerCase();
      final summaryLower = m.summary.toLowerCase();
      final transcriptLower = m.originalTranscript.toLowerCase();
      final tagsLower = m.tags.join(' ').toLowerCase();
      final typeLower = m.type.toLowerCase();

      int score = 0;
      for (final word in words) {
        final wordRegex = RegExp('\\b${RegExp.escape(word)}\\b');
        if (wordRegex.hasMatch(summaryLower) || wordRegex.hasMatch(transcriptLower)) {
          score += 3;
        } else if (summaryLower.contains(word) || transcriptLower.contains(word)) {
          score += 2;
        }
        if (wordRegex.hasMatch(titleLower)) score += 2;
        if (tagsLower.contains(word) || typeLower.contains(word)) score += 1;
      }

      if (score > 0) {
        scored.add((memory: m, score: score));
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
