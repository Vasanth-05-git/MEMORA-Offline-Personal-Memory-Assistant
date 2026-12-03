import 'dart:math';

/// Offline Dense Sentence-Embedding & Cosine Similarity Engine (Section III-F, Eq. 2).
///
/// Maps utterances and queries into a 256-dimensional L2-normalized vector space
/// using semantic concept clusters (synonym projection) + word stems + character
/// trigrams so differently worded queries (e.g., "which speech recognition technology
/// did I choose?" vs "I decided to use Whisper.cpp for speech recognition") match
/// semantically without Internet access.
class EmbeddingService {
  EmbeddingService._();

  static const int dimension = 256;

  static const Set<String> _stopWords = {
    'i', 'me', 'my', 'myself', 'we', 'our', 'you', 'your', 'he', 'she', 'it',
    'they', 'them', 'their', 'the', 'a', 'an', 'and', 'or', 'but', 'in', 'on',
    'at', 'to', 'for', 'of', 'from', 'by', 'with', 'about', 'as', 'into', 'is',
    'are', 'was', 'were', 'be', 'been', 'being', 'have', 'has', 'had', 'do',
    'does', 'did', 'will', 'would', 'should', 'can', 'could', 'may', 'might',
    'this', 'that', 'these', 'those', 'there', 'here', 'where', 'what', 'when',
    'who', 'which', 'how', 'why', 'please', 'just', 'very', 'too', 'also',
    'tell', 'find', 'show', 'check', 'search', 'recall', 'chose', 'choose',
    'use', 'used', 'using', 'say', 'said',
  };

  /// Domain/concept clusters placed in dedicated semantic buckets (indices 0..47)
  /// so paraphrases and synonyms align strongly in embedding space.
  static const List<List<String>> _semanticClusters = [
    ['speech', 'voice', 'audio', 'recognition', 'transcribe', 'transcription', 'whisper', 'stt', 'microphone', 'mic', 'talk', 'speak'],
    ['model', 'llm', 'language', 'ai', 'qwen', 'assistant', 'offline', 'neural', 'onnx', 'quantized', 'engine', 'technology'],
    ['tts', 'synthesis', 'piper', 'norman', 'playback', 'sound', 'read', 'speaker'],
    ['car', 'vehicle', 'park', 'parked', 'parking', 'slot', 'garage', 'bay', 'bike', 'scooter', 'spot'],
    ['medicine', 'pill', 'tablet', 'medication', 'drug', 'dose', 'vitamin', 'doctor', 'hospital', 'health', 'clinic', 'appointment'],
    ['project', 'code', 'app', 'flutter', 'dart', 'android', 'java', 'python', 'database', 'sqlite', 'hive', 'encryption', 'memora'],
    ['preference', 'favorite', 'favourite', 'prefer', 'like', 'love', 'enjoy', 'hate', 'dislike', 'habit'],
    ['remind', 'reminder', 'alert', 'alarm', 'notify', 'prompt', 'schedule', 'task', 'todo', 'deadline', 'daily', 'weekly'],
    ['password', 'pin', 'passcode', 'code', 'key', 'secret', 'login', 'wifi', 'bank', 'account', 'otp'],
    ['location', 'room', 'hotel', 'flight', 'gate', 'seat', 'locker', 'address', 'home', 'office', 'floor', 'building'],
    ['food', 'coffee', 'tea', 'breakfast', 'lunch', 'dinner', 'eat', 'drink', 'water', 'restaurant', 'groceries', 'buy', 'milk'],
    ['study', 'exam', 'dsa', 'practice', 'learn', 'read', 'book', 'assignment', 'college', 'class', 'lecture', 'meeting'],
    ['birthday', 'anniversary', 'family', 'friend', 'mom', 'dad', 'alex', 'call', 'phone', 'email', 'contact'],
    ['money', 'pay', 'payment', 'bill', 'rent', 'price', 'cost', 'wallet', 'card', 'ticket'],
  ];

  /// Compute a 256-dimensional L2-normalized semantic embedding vector for [text].
  static List<double> embed(String text) {
    final vec = List<double>.filled(dimension, 0.0);
    final lower = text.toLowerCase().replaceAll(RegExp(r'[^\w\s]'), ' ');
    final rawTokens = lower.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    if (rawTokens.isEmpty) return vec;

    final tokens = rawTokens.where((t) => t.length > 1 && !_stopWords.contains(t)).toList();
    final effectiveTokens = tokens.isEmpty ? rawTokens : tokens;

    // 1. Project semantic concept clusters into dedicated dimensions (0..55)
    for (int c = 0; c < _semanticClusters.length; c++) {
      final cluster = _semanticClusters[c];
      for (final token in effectiveTokens) {
        for (final keyword in cluster) {
          if (token == keyword ||
              (token.length >= 4 && keyword.startsWith(token)) ||
              (keyword.length >= 4 && token.startsWith(keyword))) {
            final idx = (c * 4) % 56;
            vec[idx] += 2.2;
            vec[(idx + 1) % 56] += 1.4;
          }
        }
      }
    }

    // 2. Project exact word tokens, stemmed prefixes, and character trigrams into [56..255]
    const int hashStart = 56;
    const int hashSpan = dimension - hashStart; // 200 buckets

    for (final token in effectiveTokens) {
      // Exact word hash
      final wordIdx = hashStart + (_fnv1a('w:$token') % hashSpan);
      vec[wordIdx] += 2.0;

      // Stemmed prefix hash (helps "parked" <-> "parking", "remind" <-> "reminder")
      if (token.length >= 4) {
        final stem = token.substring(0, min(token.length, 5));
        final stemIdx = hashStart + (_fnv1a('s:$stem') % hashSpan);
        vec[stemIdx] += 1.3;
      }

      // Character 3-grams for subword resilience
      if (token.length >= 3) {
        final padded = '^$token\$';
        for (int i = 0; i <= padded.length - 3; i++) {
          final tri = padded.substring(i, i + 3);
          final triIdx = hashStart + (_fnv1a('g:$tri') % hashSpan);
          vec[triIdx] += 0.45;
        }
      }
    }

    // 3. L2 normalization
    double normSq = 0.0;
    for (final v in vec) {
      normSq += v * v;
    }
    if (normSq <= 0.0) return vec;
    final invNorm = 1.0 / sqrt(normSq);
    for (int i = 0; i < dimension; i++) {
      vec[i] = vec[i] * invNorm;
    }
    return vec;
  }

  /// Cosine similarity (Equation 2): (Eq · Em) / (||Eq|| · ||Em||)
  static double cosineSimilarity(List<double> a, List<double> b) {
    if (a.isEmpty || b.isEmpty) return 0.0;
    final len = min(a.length, b.length);
    double dot = 0.0;
    double normA = 0.0;
    double normB = 0.0;
    for (int i = 0; i < len; i++) {
      final va = a[i];
      final vb = b[i];
      dot += va * vb;
      normA += va * va;
      normB += vb * vb;
    }
    if (normA <= 0.0 || normB <= 0.0) return 0.0;
    return (dot / (sqrt(normA) * sqrt(normB))).clamp(-1.0, 1.0);
  }

  static int _fnv1a(String input) {
    int hash = 0x811c9dc5;
    for (int i = 0; i < input.length; i++) {
      hash ^= input.codeUnitAt(i);
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash;
  }
}

