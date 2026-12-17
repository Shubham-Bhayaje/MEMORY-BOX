import 'package:intl/intl.dart';
import '../models/memory.dart';

class ResurfacedMemory {
  final Memory memory;
  final String label;
  final double score;
  final bool isAnniversary;

  const ResurfacedMemory({
    required this.memory,
    required this.label,
    required this.score,
    required this.isAnniversary,
  });
}

/// Google Photos-inspired memory resurfacing engine:
/// - Tiered local-date time anchors (yearly anniversaries -> monthly/weekly milestones -> spotlight)
/// - Richness curation (boosts photos, multi-photo, voice summaries, location, pinned; demotes clutter/receipts)
/// - Daily deterministic rotation (stable all day, refreshes at local midnight)
/// - Date diversity (avoids picking multiple items from the same calendar day when possible)
class MemoryResurfacer {
  static const _milestoneDays = <int>{7, 14, 30, 60, 90, 120, 180, 270};
  static const _clutterKeywords = <String>[
    'receipt',
    'invoice',
    'otp',
    'verification code',
    'password',
    'transaction',
    'payment failed',
    'order #',
    'upi',
  ];

  static List<ResurfacedMemory> select(
    List<Memory> memories, {
    DateTime? now,
    int limit = 3,
  }) {
    final current = now ?? DateTime.now();
    final today = DateTime(current.year, current.month, current.day);
    final seedDay = DateFormat('yyyy-MM-dd').format(today);

    final candidates = <ResurfacedMemory>[];

    for (final m in memories) {
      if (m.dontResurface) continue;

      final memDay = DateTime(m.createdAt.year, m.createdAt.month, m.createdAt.day);
      final daysAgo = today.difference(memDay).inDays;
      if (daysAgo < 2) continue;

      final isSameMonthDay =
          m.createdAt.month == today.month && m.createdAt.day == today.day;
      final yearDiff = today.year - m.createdAt.year;

      double score = 0;
      bool isAnniversary = false;
      String label;

      if (isSameMonthDay && yearDiff >= 1) {
        isAnniversary = true;
        score += 100.0;
        label = yearDiff == 1
            ? '1 year ago today'
            : '$yearDiff years ago today';
      } else if (_isMonthlyOrWeeklyMilestone(m.createdAt, today, daysAgo)) {
        score += 40.0;
        label = _milestoneLabel(m.createdAt, today, daysAgo);
      } else if (_isNearAnniversary(m.createdAt, today, yearDiff)) {
        score += 22.0;
        label = yearDiff == 1
            ? 'Around 1 year ago'
            : 'Around $yearDiff years ago';
      } else {
        score += 5.0;
        if (m.locationName != null && m.locationName!.trim().isNotEmpty) {
          label = 'From ${m.locationName!.trim()}';
        } else {
          label = 'Spotlight · ${DateFormat('MMM yyyy').format(m.createdAt)}';
        }
      }

      score += _richnessScore(m);
      // Deterministic daily rotation jitter in [0.0, 6.0)
      score += _dailyJitter(seedDay, m.id) * 6.0;

      candidates.add(
        ResurfacedMemory(
          memory: m,
          label: label,
          score: score,
          isAnniversary: isAnniversary,
        ),
      );
    }

    candidates.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return b.memory.createdAt.compareTo(a.memory.createdAt);
    });

    // Prefer distinct calendar days first for variety.
    final selected = <ResurfacedMemory>[];
    final usedDays = <String>{};
    final leftovers = <ResurfacedMemory>[];

    for (final item in candidates) {
      if (selected.length >= limit) break;
      final dayKey = DateFormat('yyyy-MM-dd').format(item.memory.createdAt);
      if (usedDays.add(dayKey)) {
        selected.add(item);
      } else {
        leftovers.add(item);
      }
    }

    for (final item in leftovers) {
      if (selected.length >= limit) break;
      selected.add(item);
    }

    return selected;
  }

  static bool _isMonthlyOrWeeklyMilestone(
    DateTime createdAt,
    DateTime today,
    int daysAgo,
  ) {
    if (_milestoneDays.contains(daysAgo)) return true;
    final monthsAgo =
        (today.year - createdAt.year) * 12 + (today.month - createdAt.month);
    if (monthsAgo >= 1 && monthsAgo < 12 && createdAt.day == today.day) {
      return true;
    }
    return false;
  }

  static bool _isNearAnniversary(
    DateTime createdAt,
    DateTime today,
    int yearDiff,
  ) {
    if (yearDiff < 1) return false;
    final thisYearAnchor = DateTime(today.year, createdAt.month, createdAt.day);
    return today.difference(thisYearAnchor).inDays.abs() == 1;
  }

  static String _milestoneLabel(
    DateTime createdAt,
    DateTime today,
    int daysAgo,
  ) {
    final monthsAgo =
        (today.year - createdAt.year) * 12 + (today.month - createdAt.month);
    if (monthsAgo >= 1 && createdAt.day == today.day) {
      return monthsAgo == 1 ? '1 month ago' : '$monthsAgo months ago';
    }
    if (daysAgo == 7) return '1 week ago';
    if (daysAgo == 14) return '2 weeks ago';
    if (daysAgo == 30) return '1 month ago';
    if (daysAgo == 60) return '2 months ago';
    if (daysAgo == 90) return '3 months ago';
    if (daysAgo == 120) return '4 months ago';
    if (daysAgo == 180) return '6 months ago';
    if (daysAgo == 270) return '9 months ago';
    return '$daysAgo days ago';
  }

  static double _richnessScore(Memory m) {
    double score = 0;

    switch (m.type) {
      case MemoryType.photo:
        score += 3.5;
        if (m.hasMultipleMedia) score += 1.5;
        break;
      case MemoryType.voice:
        score += (m.aiAnalysis?.hasStructuredVoice == true) ? 2.5 : 1.5;
        break;
      case MemoryType.text:
        score += m.content.trim().length >= 40 ? 1.5 : 0.5;
        break;
      case MemoryType.screenshot:
        score -= 1.5;
        break;
    }

    if (m.locationName != null && m.locationName!.trim().isNotEmpty) {
      score += 2.0;
    }
    if (m.isPinned) score += 1.5;

    final meaningfulTags = m.tags
        .map((t) => t.trim().toLowerCase())
        .where(
          (t) =>
              t.isNotEmpty &&
              t != 'screenshot' &&
              t != 'auto-captured' &&
              t != 'imported' &&
              t != 'image',
        )
        .length;
    if (meaningfulTags > 0) score += 1.0;

    final titleLower = m.title.trim().toLowerCase();
    if (titleLower.isNotEmpty &&
        !titleLower.startsWith('untitled') &&
        titleLower != 'auto-captured screenshot') {
      score += 1.0;
    }

    final textBlob =
        '${m.title} ${m.content} ${m.tags.join(' ')}'.toLowerCase();
    if (_clutterKeywords.any(textBlob.contains)) {
      score -= 3.0;
    }

    return score;
  }

  /// Stable 32-bit FNV-1a hash returning a deterministic double in [0, 1).
  static double _dailyJitter(String seedDay, String memoryId) {
    final input = '$seedDay:$memoryId';
    var hash = 0x811c9dc5;
    for (var i = 0; i < input.length; i++) {
      hash ^= input.codeUnitAt(i);
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return (hash & 0xFFFFFF) / 0x1000000;
  }
}
