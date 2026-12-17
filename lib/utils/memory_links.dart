import '../models/memory.dart';

class MemoryLinks {
  static const _stopWords = <String>{
    'the',
    'and',
    'for',
    'that',
    'with',
    'this',
    'from',
    'have',
    'your',
    'about',
    'note',
    'saved',
    'image',
    'photo',
    'screenshot',
    'voice',
    'memory',
    'untitled',
    'auto',
    'captured',
    'what',
    'when',
    'where',
    'will',
    'into',
    'been',
    'they',
    'them',
    'then',
    'just',
    'like',
    'some',
    'very',
    'more',
    'also',
    'than',
    'here',
    'there',
    'were',
    'was',
    'are',
  };

  /// Finds the top related memories for [target] using local tag, keyword,
  /// URL-host, and location similarity (works offline with zero API calls).
  static List<Memory> findRelatedMemories(
    Memory target,
    List<Memory> candidates, {
    int limit = 3,
    double minScore = 2.0,
  }) {
    final targetTags = _normalizeTags(target);
    final targetTokens = _extractTokens(target);
    final targetLocation = target.locationName?.toLowerCase().trim() ?? '';
    final targetHosts = _extractUrlHosts(target);

    final scored = <({Memory memory, double score})>[];

    for (final candidate in candidates) {
      if (candidate.id == target.id) continue;

      double score = 0;

      final candTags = _normalizeTags(candidate);
      final sharedTags = targetTags.intersection(candTags);
      score += sharedTags.length * 3.0;

      final candTokens = _extractTokens(candidate);
      final sharedTokens = targetTokens.intersection(candTokens);
      score += sharedTokens.length * 1.1;

      if (targetLocation.isNotEmpty) {
        final candLocation = candidate.locationName?.toLowerCase().trim() ?? '';
        if (candLocation.isNotEmpty &&
            (candLocation == targetLocation ||
                candLocation.contains(targetLocation) ||
                targetLocation.contains(candLocation))) {
          score += 2.5;
        }
      }

      if (targetHosts.isNotEmpty) {
        final candHosts = _extractUrlHosts(candidate);
        score += targetHosts.intersection(candHosts).length * 2.5;
      }

      if (score >= minScore) {
        scored.add((memory: candidate, score: score));
      }
    }

    scored.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return b.memory.createdAt.compareTo(a.memory.createdAt);
    });

    return scored.take(limit).map((e) => e.memory).toList();
  }

  static Set<String> _normalizeTags(Memory m) {
    final all = <String>{};
    for (final tag in m.tags) {
      final clean = tag.trim().toLowerCase().replaceFirst(RegExp(r'^#+'), '');
      if (clean.length >= 2 &&
          clean != 'auto-captured' &&
          clean != 'imported' &&
          clean != 'image' &&
          clean != 'screenshot') {
        all.add(clean);
      }
    }
    return all;
  }

  static Set<String> _extractTokens(Memory m) {
    final combined = [
      m.title,
      m.content,
      m.aiAnalysis?.description ?? '',
      m.aiAnalysis?.summary ?? '',
      m.aiAnalysis?.extractedText ?? '',
      ...(m.aiAnalysis?.keyPoints ?? const []),
      ...(m.aiAnalysis?.actionItems ?? const []),
    ].join(' ').toLowerCase();

    return combined
        .split(RegExp(r'[^a-z0-9]+'))
        .where((w) => w.length >= 3 && !_stopWords.contains(w))
        .toSet();
  }

  static Set<String> _extractUrlHosts(Memory m) {
    final hosts = <String>{};
    for (final raw in m.aiAnalysis?.extractedUrls ?? const []) {
      final uri = Uri.tryParse(raw.trim());
      if (uri != null && uri.host.isNotEmpty) {
        hosts.add(uri.host.toLowerCase().replaceFirst(RegExp(r'^www\.'), ''));
      }
    }
    return hosts;
  }
}
