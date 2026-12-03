import 'dart:convert';
import 'dart:math';

import '../services/embedding_service.dart';

/// Memory Type classification (IEEE Conference Paper Table I)
enum MemoryType {
  ephemeral,
  longTerm,
  temporaryTask,
  preference,
  fact,
  reminder,
}

/// Memory Domain Category (IEEE Conference Paper Table I)
enum MemoryCategory {
  personal,
  work,
  health,
  transient,
  general,
  task,
}

/// Memory Lifecycle Status (IEEE Conference Paper Table I)
enum MemoryStatus {
  pending,
  active,
  completed,
  expired,
  archived,
}

/// Memory Decision Engine Action (IEEE Conference Paper Table II)
enum DecisionAction {
  storeLongTerm,
  storeTemporary,
  askConfirmation,
  discard,
  updateMemory,
  executeReminder,
}

/// Preferred notification delivery method when a reminder activates
enum ReminderNotifyMode {
  alarm,
  voice,
}

/// MEMORA Memory Entity
///
/// Implements Section III-E (Memory Decision Engine) and Table I / Table II
/// of the IEEE Conference Paper specification.
class Memory {
  final String id;
  final String originalTranscript;
  final String title;
  final String summary;
  final String? spokenResponse;
  final List<String> tags;
  final String type; // UI display label: 'Reminder', 'Idea', 'Task', 'Note'
  final DateTime createdAt;
  final DateTime? updatedAt;
  final DateTime? dueTime;
  final DateTime? expiresAt;
  final MemoryType memoryType;
  final MemoryCategory category;
  final MemoryStatus status;
  final double importanceScore;          // I in Eq. 1 [0, 1]
  final double redundancyScore;          // D in Eq. 1 [0, 1]
  final double temporalDecayScore;       // T in Eq. 1 [0, 1]
  final double contextualRelevanceScore; // C in Eq. 1 [0, 1]
  final double confidenceScore;          // Classification confidence [0, 1]
  final double memorabilityScore;        // M in Eq. 1 [0, 1]
  final DecisionAction decisionAction;
  final String? targetMemoryId;          // ID of memory to update if D >= 0.65
  final ReminderNotifyMode reminderNotifyMode;
  final bool needsNotifyMethodChoice;
  final String source;                   // Interaction source: voice, wake_word, manual
  final String? recurrenceRule;          // null | 'daily' | 'weekly' | 'hourly'
  final List<double>? embedding;         // Offline 256-dim vector (Table I)

  Memory({
    String? id,
    required this.originalTranscript,
    required this.title,
    required this.summary,
    this.spokenResponse,
    required this.tags,
    required this.type,
    DateTime? createdAt,
    this.updatedAt,
    this.dueTime,
    this.expiresAt,
    this.memoryType = MemoryType.longTerm,
    this.category = MemoryCategory.general,
    this.status = MemoryStatus.active,
    double? importanceScore,
    double? importance,
    double? redundancyScore,
    double? temporalDecayScore,
    double? temporalSpecificity,
    double? relevance,
    double? contextualRelevanceScore,
    double? confidenceScore,
    double? memorabilityScore,
    this.decisionAction = DecisionAction.storeLongTerm,
    this.targetMemoryId,
    this.reminderNotifyMode = ReminderNotifyMode.alarm,
    this.needsNotifyMethodChoice = false,
    this.source = 'voice',
    this.recurrenceRule,
    this.embedding,
  })  : id = id ?? (DateTime.now().millisecondsSinceEpoch.toString() + Random().nextInt(1000).toString()),
        createdAt = createdAt ?? DateTime.now(),
        importanceScore = importanceScore ?? importance ?? 0.5,
        redundancyScore = redundancyScore ?? 0.0,
        temporalDecayScore = temporalDecayScore ?? temporalSpecificity ?? 0.5,
        contextualRelevanceScore = contextualRelevanceScore ?? 0.5,
        confidenceScore = confidenceScore ?? 0.85,
        memorabilityScore = memorabilityScore ?? (importance != null ? ((importance + (temporalSpecificity ?? 0.5)) / 2) : 0.5);

  bool get isReminder =>
      decisionAction == DecisionAction.executeReminder ||
      type.toLowerCase() == 'reminder' ||
      memoryType == MemoryType.reminder ||
      dueTime != null;

  bool get isExpired =>
      expiresAt != null && DateTime.now().isAfter(expiresAt!);

  double get decisionScore => memorabilityScore;

