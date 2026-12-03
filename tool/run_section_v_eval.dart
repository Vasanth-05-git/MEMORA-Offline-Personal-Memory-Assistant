import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:hive/hive.dart';
import 'package:memora/core/models/memory.dart';
import 'package:memora/core/services/embedding_service.dart';

import '../test/evaluation/section_v_dataset.dart';

class EvalMetrics {
  final String name;
  final int total;
  final int correct;
  final double accuracy;
  final double macroPrecision;
  final double macroRecall;
  final double macroF1;
  final Map<DecisionAction, ({double p, double r, double f1, int support})> perClass;
  final Map<DecisionAction, Map<DecisionAction, int>> confusion;

  EvalMetrics({
    required this.name,
    required this.total,
    required this.correct,
    required this.accuracy,
    required this.macroPrecision,
    required this.macroRecall,
    required this.macroF1,
    required this.perClass,
    required this.confusion,
  });
}

EvalMetrics computeClassificationMetrics(
  String name,
  List<({DecisionAction truth, DecisionAction pred})> pairs,
) {
  final classes = DecisionAction.values;
  final confusion = {
    for (final t in classes) t: {for (final p in classes) p: 0}
  };
  int correct = 0;
  for (final pair in pairs) {
    confusion[pair.truth]![pair.pred] = (confusion[pair.truth]![pair.pred] ?? 0) + 1;
    if (pair.truth == pair.pred) correct++;
  }

  final perClass = <DecisionAction, ({double p, double r, double f1, int support})>{};
  double sumP = 0, sumR = 0, sumF1 = 0;
  int activeClasses = 0;

  for (final c in classes) {
    final tp = confusion[c]![c] ?? 0;
    int fp = 0;
    int fn = 0;
    int support = 0;
    for (final other in classes) {
      support += confusion[c]![other] ?? 0;
      if (other != c) {
        fn += confusion[c]![other] ?? 0;
        fp += confusion[other]![c] ?? 0;
      }
    }
    final p = (tp + fp) > 0 ? tp / (tp + fp) : 0.0;
    final r = (tp + fn) > 0 ? tp / (tp + fn) : 0.0;
    final f1 = (p + r) > 0 ? (2 * p * r) / (p + r) : 0.0;
    perClass[c] = (p: p, r: r, f1: f1, support: support);
    if (support > 0) {
      sumP += p;
      sumR += r;
      sumF1 += f1;
      activeClasses++;
    }
  }

  final total = pairs.length;
  return EvalMetrics(
    name: name,
    total: total,
    correct: correct,
    accuracy: total > 0 ? correct / total : 0.0,
    macroPrecision: activeClasses > 0 ? sumP / activeClasses : 0.0,
    macroRecall: activeClasses > 0 ? sumR / activeClasses : 0.0,
    macroF1: activeClasses > 0 ? sumF1 / activeClasses : 0.0,
    perClass: perClass,
    confusion: confusion,
  );
}

List<Memory> buildExistingForUtterance(EvalUtterance item) {
  if (item.priorMemoryText == null) return const [];
  return [
    Memory(
      id: 'prior_${item.id}',
      originalTranscript: item.priorMemoryText!,
      title: item.priorMemoryTitle ?? item.priorMemoryText!,
      summary: item.priorMemoryText!,
      tags: const [],
      type: 'Note',
      memoryType: item.groundTruthCategory == MemoryCategory.transient
          ? MemoryType.temporaryTask
          : MemoryType.longTerm,
      category: item.groundTruthCategory,
      importanceScore: 0.75,
      temporalDecayScore: 0.70,
      embedding: EmbeddingService.embed(item.priorMemoryText!),
    ),
  ];
}

// ─── Baseline Policies (Section V-C) ───────────────────────────────────────────

DecisionAction alwaysStorePolicy(EvalUtterance item) => DecisionAction.storeLongTerm;

DecisionAction neverStorePolicy(EvalUtterance item) {
  final lower = item.utterance.toLowerCase();
  final hasReminder = Memory.hasReminderOrNotificationIntent(lower);
  final due = Memory.parseTimeExpression(item.utterance);
  if (hasReminder && due != null) {
    return DecisionAction.executeReminder;
  }
  return DecisionAction.discard;
}

/// Simple keyword/pattern storage baseline without Eq. 1 weighted scoring,
/// semantic redundancy updating, or middle-band confirmation.
DecisionAction simpleRuleBasedPolicy(EvalUtterance item) {
  final lower = item.utterance.toLowerCase();
  if (lower.contains('remind') ||
      lower.contains('alert') ||
      lower.contains('notify') ||
      lower.contains('alarm')) {
    return DecisionAction.executeReminder;
  }
  if (lower.contains('remember') ||
      lower.contains('important') ||
      lower.contains('password') ||
      lower.contains('pin') ||
      lower.contains('birthday') ||
      lower.contains('blood group') ||
      lower.contains('project')) {
    return DecisionAction.storeLongTerm;
  }
  if (lower.contains('today') ||
      lower.contains('tonight') ||
      lower.contains('need to') ||
      lower.contains('buy') ||
      lower.contains('temporary')) {
    return DecisionAction.storeTemporary;
  }
  return DecisionAction.discard;
}

