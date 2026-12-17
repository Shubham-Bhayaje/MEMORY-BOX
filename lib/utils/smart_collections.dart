import '../models/memory.dart';

class SmartCollection {
  final String key;
  final String title;
  final String kind; // 'location' | 'tag' | 'topic'
  final String status; // 'suggested' | 'accepted' | 'dismissed'
  final List<Memory> memories;

  const SmartCollection({
    required this.key,
    required this.title,
    required this.kind,
    required this.status,
    required this.memories,
  });

  int get count => memories.length;
}

class SmartCollections {
  static const _ignoredTags = <String>{
    'screenshot',
    'auto-captured',
    'imported',
    'image',
    'photo',
    'voice',
    'note',
  };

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

  static List<SmartCollection> buildClusters(
    List<Memory> memories, {
    Map<String, ({String title, String status})> overrides = const {},
    bool includeDismissed = false,
  }) {
    final byKey = <String, ({String title, String kind, List<Memory> items})>{};

    void addToBucket(String key, String defaultTitle, String kind, Memory m) {
      final existing = byKey[key];
      if (existing != null) {
        if (!existing.items.any((e) => e.id == m.id)) {
          existing.items.add(m);
        }
        // Prefer the more readable spaced/human tag variant (e.g. "Social Media" over "Socialmedia").
        if (kind == 'tag' &&
            defaultTitle.contains(' ') &&
            !existing.title.contains(' ')) {
          byKey[key] = (
            title: defaultTitle,
            kind: kind,
            items: existing.items,
          );
        }
      } else {
        byKey[key] = (title: defaultTitle, kind: kind, items: [m]);
      }
    }

    String formatTagLabel(String tag) {
      final spaced = tag.replaceAll(RegExp(r'[\s_-]+'), ' ').trim();
      return spaced
          .split(' ')
          .where((w) => w.isNotEmpty)
          .map((w) => w[0].toUpperCase() + w.substring(1))
          .join(' ');
    }

    for (final m in memories) {
      final loc = m.locationName?.trim() ?? '';
      if (loc.isNotEmpty) {
        final key = 'loc:${loc.toLowerCase()}';
        addToBucket(key, loc, 'location', m);
      }

      for (final rawTag in m.tags) {
        final tag = rawTag.trim().toLowerCase().replaceFirst(RegExp(r'^#+'), '');
        final canonical = tag.replaceAll(RegExp(r'[\s_-]+'), '');
        if (canonical.length < 2 || _ignoredTags.contains(tag)) continue;
        addToBucket('tag:$canonical', formatTagLabel(tag), 'tag', m);
      }

      // Topic keywords from title for memories without enough tags
      final titleTokens = m.title
          .toLowerCase()
          .split(RegExp(r'[^a-z0-9]+'))
          .where((w) => w.length >= 4 && !_stopWords.contains(w))
          .toSet();
      for (final word in titleTokens) {
        final label = word[0].toUpperCase() + word.substring(1);
        addToBucket('topic:$word', label, 'topic', m);
      }
    }

    final result = <SmartCollection>[];
    final seenMemberSets = <String>{};

    final sortedEntries = byKey.entries.toList()
      ..sort((a, b) {
        int kindRank(String k) => k == 'location' ? 0 : (k == 'tag' ? 1 : 2);
        final byCount = b.value.items.length.compareTo(a.value.items.length);
        if (byCount != 0) return byCount;
        return kindRank(a.value.kind).compareTo(kindRank(b.value.kind));
      });

    for (final entry in sortedEntries) {
      final items = entry.value.items;
      if (items.length < 2) continue;

      final override = overrides[entry.key];
      final status = override?.status ?? 'suggested';
      if (status == 'dismissed' && !includeDismissed) continue;

      // Avoid duplicate topic clusters that contain the exact same memories as a tag/location cluster
      final memberSig = (items.map((e) => e.id).toList()..sort()).join('|');
      if (entry.value.kind == 'topic' && seenMemberSets.contains(memberSig)) {
        continue;
      }
      seenMemberSets.add(memberSig);

      items.sort((a, b) => b.createdAt.compareTo(a.createdAt));

      result.add(
        SmartCollection(
          key: entry.key,
          title: override?.title.trim().isNotEmpty == true
              ? override!.title.trim()
              : entry.value.title,
          kind: entry.value.kind,
          status: status,
          memories: items,
        ),
      );
    }

    result.sort((a, b) {
      if (a.status == 'accepted' && b.status != 'accepted') return -1;
      if (b.status == 'accepted' && a.status != 'accepted') return 1;
      return b.count.compareTo(a.count);
    });

    return result;
  }
}