  /// Natural conversational response for Piper TTS
  String get naturalSpokenResponse {
    final cleanSummary = summary.trim();
    if (decisionAction == DecisionAction.askConfirmation) {
      return "I noted: $cleanSummary. Would you like to save this message as temporary, permanent, or not save it?";
    }
    if (spokenResponse != null && spokenResponse!.trim().isNotEmpty) {
      return spokenResponse!.trim();
    }
    switch (decisionAction) {
      case DecisionAction.executeReminder:
        return "Got it. I've set a reminder: $cleanSummary.";
      case DecisionAction.updateMemory:
        return "Got it. I've updated your memory: $cleanSummary.";
      case DecisionAction.storeTemporary:
        return "Noted. I've saved that as a temporary note: $cleanSummary.";
      case DecisionAction.askConfirmation:
        return "I noted: $cleanSummary. Would you like to save this message as temporary, permanent, or not save it?";
      case DecisionAction.discard:
        return "I heard: $cleanSummary. I won't save this to your memories.";
      case DecisionAction.storeLongTerm:
        switch (type.toLowerCase()) {
          case 'reminder':
            return "Got it. I've set a reminder: $cleanSummary.";
          case 'idea':
            return "Great idea! I've noted down: $cleanSummary.";
          case 'task':
          case 'todo':
            return "Added to your tasks: $cleanSummary.";
          case 'journal':
            return "Recorded in your journal: $cleanSummary.";
          default:
            return "Got it. I've saved that to your memories: $cleanSummary.";
        }
    }
  }

  Memory copyWith({
    String? id,
    String? originalTranscript,
    String? title,
    String? summary,
    String? spokenResponse,
    List<String>? tags,
    String? type,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? dueTime,
    DateTime? expiresAt,
    MemoryType? memoryType,
    MemoryCategory? category,
    MemoryStatus? status,
    double? importanceScore,
    double? redundancyScore,
    double? temporalDecayScore,
    double? contextualRelevanceScore,
    double? confidenceScore,
    double? memorabilityScore,
    DecisionAction? decisionAction,
    String? targetMemoryId,
    ReminderNotifyMode? reminderNotifyMode,
    bool? needsNotifyMethodChoice,
    String? source,
    String? recurrenceRule,
    bool clearRecurrenceRule = false,
    List<double>? embedding,
    bool clearExpiresAt = false,
  }) {
    return Memory(
      id: id ?? this.id,
      originalTranscript: originalTranscript ?? this.originalTranscript,
      title: title ?? this.title,
      summary: summary ?? this.summary,
      spokenResponse: spokenResponse ?? this.spokenResponse,
      tags: tags ?? this.tags,
      type: type ?? this.type,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      dueTime: dueTime ?? this.dueTime,
      expiresAt: clearExpiresAt ? null : (expiresAt ?? this.expiresAt),
      memoryType: memoryType ?? this.memoryType,
      category: category ?? this.category,
      status: status ?? this.status,
      importanceScore: importanceScore ?? this.importanceScore,
      redundancyScore: redundancyScore ?? this.redundancyScore,
      temporalDecayScore: temporalDecayScore ?? this.temporalDecayScore,
      contextualRelevanceScore: contextualRelevanceScore ?? this.contextualRelevanceScore,
      confidenceScore: confidenceScore ?? this.confidenceScore,
      memorabilityScore: memorabilityScore ?? this.memorabilityScore,
      decisionAction: decisionAction ?? this.decisionAction,
      targetMemoryId: targetMemoryId ?? this.targetMemoryId,
      reminderNotifyMode: reminderNotifyMode ?? this.reminderNotifyMode,
      needsNotifyMethodChoice: needsNotifyMethodChoice ?? this.needsNotifyMethodChoice,
      source: source ?? this.source,
      recurrenceRule: clearRecurrenceRule ? null : (recurrenceRule ?? this.recurrenceRule),
      embedding: embedding ?? this.embedding,
    );
  }