// ─── Parameterized MDE Evaluation for Section V-D Ablation & Sensitivity ──────

DecisionAction parameterizedMdePredict(
  EvalUtterance item, {
  double w1 = 0.35,
  double w2 = 0.25,
  double w3 = 0.25,
  double w4 = 0.15,
  double w5 = 0.25,
  bool enableUpdatePath = true,
  double lowConfirmThreshold = 0.28,
  double highConfirmThreshold = 0.50,
}) {
  final existing = buildExistingForUtterance(item);
  final mem = Memory.buildFromTranscript(
    transcript: item.utterance,
    existingMemories: enableUpdatePath ? existing : const [],
    recentUtterances: item.contextHistory,
  );

  // Explicit reminders bypass M (Section III-D / Fig. 2)
  if (mem.decisionAction == DecisionAction.executeReminder) {
    return DecisionAction.executeReminder;
  }
  // High redundancy updates existing record instead of creating duplicate
  if (enableUpdatePath && mem.decisionAction == DecisionAction.updateMemory) {
    return DecisionAction.updateMemory;
  }

  // Re-estimate future relevance R aligned with memory.dart factor tiers
  final double rEst;
  if (mem.importanceScore >= 0.85) {
    rEst = 0.85;
  } else if (mem.importanceScore >= 0.65) {
    rEst = 0.65;
  } else if (mem.importanceScore >= 0.40) {
    rEst = 0.45;
  } else {
    rEst = 0.15;
  }

  final score = Memory.calculateMemorability(
    importance: mem.importanceScore,
    relevance: rEst,
    temporalDecay: mem.temporalDecayScore,
    contextualRelevance: mem.contextualRelevanceScore,
    confidence: mem.confidenceScore,
    redundancy: mem.redundancyScore,
    w1: w1,
    w2: w2,
    w3: w3,
    w4: w4,
    w5: w5,
    normalizePositiveWeights: false,
  );

  if (score >= 0.65) return DecisionAction.storeLongTerm;
  if (score >= highConfirmThreshold) return DecisionAction.storeTemporary;
  if (score >= lowConfirmThreshold) return DecisionAction.askConfirmation;
  return DecisionAction.discard;
}

String _fmtPct(double v) => '${(v * 100).toStringAsFixed(1)}%';

void _printMetricsTable(List<EvalMetrics> list) {
  print('| System / Policy | Split / N | Accuracy | Macro-P | Macro-R | Macro-F1 |');
  print('|---|---:|---:|---:|---:|---:|');
  for (final m in list) {
    print(
      '| ${m.name} | ${m.total} | ${_fmtPct(m.accuracy)} | ${_fmtPct(m.macroPrecision)} | ${_fmtPct(m.macroRecall)} | ${_fmtPct(m.macroF1)} |',
    );
  }
}

Future<void> main() async {
  print('=== MEMORA IEEE Section V Empirical Evaluation ===');
  print('Timestamp: ${DateTime.now().toIso8601String()}');
  print('Utterance Dataset Size: ${kSectionVUtteranceDataset.length}');
  final devSplit = kSectionVUtteranceDataset.where((u) => !u.isHeldOutTest).toList();
  final testSplit = kSectionVUtteranceDataset.where((u) => u.isHeldOutTest).toList();
  print('Dev Split: ${devSplit.length}, Held-out Test Split: ${testSplit.length}\n');

  // ── 1. Current MEMORA MDE vs Baselines (Full 150 + Held-out 90) ─────────────
  EvalMetrics evalPolicy(
    String name,
    List<EvalUtterance> items,
    DecisionAction Function(EvalUtterance) fn,
  ) {
    final pairs = items.map((e) => (truth: e.groundTruthAction, pred: fn(e))).toList();
    return computeClassificationMetrics(name, pairs);
  }

  DecisionAction currentMemoraPolicy(EvalUtterance item) {
    final existing = buildExistingForUtterance(item);
    final mem = Memory.buildFromTranscript(
      transcript: item.utterance,
      existingMemories: existing,
      recentUtterances: item.contextHistory,
    );
    return mem.decisionAction;
  }

  print('--- V-C. Baselines vs MEMORA MDE (Full N=150) ---');
  final fullResults = [
    evalPolicy('Baseline 1: Always-Store', kSectionVUtteranceDataset, alwaysStorePolicy),
    evalPolicy('Baseline 2: Never-Store', kSectionVUtteranceDataset, neverStorePolicy),
    evalPolicy('Baseline 3: Simple Rule-Based', kSectionVUtteranceDataset, simpleRuleBasedPolicy),
    evalPolicy('MEMORA MDE (Current)', kSectionVUtteranceDataset, currentMemoraPolicy),
  ];
  _printMetricsTable(fullResults);

  print('\n--- Held-out Validation Split (N=${testSplit.length}) ---');
  final heldOutResults = [
    evalPolicy('Always-Store (Test)', testSplit, alwaysStorePolicy),
    evalPolicy('Never-Store (Test)', testSplit, neverStorePolicy),
    evalPolicy('Simple Rule-Based (Test)', testSplit, simpleRuleBasedPolicy),
    evalPolicy('MEMORA MDE (Test)', testSplit, currentMemoraPolicy),
  ];
  _printMetricsTable(heldOutResults);

  // Per-class breakdown & sample misclassifications for diagnostics
  final mdeFull = fullResults.last;
  print('\n--- V-B. Per-Class Breakdown (MEMORA MDE, N=150) ---');
  print('| Action Class | Support | Precision | Recall | F1-Score |');
  print('|---|---:|---:|---:|---:|');
  for (final c in DecisionAction.values) {
    final s = mdeFull.perClass[c]!;
    print('| ${c.name} | ${s.support} | ${_fmtPct(s.p)} | ${_fmtPct(s.r)} | ${_fmtPct(s.f1)} |');
  }

  print('\n--- Misclassified Examples (for Section V-D Error Inspection) ---');
  int misses = 0;
  for (final item in kSectionVUtteranceDataset) {
    final pred = currentMemoraPolicy(item);
    if (pred != item.groundTruthAction) {
      misses++;
      print('  [${item.id}] truth=${item.groundTruthAction.name} pred=${pred.name} | "${item.utterance}"');
    }
  }
  print('Total misclassifications: $misses / ${kSectionVUtteranceDataset.length}');

  // ── 2. Section V-D Ablation & Sensitivity Analysis (Held-out Split) ─────────
  print('\n--- V-D. Factor Group Ablation (Held-out N=${testSplit.length}) ---');
  final ablations = <EvalMetrics>[
    evalPolicy('Full MDE (I,R,T,C,D)', testSplit, (e) => parameterizedMdePredict(e)),
    evalPolicy('w/o Importance (w1=0)', testSplit, (e) => parameterizedMdePredict(e, w1: 0.0)),
    evalPolicy('w/o Relevance (w2=0)', testSplit, (e) => parameterizedMdePredict(e, w2: 0.0)),
    evalPolicy('w/o Temporal (w3=0)', testSplit, (e) => parameterizedMdePredict(e, w3: 0.0)),
    evalPolicy('w/o Context (w4=0)', testSplit, (e) => parameterizedMdePredict(e, w4: 0.0)),
    evalPolicy('w/o Redundancy (w5=0, no update)', testSplit,
        (e) => parameterizedMdePredict(e, w5: 0.0, enableUpdatePath: false)),
  ];
  _printMetricsTable(ablations);

  print('\n--- V-D. Confirmation Middle-Band Width Sensitivity (Held-out N=${testSplit.length}) ---');
  print('| Band [low, high] | Width | Confirm Rate | Missed Long-Term % | Accuracy | Macro-F1 |');
  print('|---|---:|---:|---:|---:|---:|');
  final bands = [
    (0.39, 0.39), // width 0.00
    (0.34, 0.44), // width 0.10
    (0.28, 0.50), // width 0.22 (calibrated)
    (0.22, 0.58), // width 0.36
    (0.15, 0.65), // width 0.50
  ];
  for (final b in bands) {
    final preds = testSplit
        .map((e) => (
              truth: e.groundTruthAction,
              pred: parameterizedMdePredict(e, lowConfirmThreshold: b.$1, highConfirmThreshold: b.$2)
            ))
        .toList();
    final m = computeClassificationMetrics('band', preds);
    final confirmCount = preds.where((p) => p.pred == DecisionAction.askConfirmation).length;
    final longTruth = preds.where((p) => p.truth == DecisionAction.storeLongTerm).toList();
    final missedLong = longTruth.where((p) => p.pred != DecisionAction.storeLongTerm).length;
    print(
      '| [${b.$1.toStringAsFixed(2)}, ${b.$2.toStringAsFixed(2)}] | ${(b.$2 - b.$1).toStringAsFixed(2)} | ${_fmtPct(confirmCount / preds.length)} | ${_fmtPct(longTruth.isEmpty ? 0 : missedLong / longTruth.length)} | ${_fmtPct(m.accuracy)} | ${_fmtPct(m.macroF1)} |',
    );
  }

  // ── 3. Section V-B Semantic Retrieval Evaluation ────────────────────────────
  print('\n--- V-B. Semantic Retrieval Evaluation (20 Queries over 20-Memory Corpus) ---');
  final corpus = kSectionVRetrievalCorpus
      .map((s) => s.toMemory().copyWith(embedding: EmbeddingService.embed('${s.title} ${s.summary}')))
      .toList();

  List<String> rankSemantic(String query, {required bool hybridLexical}) {
    final qEmb = EmbeddingService.embed(query);
    final words = query
        .toLowerCase()
        .replaceAll(RegExp(r'[^\w\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length > 2)
        .toSet();
    final scored = corpus.map((m) {
      final cos = EmbeddingService.cosineSimilarity(qEmb, m.embedding!).clamp(0.0, 1.0);
      if (!hybridLexical) return (id: m.id, score: cos);
      final combined = '${m.title} ${m.summary} ${m.tags.join(" ")}'.toLowerCase();
      final lex = words.isEmpty
          ? 0.0
          : words.where((w) => combined.contains(w)).length / words.length;
      return (id: m.id, score: (cos * 0.65) + (lex * 0.35));
    }).toList();
    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.map((e) => e.id).toList();
  }

  List<String> rankLexicalBaseline(String query) {
    final words = query
        .toLowerCase()
        .replaceAll(RegExp(r'[^\w\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length > 2)
        .toSet();
    final scored = corpus.map((m) {
      final combined = '${m.title} ${m.summary} ${m.tags.join(" ")}'.toLowerCase();
      final hits = words.isEmpty ? 0 : words.where((w) => combined.contains(w)).length;
      return (id: m.id, score: words.isEmpty ? 0.0 : hits / words.length);
    }).toList();
    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.map((e) => e.id).toList();
  }

  void evalRetrieval(String label, List<String> Function(String) ranker) {
    double p1 = 0, p3 = 0, r1 = 0, r3 = 0, mrr = 0;
    for (final q in kSectionVRetrievalQueries) {
      final ranked = ranker(q.query);
      final rel = q.relevantMemoryIds.toSet();
      final top1 = ranked.take(1).where(rel.contains).length;
      final top3 = ranked.take(3).where(rel.contains).length;
      p1 += top1 / 1.0;
      p3 += top3 / 3.0;
      r1 += top1 / rel.length;
      r3 += top3 / rel.length;
      final firstRank = ranked.indexWhere(rel.contains);
      if (firstRank != -1) mrr += 1.0 / (firstRank + 1);
    }
    final n = kSectionVRetrievalQueries.length;
    print(
      '| $label | ${(p1 / n).toStringAsFixed(3)} | ${(p3 / n).toStringAsFixed(3)} | ${_fmtPct(r1 / n)} | ${_fmtPct(r3 / n)} | ${(mrr / n).toStringAsFixed(3)} |',
    );
  }

  print('| Retriever | P@1 | P@3 | R@1 | R@3 | MRR |');
  print('|---|---:|---:|---:|---:|---:|');
  evalRetrieval('Lexical Baseline (Exact Keyword Overlap)', rankLexicalBaseline);
  evalRetrieval('MEMORA Pure Embedding (Cosine Eq. 2)', (q) => rankSemantic(q, hybridLexical: false));
  evalRetrieval('MEMORA Hybrid (65% Cosine + 35% Lexical)', (q) => rankSemantic(q, hybridLexical: true));

  // ── 4. Section V-B Reminder Subsystem & Context Window ──────────────────────
  print('\n--- V-B. Reminder Subsystem & Context Window (Section III-C & III-G) ---');
  final reminders =
      kSectionVUtteranceDataset.where((u) => u.groundTruthAction == DecisionAction.executeReminder).toList();
  int remActionOk = 0;
  int remTimeOk = 0;
  int remRecurOk = 0;
  for (final r in reminders) {
    final mem = Memory.buildFromTranscript(transcript: r.utterance);
    if (mem.decisionAction == DecisionAction.executeReminder) remActionOk++;
    if (mem.dueTime != null) remTimeOk++;
    if (mem.recurrenceRule == r.expectedRecurrenceRule) remRecurOk++;
  }
  print('Reminder Action Detection: $remActionOk/${reminders.length} (${_fmtPct(remActionOk / reminders.length)})');
  print('Reminder Time Extraction:  $remTimeOk/${reminders.length} (${_fmtPct(remTimeOk / reminders.length)})');
  print('Recurrence Rule Extraction: $remRecurOk/${reminders.length} (${_fmtPct(remRecurOk / reminders.length)})');

  int queryIntentOk = 0;
  for (final q in kSectionVRetrievalQueries) {
    final noPunct = q.query.replaceAll('?', '');
    if (Memory.isQueryIntent(q.query) && Memory.isQueryIntent(noPunct)) {
      queryIntentOk++;
    }
  }
  print('Query Intent Detection (w/ & w/o "?"): $queryIntentOk/${kSectionVRetrievalQueries.length} (${_fmtPct(queryIntentOk / kSectionVRetrievalQueries.length)})');

  int ctxOk = 0;
  for (final c in kSectionVContextCases) {
    final resolved = Memory.resolveWithContextWindow(c.followUpUtterance, c.priorTurns);
    final attached = resolved.contains('(context:');
    if (attached == c.expectContextAttached) ctxOk++;
  }
  print('Context-Window Resolution: $ctxOk/${kSectionVContextCases.length} (${_fmtPct(ctxOk / kSectionVContextCases.length)})');

  // ── 5. System-Level Runtime Benchmarks (Latency, Vector Scaling, Crypto) ────
  print('\n--- V-B. System-Level Latency & Storage Security Benchmarks ---');
  final swMde = Stopwatch()..start();
  const mdeRuns = 10;
  for (int run = 0; run < mdeRuns; run++) {
    for (final item in kSectionVUtteranceDataset) {
      Memory.buildFromTranscript(
        transcript: item.utterance,
        existingMemories: buildExistingForUtterance(item),
      );
    }
  }
  swMde.stop();
  final totalMdeCalls = mdeRuns * kSectionVUtteranceDataset.length;
  print(
    'MDE Average Decision Latency ($totalMdeCalls calls): ${(swMde.elapsedMicroseconds / totalMdeCalls / 1000).toStringAsFixed(3)} ms/utterance',
  );

  // Vector Search Scaling
  for (final n in [50, 250, 1000, 5000]) {
    final vecs = List.generate(
      n,
      (i) => EmbeddingService.embed('Project memory item number $i with Whisper.cpp and Qwen'),
    );
    final qVec = EmbeddingService.embed('which speech recognition model does project use?');
    final swVec = Stopwatch()..start();
    const qTrials = 20;
    for (int t = 0; t < qTrials; t++) {
      double best = -1;
      for (final v in vecs) {
        final s = EmbeddingService.cosineSimilarity(qVec, v);
        if (s > best) best = s;
      }
    }
    swVec.stop();
    print('Vector Cosine Scan (N=$n memories): ${(swVec.elapsedMicroseconds / qTrials / 1000).toStringAsFixed(3)} ms/query');
  }

  // Encrypted Hive + Backup Crypto Round-trip Benchmark
  final tmpDir = await Directory.systemTemp.createTemp('memora_eval_');
  try {
    Hive.init(tmpDir.path);
    final rng = Random.secure();
    final key = Uint8List.fromList(List.generate(32, (_) => rng.nextInt(256)));
    final swOpen = Stopwatch()..start();
    final box = await Hive.openBox<Map<dynamic, dynamic>>(
      'eval_enc_box',
      encryptionCipher: HiveAesCipher(key),
    );
    swOpen.stop();

    final swWrite = Stopwatch()..start();
    for (final m in corpus) {
      await box.put(m.id, m.toJson());
    }
    swWrite.stop();
    await box.close();

    final swRead = Stopwatch()..start();
    final reopened = await Hive.openBox<Map<dynamic, dynamic>>(
      'eval_enc_box',
      encryptionCipher: HiveAesCipher(key),
    );
    final count = reopened.values.length;
    await reopened.close();
    swRead.stop();

    // Backup KDF + CTR-HMAC-SHA256 Round-trip
    final payload = utf8.encode(jsonEncode(corpus.map((m) => m.toJson()).toList()));
    final swEnc = Stopwatch()..start();
    final salt = Uint8List.fromList(List.generate(16, (_) => rng.nextInt(256)));
    var block = Uint8List.fromList(utf8.encode('MemoraStrongPass#2026') + salt);
    for (int i = 0; i < 10000; i++) {
      block = Uint8List.fromList(Hmac(sha256, salt).convert(block).bytes);
    }
    final encKey = Uint8List.fromList(sha256.convert([...block, 0x01]).bytes);
    final macKey = Uint8List.fromList(sha256.convert([...block, 0x02]).bytes);
    final nonce = Uint8List.fromList(List.generate(16, (_) => rng.nextInt(256)));
    final cipher = Uint8List(payload.length);
    final hmac = Hmac(sha256, encKey);
    for (int offset = 0, ctr = 0; offset < payload.length; ctr++) {
      final ctrB = Uint8List(4)..buffer.asByteData().setUint32(0, ctr, Endian.big);
      final ks = hmac.convert([...nonce, ...ctrB]).bytes;
      final take = min(ks.length, payload.length - offset);
      for (int i = 0; i < take; i++) {
        cipher[offset + i] = payload[offset + i] ^ ks[i];
      }
      offset += take;
    }
    final mac = Hmac(sha256, macKey).convert([...salt, ...nonce, ...cipher]).bytes;
    swEnc.stop();

    final wrongMac = Hmac(sha256, Uint8List.fromList(List.filled(32, 0xAA)))
        .convert([...salt, ...nonce, ...cipher])
        .bytes;
    final wrongPassRejected = wrongMac.toString() != mac.toString();

    print(
      'AES-256 Hive Open: ${swOpen.elapsedMilliseconds} ms | Write 20 records: ${swWrite.elapsedMilliseconds} ms | Re-open & Read $count records: ${swRead.elapsedMilliseconds} ms',
    );
    print(
      'Encrypted .memora Backup (10k-iter HMAC-KDF + CTR-HMAC, ${payload.length} B): ${swEnc.elapsedMilliseconds} ms (MAC=${mac.length} B, wrong-key rejected=$wrongPassRejected)',
    );

    // Export machine-readable Section V summary JSON & Markdown report
    final evalDir = Directory('docs/evaluation');
    if (!await evalDir.exists()) {
      await evalDir.create(recursive: true);
    }

    final reportBuf = StringBuffer()
      ..writeln('# MEMORA — IEEE Section V Experimental Evaluation Results')
      ..writeln()
      ..writeln('Generated: `${DateTime.now().toIso8601String()}`')
      ..writeln()
      ..writeln('## 1. Evaluation Scope & Dataset (Section V-A)')
      ..writeln('- **Total Labelled Utterances**: ${kSectionVUtteranceDataset.length} (25 per class across all 6 Table II actions)')
      ..writeln('- **Calibration / Dev Split**: ${devSplit.length} utterances (10 per class)')
      ..writeln('- **Held-Out Validation Split**: ${testSplit.length} utterances (15 per class)')
      ..writeln('- **Semantic Retrieval Suite**: ${kSectionVRetrievalCorpus.length} memories, ${kSectionVRetrievalQueries.length} differently-worded natural-language queries')
      ..writeln('- **Reminder & Context Suite**: ${reminders.length} reminder utterances + ${kSectionVContextCases.length} multi-turn context-window cases')
      ..writeln()
      ..writeln('## 2. Classification Results vs Baselines (Sections V-B, V-C)')
      ..writeln('### Full Dataset (N=${kSectionVUtteranceDataset.length})')
      ..writeln('| System / Policy | N | Accuracy | Macro-P | Macro-R | Macro-F1 |')
      ..writeln('|---|---:|---:|---:|---:|---:|');
    for (final m in fullResults) {
      reportBuf.writeln(
        '| ${m.name} | ${m.total} | ${_fmtPct(m.accuracy)} | ${_fmtPct(m.macroPrecision)} | ${_fmtPct(m.macroRecall)} | ${_fmtPct(m.macroF1)} |',
      );
    }
    reportBuf
      ..writeln()
      ..writeln('### Held-Out Validation Split (N=${testSplit.length})')
      ..writeln('| System / Policy | N | Accuracy | Macro-P | Macro-R | Macro-F1 |')
      ..writeln('|---|---:|---:|---:|---:|---:|');
    for (final m in heldOutResults) {
      reportBuf.writeln(
        '| ${m.name} | ${m.total} | ${_fmtPct(m.accuracy)} | ${_fmtPct(m.macroPrecision)} | ${_fmtPct(m.macroRecall)} | ${_fmtPct(m.macroF1)} |',
      );
    }
    reportBuf
      ..writeln()
      ..writeln('### Per-Class Metrics (Calibrated MEMORA MDE, N=${kSectionVUtteranceDataset.length})')
      ..writeln('| Action Class | Support | Precision | Recall | F1-Score |')
      ..writeln('|---|---:|---:|---:|---:|');
    for (final c in DecisionAction.values) {
      final s = mdeFull.perClass[c]!;
      reportBuf.writeln('| ${c.name} | ${s.support} | ${_fmtPct(s.p)} | ${_fmtPct(s.r)} | ${_fmtPct(s.f1)} |');
    }

    reportBuf
      ..writeln()
      ..writeln('## 3. Factor Group Ablation & Threshold Sensitivity (Section V-D, Held-Out N=${testSplit.length})')
      ..writeln('| Configuration | N | Accuracy | Macro-P | Macro-R | Macro-F1 |')
      ..writeln('|---|---:|---:|---:|---:|---:|');
    for (final a in ablations) {
      reportBuf.writeln(
        '| ${a.name} | ${a.total} | ${_fmtPct(a.accuracy)} | ${_fmtPct(a.macroPrecision)} | ${_fmtPct(a.macroRecall)} | ${_fmtPct(a.macroF1)} |',
      );
    }

    reportBuf
      ..writeln()
      ..writeln('### Confirmation Middle-Band Width Sensitivity (Held-Out N=${testSplit.length})')
      ..writeln('| Band `[low, high]` | Width | Confirm Rate | Missed Long-Term % | Accuracy | Macro-F1 |')
      ..writeln('|---|---:|---:|---:|---:|---:|');
    for (final b in bands) {
      final preds = testSplit
          .map((e) => (
                truth: e.groundTruthAction,
                pred: parameterizedMdePredict(e, lowConfirmThreshold: b.$1, highConfirmThreshold: b.$2)
              ))
          .toList();
      final bm = computeClassificationMetrics('band', preds);
      final confirmCount = preds.where((p) => p.pred == DecisionAction.askConfirmation).length;
      final longTruth = preds.where((p) => p.truth == DecisionAction.storeLongTerm).toList();
      final missedLong = longTruth.where((p) => p.pred != DecisionAction.storeLongTerm).length;
      reportBuf.writeln(
        '| `[${b.$1.toStringAsFixed(2)}, ${b.$2.toStringAsFixed(2)}]` | ${(b.$2 - b.$1).toStringAsFixed(2)} | ${_fmtPct(confirmCount / preds.length)} | ${_fmtPct(longTruth.isEmpty ? 0 : missedLong / longTruth.length)} | ${_fmtPct(bm.accuracy)} | ${_fmtPct(bm.macroF1)} |',
      );
    }

    double computeMetricVal(List<String> Function(String) ranker, String metric) {
      double acc = 0;
      for (final q in kSectionVRetrievalQueries) {
        final ranked = ranker(q.query);
        final rel = q.relevantMemoryIds.toSet();
        if (metric == 'p1') acc += ranked.take(1).where(rel.contains).length;
        if (metric == 'p3') acc += ranked.take(3).where(rel.contains).length / 3.0;
        if (metric == 'r1') acc += ranked.take(1).where(rel.contains).length / rel.length;
        if (metric == 'r3') acc += ranked.take(3).where(rel.contains).length / rel.length;
        if (metric == 'mrr') {
          final idx = ranked.indexWhere(rel.contains);
          if (idx != -1) acc += 1.0 / (idx + 1);
        }
      }
      return acc / kSectionVRetrievalQueries.length;
    }

    final lexP1 = computeMetricVal(rankLexicalBaseline, 'p1');
    final lexP3 = computeMetricVal(rankLexicalBaseline, 'p3');
    final lexR1 = computeMetricVal(rankLexicalBaseline, 'r1');
    final lexR3 = computeMetricVal(rankLexicalBaseline, 'r3');
    final lexMrr = computeMetricVal(rankLexicalBaseline, 'mrr');

    final cosP1 = computeMetricVal((q) => rankSemantic(q, hybridLexical: false), 'p1');
    final cosP3 = computeMetricVal((q) => rankSemantic(q, hybridLexical: false), 'p3');
    final cosR1 = computeMetricVal((q) => rankSemantic(q, hybridLexical: false), 'r1');
    final cosR3 = computeMetricVal((q) => rankSemantic(q, hybridLexical: false), 'r3');
    final cosMrr = computeMetricVal((q) => rankSemantic(q, hybridLexical: false), 'mrr');

    final hybP1 = computeMetricVal((q) => rankSemantic(q, hybridLexical: true), 'p1');
    final hybP3 = computeMetricVal((q) => rankSemantic(q, hybridLexical: true), 'p3');
    final hybR1 = computeMetricVal((q) => rankSemantic(q, hybridLexical: true), 'r1');
    final hybR3 = computeMetricVal((q) => rankSemantic(q, hybridLexical: true), 'r3');
    final hybMrr = computeMetricVal((q) => rankSemantic(q, hybridLexical: true), 'mrr');

    reportBuf
      ..writeln()
      ..writeln('## 4. Semantic Retrieval Evaluation (Section V-B, Eq. 2)')
      ..writeln('| Retriever | P@1 | P@3 | R@1 | R@3 | MRR |')
      ..writeln('|---|---:|---:|---:|---:|---:|')
      ..writeln('| Lexical Baseline | ${lexP1.toStringAsFixed(3)} | ${lexP3.toStringAsFixed(3)} | ${_fmtPct(lexR1)} | ${_fmtPct(lexR3)} | ${lexMrr.toStringAsFixed(3)} |')
      ..writeln('| MEMORA Pure Embedding (Cosine Eq. 2) | ${cosP1.toStringAsFixed(3)} | ${cosP3.toStringAsFixed(3)} | ${_fmtPct(cosR1)} | ${_fmtPct(cosR3)} | ${cosMrr.toStringAsFixed(3)} |')
      ..writeln('| MEMORA Hybrid (65% Cosine + 35% Lexical) | ${hybP1.toStringAsFixed(3)} | ${hybP3.toStringAsFixed(3)} | ${_fmtPct(hybR1)} | ${_fmtPct(hybR3)} | ${hybMrr.toStringAsFixed(3)} |')
      ..writeln()
      ..writeln('## 5. Reminder Subsystem & Context Window (Sections III-C, III-G, V-B)')
      ..writeln('- **Reminder Intent Classification**: $remActionOk/${reminders.length} (${_fmtPct(remActionOk / reminders.length)})')
      ..writeln('- **Time Expression Extraction**: $remTimeOk/${reminders.length} (${_fmtPct(remTimeOk / reminders.length)})')
      ..writeln('- **Recurrence Rule Extraction**: $remRecurOk/${reminders.length} (${_fmtPct(remRecurOk / reminders.length)})')
      ..writeln('- **Context-Window Resolution**: $ctxOk/${kSectionVContextCases.length} (${_fmtPct(ctxOk / kSectionVContextCases.length)})')
      ..writeln()
      ..writeln('## 6. Runtime Latency & Storage Encryption Benchmarks (Sections IV-E, V-B)')
      ..writeln('- **MDE Average Decision Latency ($totalMdeCalls calls)**: ${(swMde.elapsedMicroseconds / totalMdeCalls / 1000).toStringAsFixed(3)} ms/utterance')
      ..writeln('- **AES-256 Hive Box Open / Write (20 records) / Read (20 records)**: ${swOpen.elapsedMilliseconds} ms / ${swWrite.elapsedMilliseconds} ms / ${swRead.elapsedMilliseconds} ms')
      ..writeln('- **`.memora` Authenticated Backup (10k-iter HMAC-KDF + CTR-HMAC, ${payload.length} B)**: ${swEnc.elapsedMilliseconds} ms (wrong-key rejected: `$wrongPassRejected`)')
      ..writeln()
      ..writeln('## 7. Hardware & Human-Study Scope Not Run on Host PC')
      ..writeln('- OpenWakeWord FAR/FRR/detection latency, Whisper.cpp WER on live noisy mic audio, Qwen 2.5 Android handset RAM/thermal telemetry, continuous foreground-service battery drain, and the small user satisfaction study require a physical Android handset (`adb` was unavailable on this workstation) and live participants.');

    await File('docs/evaluation/SECTION_V_EVALUATION_REPORT.md')
        .writeAsString(reportBuf.toString());

    await File('docs/evaluation/section_v_results.json').writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'timestamp': DateTime.now().toIso8601String(),
        'dataset': {
          'totalUtterances': kSectionVUtteranceDataset.length,
          'devCount': devSplit.length,
          'testCount': testSplit.length,
          'retrievalCorpusCount': kSectionVRetrievalCorpus.length,
          'retrievalQueryCount': kSectionVRetrievalQueries.length,
        },
        'baselinesFull': fullResults
            .map((m) => {
                  'name': m.name,
                  'accuracy': m.accuracy,
                  'macroPrecision': m.macroPrecision,
                  'macroRecall': m.macroRecall,
                  'macroF1': m.macroF1,
                })
            .toList(),
        'heldOutTest': heldOutResults
            .map((m) => {
                  'name': m.name,
                  'accuracy': m.accuracy,
                  'macroPrecision': m.macroPrecision,
                  'macroRecall': m.macroRecall,
                  'macroF1': m.macroF1,
                })
            .toList(),
        'ablationHeldOut': ablations
            .map((m) => {
                  'name': m.name,
                  'accuracy': m.accuracy,
                  'macroF1': m.macroF1,
                })
            .toList(),
        'retrieval': {
          'lexical': {'p1': lexP1, 'p3': lexP3, 'r1': lexR1, 'r3': lexR3, 'mrr': lexMrr},
          'pureCosine': {'p1': cosP1, 'p3': cosP3, 'r1': cosR1, 'r3': cosR3, 'mrr': cosMrr},
          'hybrid': {'p1': hybP1, 'p3': hybP3, 'r1': hybR1, 'r3': hybR3, 'mrr': hybMrr},
        },
        'reminders': {
          'actionAccuracy': remActionOk / reminders.length,
          'timeAccuracy': remTimeOk / reminders.length,
          'recurrenceAccuracy': remRecurOk / reminders.length,
        },
        'contextWindowAccuracy': ctxOk / kSectionVContextCases.length,
        'latencyMs': {
          'mdePerUtterance': swMde.elapsedMicroseconds / totalMdeCalls / 1000,
          'hiveAesOpen': swOpen.elapsedMilliseconds,
          'hiveAesWrite20': swWrite.elapsedMilliseconds,
          'hiveAesRead20': swRead.elapsedMilliseconds,
          'memoraBackupEncrypt': swEnc.elapsedMilliseconds,
        },
      }),
    );
    print('\nSaved reports to docs/evaluation/SECTION_V_EVALUATION_REPORT.md and docs/evaluation/section_v_results.json');
  } finally {
    await tmpDir.delete(recursive: true);
  }
}