  factory Memory.fromJson(Map<String, dynamic> json) {
    MemoryType parseType(String? val) {
      if (val == null) return MemoryType.longTerm;
      for (final e in MemoryType.values) {
        if (e.name.toLowerCase() == val.toLowerCase()) return e;
      }
      return MemoryType.longTerm;
    }

    MemoryCategory parseCategory(String? val) {
      if (val == null) return MemoryCategory.general;
      for (final e in MemoryCategory.values) {
        if (e.name.toLowerCase() == val.toLowerCase()) return e;
      }
      return MemoryCategory.general;
    }

    MemoryStatus parseStatus(String? val) {
      if (val == null) return MemoryStatus.active;
      for (final e in MemoryStatus.values) {
        if (e.name.toLowerCase() == val.toLowerCase()) return e;
      }
      return MemoryStatus.active;
    }

    DecisionAction parseAction(String? val) {
      if (val == null) return DecisionAction.storeLongTerm;
      for (final e in DecisionAction.values) {
        if (e.name.toLowerCase() == val.toLowerCase()) return e;
      }
      return DecisionAction.storeLongTerm;
    }

    ReminderNotifyMode parseNotifyMode(String? val) {
      if (val == null) return ReminderNotifyMode.alarm;
      for (final e in ReminderNotifyMode.values) {
        if (e.name.toLowerCase() == val.toLowerCase()) return e;
      }
      return ReminderNotifyMode.alarm;
    }

    return Memory(
      id: json['id'] as String?,
      originalTranscript: json['originalTranscript'] as String? ?? '',
      title: json['title'] as String? ?? 'Untitled',
      summary: json['summary'] as String? ?? '',
      spokenResponse: json['spokenResponse'] as String?,
      tags: (json['tags'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
      type: json['type'] as String? ?? 'Note',
      createdAt: json['createdAt'] != null
          ? DateTime.fromMillisecondsSinceEpoch(json['createdAt'] as int)
          : null,
      updatedAt: json['updatedAt'] != null
          ? DateTime.fromMillisecondsSinceEpoch(json['updatedAt'] as int)
          : null,
      dueTime: json['dueTime'] != null
          ? DateTime.fromMillisecondsSinceEpoch(json['dueTime'] as int)
          : null,
      expiresAt: json['expiresAt'] != null
          ? DateTime.fromMillisecondsSinceEpoch(json['expiresAt'] as int)
          : null,
      memoryType: parseType(json['memoryType'] as String?),
      category: parseCategory(json['category'] as String?),
      status: parseStatus(json['status'] as String?),
      importanceScore: (json['importanceScore'] as num?)?.toDouble() ?? 0.5,
      redundancyScore: (json['redundancyScore'] as num?)?.toDouble() ?? 0.0,
      temporalDecayScore: (json['temporalDecayScore'] as num?)?.toDouble() ?? 0.5,
      contextualRelevanceScore: (json['contextualRelevanceScore'] as num?)?.toDouble() ?? 0.5,
      confidenceScore: (json['confidenceScore'] as num?)?.toDouble() ?? 0.85,
      memorabilityScore: (json['memorabilityScore'] as num?)?.toDouble() ?? 0.5,
      decisionAction: parseAction(json['decisionAction'] as String?),
      targetMemoryId: json['targetMemoryId'] as String?,
      reminderNotifyMode: parseNotifyMode(json['reminderNotifyMode'] as String?),
      source: json['source'] as String? ?? 'voice',
      recurrenceRule: json['recurrenceRule'] as String?,
      embedding: (json['embedding'] as List<dynamic>?)
          ?.map((e) => (e as num).toDouble())
          .toList(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'originalTranscript': originalTranscript,
      'title': title,
      'summary': summary,
      'spokenResponse': spokenResponse,
      'tags': tags,
      'type': type,
      'createdAt': createdAt.millisecondsSinceEpoch,
      'updatedAt': updatedAt?.millisecondsSinceEpoch,
      'dueTime': dueTime?.millisecondsSinceEpoch,
      'expiresAt': expiresAt?.millisecondsSinceEpoch,
      'memoryType': memoryType.name,
      'category': category.name,
      'status': status.name,
      'importanceScore': importanceScore,
      'redundancyScore': redundancyScore,
      'temporalDecayScore': temporalDecayScore,
      'contextualRelevanceScore': contextualRelevanceScore,
      'confidenceScore': confidenceScore,
      'memorabilityScore': memorabilityScore,
      'decisionAction': decisionAction.name,
      'targetMemoryId': targetMemoryId,
      'reminderNotifyMode': reminderNotifyMode.name,
      'source': source,
      'recurrenceRule': recurrenceRule,
      'embedding': embedding,
    };
  }

  // ────────────────────────────────────────────────────────────
  //  EQUATION (1): MEMORABILITY FORMULATION & DECISION ENGINE
  //  M = w1*I + w2*R + w3*T + w4*C - w5*D
  //  where w1..w4 sum to 1.0 over positive factors
  // ────────────────────────────────────────────────────────────

  static double calculateMemorability({
    required double importance,
    required double relevance,
    required double temporalDecay,
    double contextualRelevance = 0.50,
    double confidence = 0.85,
    required double redundancy,
  }) {
    const w1 = 0.35; // Importance (I)
    const w2 = 0.25; // Future Relevance (R)
    const w3 = 0.25; // Temporal Persistence (T)
    const w4 = 0.15; // Contextual Relevance (C)  -> w1+w2+w3+w4 = 1.00
    const w5 = 0.25; // Redundancy penalty (D)

    final cFactor = ((contextualRelevance * 0.7) + (confidence * 0.3)).clamp(0.0, 1.0);
    final score = (w1 * importance) +
        (w2 * relevance) +
        (w3 * temporalDecay) +
        (w4 * cFactor) -
        (w5 * redundancy);

    return score.clamp(0.0, 1.0);
  }

  /// Calculates Contextual Relevance (C in Eq. 1) against active user memories and recent turns.
  static double calculateContextualRelevance({
    required String text,
    required List<Memory> existingMemories,
    List<String>? recentUtterances,
  }) {
    if (existingMemories.isEmpty && (recentUtterances == null || recentUtterances.isEmpty)) {
      return 0.40;
    }
    final queryEmb = EmbeddingService.embed(text);
    double maxSim = 0.0;

    for (final m in existingMemories.take(25)) {
      if (m.decisionAction == DecisionAction.discard) continue;
      final memEmb = (m.embedding != null && m.embedding!.isNotEmpty)
          ? m.embedding!
          : EmbeddingService.embed('${m.title} ${m.summary}');
      final sim = EmbeddingService.cosineSimilarity(queryEmb, memEmb);
      if (sim > maxSim) maxSim = sim;
    }

    if (recentUtterances != null) {
      for (final u in recentUtterances) {
        final sim = EmbeddingService.cosineSimilarity(queryEmb, EmbeddingService.embed(u));
        if (sim > maxSim) maxSim = sim;
      }
    }

    return maxSim.clamp(0.20, 1.0);
  }

  /// Resolves follow-up references like "remind me about that tomorrow at 9 AM"
  /// using the short conversational context window (Section III-C).
  static String resolveWithContextWindow(String transcript, List<String> recentUtterances) {
    if (recentUtterances.isEmpty) return transcript;
    final lower = transcript.toLowerCase().trim();
    final hasDeictic = RegExp(r'\b(that|it|this|the\s+same)\b').hasMatch(lower);
    if (!hasDeictic || transcript.split(RegExp(r'\s+')).length > 11) {
      return transcript;
    }
    final lastTopic = recentUtterances.last.trim();
    if (lastTopic.isEmpty || lastTopic.toLowerCase() == lower) return transcript;
    return '$transcript (context: $lastTopic)';
  }

  /// Extracts recurrence rule from natural expressions ("every day", "daily", "weekly", "every hour").
  static String? parseRecurrenceRule(String text) {
    final lower = text.toLowerCase();
    if (RegExp(r'\b(every\s+day|everyday|daily|every\s+morning|every\s+evening|every\s+night)\b')
        .hasMatch(lower)) {
      return 'daily';
    }
    if (RegExp(r'\b(every\s+week|weekly|every\s+(monday|tuesday|wednesday|thursday|friday|saturday|sunday))\b')
        .hasMatch(lower)) {
      return 'weekly';
    }
    if (RegExp(r'\b(every\s+hour|hourly)\b').hasMatch(lower)) {
      return 'hourly';
    }
    return null;
  }

  /// Parses natural time expressions from transcript (e.g. "in 15 minutes", "at 4 pm", "tomorrow at 9")
  static DateTime? parseTimeExpression(String text) {
    final lower = text.toLowerCase();
    final now = DateTime.now();

    // 1. Relative minutes: "in 15 minutes", "in 5 mins", "in 10 min"
    final minMatch = RegExp(r'\bin\s+(\d+)\s*(?:minutes?|mins?|min)\b').firstMatch(lower);
    if (minMatch != null) {
      final mins = int.tryParse(minMatch.group(1)!) ?? 15;
      return now.add(Duration(minutes: mins));
    }

    // 2. Relative hours: "in 1 hour", "in 2 hours", "in 3 hrs"
    final hrMatch = RegExp(r'\bin\s+(\d+)\s*(?:hours?|hrs?|hr)\b').firstMatch(lower);
    if (hrMatch != null) {
      final hrs = int.tryParse(hrMatch.group(1)!) ?? 1;
      return now.add(Duration(hours: hrs));
    }

    // 3. Relative seconds: "in 30 seconds"
    final secMatch = RegExp(r'\bin\s+(\d+)\s*(?:seconds?|secs?|sec)\b').firstMatch(lower);
    if (secMatch != null) {
      final secs = int.tryParse(secMatch.group(1)!) ?? 30;
      return now.add(Duration(seconds: secs));
    }

    // 4. Time of day: "at 5 pm", "at 10:30 am", "at 7:00"
    final clockMatch = RegExp(r'\bat\s+(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\b').firstMatch(lower);
    if (clockMatch != null) {
      int hour = int.tryParse(clockMatch.group(1)!) ?? 9;
      final minute = int.tryParse(clockMatch.group(2) ?? '0') ?? 0;
      final meridian = clockMatch.group(3);

      if (meridian == 'pm' && hour < 12) hour += 12;
      if (meridian == 'am' && hour == 12) hour = 0;

      var target = DateTime(now.year, now.month, now.day, hour, minute);
      if (target.isBefore(now)) {
        target = target.add(const Duration(days: 1));
      }
      return target;
    }

    // 5. "Tomorrow morning / evening / night"
    if (lower.contains('tomorrow')) {
      int hour = 9;
      if (lower.contains('evening') || lower.contains('night')) hour = 20;
      if (lower.contains('afternoon')) hour = 14;
      return DateTime(now.year, now.month, now.day + 1, hour, 0);
    }

    // 5b. Recurring daily/morning/evening without explicit clock number
    final rec = parseRecurrenceRule(lower);
    if (rec != null) {
      int hour = 9;
      if (lower.contains('evening') || lower.contains('night')) hour = 20;
      if (lower.contains('afternoon')) hour = 14;
      if (rec == 'hourly') return now.add(const Duration(hours: 1));
      var target = DateTime(now.year, now.month, now.day, hour, 0);
      if (target.isBefore(now)) {
        target = target.add(Duration(days: rec == 'weekly' ? 7 : 1));
      }
      return target;
    }

    // 6. Generic reminder/notification fallback (default 1 hour if user asked without exact time)
    if (hasReminderOrNotificationIntent(lower)) {
      return now.add(const Duration(hours: 1));
    }

    return null;
  }

  /// Calculates redundancy D and detects candidate memory for updates
  static ({double score, String? matchedMemoryId, Memory? matchedMemory}) calculateRedundancy({
    required String text,
    required List<Memory> existingMemories,
  }) {
    if (existingMemories.isEmpty) {
      return (score: 0.0, matchedMemoryId: null, matchedMemory: null);
    }

    final lowerText = text.toLowerCase();
    
    // Check for explicit correction indicators
    final hasCorrectionCue = RegExp(r'\b(actually|actualy|instead|update|correction|correct that|i mean|change that|not slot|wrong)\b')
        .hasMatch(lowerText);

    // Entity & domain keywords that link memories (parking, locations, meetings, items)
    final domainKeywords = ['car', 'slot', 'park', 'parking', 'room', 'hotel', 'seat', 'table', 'flight', 'keys', 'code', 'medicine', 'doctor', 'appointment'];
    final presentEntities = domainKeywords.where((k) => lowerText.contains(k)).toSet();

    const stopwords = {
      'i', 'me', 'my', 'myself', 'we', 'our', 'you', 'your', 'he', 'she', 'it',
      'the', 'a', 'an', 'and', 'or', 'in', 'on', 'at', 'to', 'for', 'is', 'was',
      'are', 'be', 'this', 'that', 'there', 'here', 'with', 'by', 'of', 'from',
      'actually', 'actualy', 'instead', 'correction', 'just'
    };

    final queryWords = lowerText
        .replaceAll(RegExp(r'[^\w\s]'), '')
        .split(RegExp(r'\s+'))
        .where((w) => w.length > 1 && !stopwords.contains(w))
        .toSet();

    double maxRedundancy = 0.0;
    String? bestMatchId;
    Memory? bestMatchMem;

    for (final existing in existingMemories) {
      final existingLower = '${existing.title} ${existing.summary} ${existing.originalTranscript}'.toLowerCase();
      
      // Check entity matching
      final existingEntities = domainKeywords.where((k) => existingLower.contains(k)).toSet();
      final commonEntities = presentEntities.intersection(existingEntities);

      // If user says "actually my car is in slot B7" and prior memory has "car" and "slot"
      if (hasCorrectionCue && commonEntities.isNotEmpty) {
        return (score: 0.85, matchedMemoryId: existing.id, matchedMemory: existing);
      }

      // General Jaccard word similarity on content words
      final existingWords = existingLower
          .replaceAll(RegExp(r'[^\w\s]'), '')
          .split(RegExp(r'\s+'))
          .where((w) => w.length > 1 && !stopwords.contains(w))
          .toSet();

      if (queryWords.isEmpty || existingWords.isEmpty) continue;

      final intersection = queryWords.intersection(existingWords).length;
      final union = queryWords.union(existingWords).length;
      final jaccard = union > 0 ? intersection / union : 0.0;

      if (jaccard > maxRedundancy) {
        maxRedundancy = jaccard;
        bestMatchId = existing.id;
        bestMatchMem = existing;
      }
    }

    return (score: maxRedundancy, matchedMemoryId: bestMatchId, matchedMemory: bestMatchMem);
  }

  /// Detects whether [lower] expresses a reminder or notification intent
  /// using any supported synonym/phrase (remind, recall me, recollect, jog my
  /// memory, bring to mind, call to mind, refresh my memory, prompt, alert,
  /// notify, inform, warn, advise, cue, signal).
  static bool hasReminderOrNotificationIntent(String lower) {
    if (RegExp(
      r'\b(remind|remaind|reminder|recollect|prompt|alert|notify|inform|warn|advise|cue|signal)\b',
    ).hasMatch(lower)) {
      return true;
    }
    if (RegExp(
      r'\b(jog\s+my\s+memory|bring\s+to\s+mind|call\s+to\s+mind|refresh\s+my\s+memory|don\x27?t\s+forget)\b',
    ).hasMatch(lower)) {
      return true;
    }
    // "recall" as a reminder command (e.g. "recall me at 5 PM", "recall me about the meeting")
    if (RegExp(r'\brecall\s+(me|us|about)\b').hasMatch(lower) ||
        (RegExp(r'\brecall\b').hasMatch(lower) &&
            RegExp(r'\b(at\s+\d|in\s+\d|tomorrow|tonight|morning|evening)\b').hasMatch(lower))) {
      return true;
    }
    return false;
  }

  /// Detects whether the user's spoken transcript is a question / retrieval
  /// request (e.g., "where is my car", "what are my reminders") rather than
  /// a new memory, reminder, or correction to store.
  static bool isQueryIntent(String transcript) {
    final trimmed = transcript.trim();
    if (trimmed.isEmpty) return false;
    final lower = trimmed.toLowerCase();

    // Never treat explicit commands/corrections/reminders as a passive Q&A query
    if (hasReminderOrNotificationIntent(lower) ||
        RegExp(r'^(please\s+)?(remember|actually|actualy|instead|update|correction)\b')
            .hasMatch(lower)) {
      return false;
    }

    if (trimmed.endsWith('?')) return true;

    final questionStart = RegExp(
      r'^(where\s+(is|are|was|were|did|have|can|do)|'
      r"where's|wheres|"
      r'what\s+(is|are|was|were|did|do|time|slot|room|gate|about)|'
      r"what's|whats|"
      r'when\s+(is|are|was|were|did|do|should|will)|'
      r"when's|whens|"
      r'who\s+(is|are|was|did)|'
      r"who's|"
      r'which\s+(slot|room|gate|one|way|day|time)|'
      r'how\s+(much|many|long|do|did|is|are)|'
      r'(did|do|have|can|could|would|will)\s+(i|you)\b|'
      r'tell\s+me|find\s+my|search\s+my|check\s+my|recall|show\s+me|summarize\s+my)\b',
    );
    if (questionStart.hasMatch(lower)) return true;

    return RegExp(r'\b(where\s+is\s+my|where\s+did\s+i|what\s+slot|what\s+is\s+my)\b')
        .hasMatch(lower);
  }

  /// Evaluates memory attributes and builds a Memory based on Table I & Table II
  static Memory buildFromTranscript({
    required String transcript,
    List<Memory>? existingMemories,
    List<String>? recentUtterances,
    String source = 'voice',
  }) {
    final resolvedTranscript = (recentUtterances != null && recentUtterances.isNotEmpty)
        ? resolveWithContextWindow(transcript, recentUtterances)
        : transcript;
    final lower = resolvedTranscript.toLowerCase();
    final memories = existingMemories ?? [];

    // 1. Redundancy & Correction Check (D)
    final redundancyResult = calculateRedundancy(
      text: resolvedTranscript,
      existingMemories: memories,
    );
    final redundancyScore = redundancyResult.score;
    final matchedMemory = redundancyResult.matchedMemory;

    final ctxRelevance = calculateContextualRelevance(
      text: resolvedTranscript,
      existingMemories: memories,
      recentUtterances: recentUtterances,
    );

    // Check if this is an explicit update or high redundancy update
    if (redundancyScore >= 0.65 && matchedMemory != null) {
      final updatedTitle = _createTitle(resolvedTranscript);
      return Memory(
        id: matchedMemory.id, // Target ID to update in-place
        originalTranscript: resolvedTranscript,
        title: updatedTitle,
        summary: resolvedTranscript,
        spokenResponse: "Got it. I've updated your memory: $resolvedTranscript.",
        tags: _extractTags(resolvedTranscript),
        type: matchedMemory.type,
        memoryType: matchedMemory.memoryType,
        category: matchedMemory.category,
        status: MemoryStatus.active,
        importanceScore: matchedMemory.importanceScore,
        redundancyScore: redundancyScore,
        temporalDecayScore: matchedMemory.temporalDecayScore,
        contextualRelevanceScore: ctxRelevance,
        confidenceScore: 0.95,
        memorabilityScore: 0.85,
        decisionAction: DecisionAction.updateMemory,
        targetMemoryId: matchedMemory.id,
        source: source,
        embedding: EmbeddingService.embed(resolvedTranscript),
      );
    }

    // 2. Reminder Detection & Due Time Calculation (with recurring schedule support)
    final dueTime = parseTimeExpression(resolvedTranscript);
    final recurrenceRule = parseRecurrenceRule(resolvedTranscript);
    final isReminderStatement =
        hasReminderOrNotificationIntent(lower) || dueTime != null || recurrenceRule != null;

    if (isReminderStatement && dueTime != null) {
      final cleanText = resolvedTranscript
          .replaceFirst(
            RegExp(
              r"^(?:please\s+)?(?:(?:remind|remaind|recall|recollect|prompt|alert|notify|inform|warn|advise|cue|signal)\s+(?:me\s+)?(?:about\s+|to\s+|that\s+)?|"
              r"(?:jog\s+my\s+memory|bring\s+to\s+mind|call\s+to\s+mind|refresh\s+my\s+memory)\s+(?:about\s+|to\s+)?|"
              r"remember\s+to\s+|don'?t\s+forget\s+(?:to\s+)?)",
              caseSensitive: false,
            ),
            '',
          )
          .trim();
      final summary = cleanText.isNotEmpty ? cleanText : resolvedTranscript;
      final title = _createTitle(summary);

      final hasVoicePref = RegExp(r'\b(voice|speak|spoken|say\s+it|read\s+it|talk|tts)\b').hasMatch(lower);
      final notifyMode = hasVoicePref ? ReminderNotifyMode.voice : ReminderNotifyMode.alarm;

      final hasExplicitTemp = RegExp(r'\b(temporary|temp|for\s+today|one\s+time)\b').hasMatch(lower);
      final hasExplicitPerm = RegExp(r'\b(permanent|permanently|forever)\b').hasMatch(lower) ||
          recurrenceRule != null; // Recurring reminders persist by default
      final needsChoice = !hasExplicitTemp && !hasExplicitPerm;
      final memType = hasExplicitTemp ? MemoryType.temporaryTask : MemoryType.longTerm;
      final expiresAt = hasExplicitTemp ? dueTime.add(const Duration(hours: 24)) : null;

      final spoken = needsChoice
          ? "I've noted your reminder: $summary. Would you like this reminder to be temporary or permanent?"
          : (recurrenceRule != null
              ? "Got it. I've set a $recurrenceRule reminder: $summary."
              : (hasExplicitTemp
                  ? "Got it. I've set a temporary reminder: $summary."
                  : "Got it. I've set a permanent reminder: $summary."));

      return Memory(
        originalTranscript: resolvedTranscript,
        title: title,
        summary: summary,
        spokenResponse: spoken,
        tags: _extractTags(resolvedTranscript)..add('reminder'),
        type: 'Reminder',
        dueTime: dueTime,
        expiresAt: expiresAt,
        memoryType: memType,
        category: _detectCategory(resolvedTranscript),
        status: MemoryStatus.pending,
        importanceScore: 0.85,
        redundancyScore: redundancyScore,
        temporalDecayScore: 0.90,
        contextualRelevanceScore: ctxRelevance,
        confidenceScore: 0.90,
        memorabilityScore: 0.85,
        decisionAction: DecisionAction.executeReminder,
        reminderNotifyMode: notifyMode,
        needsNotifyMethodChoice: needsChoice,
        source: source,
        recurrenceRule: recurrenceRule,
        embedding: EmbeddingService.embed(summary),
      );
    }

    // 3. Transient / Temporary Information Detection (Parking, temporary locations, daily notes)
    final isTransient = RegExp(r'\b(parked|parking|slot|car\s+in|room\s+number|locker|hotel\s+room|flight|seat|gate)\b').hasMatch(lower) ||
        lower.contains('for today') ||
        lower.contains('temporary');

    if (isTransient) {
      final title = _createTitle(resolvedTranscript);
      final expiresAt = DateTime.now().add(const Duration(hours: 24)); // Auto-expires in 24 hours

      return Memory(
        originalTranscript: resolvedTranscript,
        title: title,
        summary: resolvedTranscript,
        spokenResponse: "I noted: $resolvedTranscript. Would you like to save this message as temporary, permanent, or not save it?",
        tags: _extractTags(resolvedTranscript)..add('temporary'),
        type: 'Note',
        expiresAt: expiresAt,
        memoryType: MemoryType.temporaryTask,
        category: MemoryCategory.transient,
        status: MemoryStatus.active,
        importanceScore: 0.60,
        redundancyScore: redundancyScore,
        temporalDecayScore: 0.70,
        contextualRelevanceScore: ctxRelevance,
        confidenceScore: 0.90,
        memorabilityScore: 0.55,
        decisionAction: DecisionAction.askConfirmation,
        source: source,
        embedding: EmbeddingService.embed(resolvedTranscript),
      );
    }

    // 4. General Memory Decision Scoring (Eq. 1)
    final isPermanentFact = RegExp(
      r'\b(permanent|permanently|important|critical|urgent|remember|always|never\s+forget|'
      r'password|pin|passcode|birthday|anniversary|address|email|phone|number\s+is|'
      r'allergic|blood\s+group|favorite|prefer|my\s+name|my\s+car\s+number)\b',
    ).hasMatch(lower);

    double importance = 0.50;
    double relevance = 0.50;
    if (isPermanentFact) {
      importance = 0.90;
      relevance = 0.85;
    } else if (lower.contains('maybe') || lower.contains('perhaps') || lower.length < 10) {
      importance = 0.20;
    }

    double temporalDecay = 0.50;
    if (lower.contains('tomorrow') || lower.contains('tonight') || lower.contains('this week')) {
      temporalDecay = 0.75;
    }

    const confidence = 0.85;
    final mScore = calculateMemorability(
      importance: importance,
      relevance: relevance,
      temporalDecay: temporalDecay,
      contextualRelevance: ctxRelevance,
      confidence: confidence,
      redundancy: redundancyScore,
    );

    // Decision Action Routing (Table II)
    DecisionAction action;
    DateTime? expiresAt;
    MemoryType memType;

    if (mScore >= 0.65 || isPermanentFact) {
      action = DecisionAction.storeLongTerm;
      memType = MemoryType.longTerm;
    } else if (mScore >= 0.45) {
      action = DecisionAction.storeTemporary;
      memType = MemoryType.temporaryTask;
      expiresAt = DateTime.now().add(const Duration(days: 3));
    } else if (mScore >= 0.25) {
      action = DecisionAction.askConfirmation;
      memType = MemoryType.temporaryTask;
    } else {
      action = DecisionAction.discard;
      memType = MemoryType.ephemeral;
    }

    final typeLabel = _detectType(resolvedTranscript);
    final tags = _extractTags(resolvedTranscript);
    final title = _createTitle(resolvedTranscript);

    return Memory(
      originalTranscript: resolvedTranscript,
      title: title,
      summary: resolvedTranscript,
      spokenResponse: "Got it. I've saved that to your memories: $resolvedTranscript.",
      tags: tags,
      type: typeLabel,
      expiresAt: expiresAt,
      memoryType: memType,
      category: _detectCategory(resolvedTranscript),
      status: MemoryStatus.active,
      importanceScore: importance,
      redundancyScore: redundancyScore,
      temporalDecayScore: temporalDecay,
      contextualRelevanceScore: ctxRelevance,
      confidenceScore: confidence,
      memorabilityScore: mScore,
      decisionAction: action,
      source: source,
      embedding: EmbeddingService.embed(resolvedTranscript),
    );
  }

  /// Parses LLM output and validates with Hallucination Guard
  static Memory tryParseLLMOutput(
    String transcript,
    String llmOutput, {
    List<Memory>? existingMemories,
  }) {
    try {
      final startIndex = llmOutput.indexOf('{');
      final endIndex = llmOutput.lastIndexOf('}');

      if (startIndex != -1 && endIndex != -1 && endIndex > startIndex) {
        final jsonString = llmOutput.substring(startIndex, endIndex + 1);
        final Map<String, dynamic> parsed = jsonDecode(jsonString);

        final summary = parsed['summary'] as String? ?? transcript;
        final title = parsed['title'] as String? ?? 'Memory Capture';
        final spokenResponse = parsed['spokenResponse'] as String?;
        final tags = (parsed['tags'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [];
        final type = parsed['type'] as String? ?? 'Note';

        // Hallucination Guard
        if (_isHallucinated(transcript, summary) || _isHallucinated(transcript, title)) {
          return buildFromTranscript(
            transcript: transcript,
            existingMemories: existingMemories,
          );
        }

        final base = buildFromTranscript(
          transcript: transcript,
          existingMemories: existingMemories,
        );

        final hasPlaceholderTags = tags.any((t) => t == 'tag1' || t == 'tag2' || t == 'tag3');
        final finalTags = hasPlaceholderTags ? base.tags : tags;

        return base.copyWith(
          title: title,
          summary: summary,
          spokenResponse: (base.needsNotifyMethodChoice || base.decisionAction == DecisionAction.askConfirmation)
              ? base.spokenResponse
              : (spokenResponse ?? base.spokenResponse),
          tags: finalTags,
          type: type,
        );
      }
    } catch (_) {
      // Fallback
    }

    return buildFromTranscript(
      transcript: transcript,
      existingMemories: existingMemories,
    );
  }

  static bool _isHallucinated(String transcript, String llmText) {
    if (llmText.isEmpty || transcript.isEmpty) return true;

    final transcriptWords = transcript
        .toLowerCase()
        .replaceAll(RegExp(r'[^\w\s]'), '')
        .split(RegExp(r'\s+'))
        .where((w) => w.length > 2)
        .toSet();

    final llmWords = llmText
        .toLowerCase()
        .replaceAll(RegExp(r'[^\w\s]'), '')
        .split(RegExp(r'\s+'))
        .where((w) => w.length > 2)
        .toSet();

    if (transcriptWords.isEmpty) return true;

    final overlap = transcriptWords.intersection(llmWords).length;
    final ratio = overlap / transcriptWords.length;

    final templateMarkers = ['short title', 'tag1', 'tag2', '1 sentence summary'];
    final lowerText = llmText.toLowerCase();
    for (final marker in templateMarkers) {
      if (lowerText.contains(marker)) return true;
    }

    return ratio < 0.30;
  }

  static String _detectType(String text) {
    final lower = text.toLowerCase();
    if (lower.contains('remind') || lower.contains('remember') ||
        lower.contains("don't forget") || lower.contains('remaind')) {
      return 'Reminder';
    }
    if (lower.contains('idea') || lower.contains('think we') ||
        lower.contains('what if')) {
      return 'Idea';
    }
    if (lower.contains('todo') || lower.contains('need to') ||
        lower.contains('have to') || lower.contains('must')) {
      return 'Task';
    }
    return 'Note';
  }

  static MemoryCategory _detectCategory(String text) {
    final lower = text.toLowerCase();
    if (lower.contains('medicine') || lower.contains('doctor') || lower.contains('hospital') ||
        lower.contains('pills') || lower.contains('health') || lower.contains('water')) {
      return MemoryCategory.health;
    }
    if (lower.contains('office') || lower.contains('project') || lower.contains('meeting') ||
        lower.contains('boss') || lower.contains('client') || lower.contains('work')) {
      return MemoryCategory.work;
    }
    if (lower.contains('parked') || lower.contains('slot') || lower.contains('room') ||
        lower.contains('gate') || lower.contains('temporary') || lower.contains('hotel')) {
      return MemoryCategory.transient;
    }
    return MemoryCategory.general;
  }

  static List<String> _extractTags(String text) {
    final tags = <String>[];
    final lower = text.toLowerCase();

    if (lower.contains('tomorrow') || lower.contains('today') ||
        lower.contains('tonight') || lower.contains('morning') ||
        lower.contains('evening')) {
      tags.add('time-sensitive');
    }
    if (lower.contains('slot') || lower.contains('parking') || lower.contains('parked') ||
        lower.contains('office') || lower.contains('home') || lower.contains('hospital')) {
      tags.add('location');
    }
    if (lower.contains('call') || lower.contains('meet') || lower.contains('doctor')) {
      tags.add('people');
    }
    if (lower.contains('buy') || lower.contains('get') || lower.contains('take') || lower.contains('medicine')) {
      tags.add('errand');
    }
    return tags;
  }

  static String _createTitle(String text) {
    final words = text.trim().split(RegExp(r'\s+'));
    if (words.length <= 6) return text.trim();
    return '${words.take(6).join(' ')}...';
  }
}
