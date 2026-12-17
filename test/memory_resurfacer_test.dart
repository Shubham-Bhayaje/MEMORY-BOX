import 'package:flutter_test/flutter_test.dart';
import 'package:memorybox/models/memory.dart';
import 'package:memorybox/utils/memory_resurfacer.dart';

void main() {
  group('MemoryResurfacer (Google Photos-style)', () {
    final now = DateTime(2026, 12, 15, 10, 0);

    test('prioritizes yearly anniversaries, then milestones, and skips dontResurface & <2d',
        () {
      final todayRecent = Memory(
        id: 'recent',
        type: MemoryType.photo,
        title: 'Fresh photo',
        content: 'Taken today',
        tags: const [],
        createdAt: DateTime(2026, 12, 14, 20, 0),
      );
      final hidden = Memory(
        id: 'hidden',
        type: MemoryType.photo,
        title: 'Hidden anniversary',
        content: 'Should not appear',
        tags: const [],
        createdAt: DateTime(2025, 12, 15, 10, 0),
        dontResurface: true,
      );
      final yearly = Memory(
        id: 'yearly',
        type: MemoryType.photo,
        title: 'Goa Beach',
        content: 'Sunset last year',
        tags: const ['travel'],
        createdAt: DateTime(2025, 12, 15, 18, 0),
      );
      final oneMonth = Memory(
        id: 'month',
        type: MemoryType.voice,
        title: 'Project Idea',
        content: 'Build resurfacing engine',
        tags: const ['ideas'],
        createdAt: DateTime(2026, 11, 15, 9, 0),
      );
      final spotlightPhoto = Memory(
        id: 'spot-photo',
        type: MemoryType.photo,
        title: 'Evening Walk',
        content: 'Nice weather',
        mediaPath: '/a.jpg|/b.jpg',
        locationName: 'Bandra, Mumbai',
        tags: const ['walk'],
        createdAt: DateTime(2026, 10, 2, 17, 0),
      );
      final receipt = Memory(
        id: 'receipt',
        type: MemoryType.screenshot,
        title: 'UPI Receipt',
        content: 'Transaction payment receipt 450 INR',
        tags: const ['screenshot', 'auto-captured'],
        createdAt: DateTime(2026, 10, 10, 12, 0),
      );

      final picks = MemoryResurfacer.select(
        [todayRecent, hidden, receipt, spotlightPhoto, oneMonth, yearly],
        now: now,
        limit: 3,
      );

      expect(picks.map((p) => p.memory.id).toList(), [
        'yearly',
        'month',
        'spot-photo',
      ]);
      expect(picks[0].isAnniversary, isTrue);
      expect(picks[0].label, '1 year ago today');
      expect(picks[1].label, '1 month ago');
      expect(picks[2].label, 'From Bandra, Mumbai');
    });

    test('prefers distinct calendar days and rotates deterministically across dates',
        () {
      final memories = List.generate(12, (i) {
        final day = (i % 6) + 1;
        return Memory(
          id: 'mem-$i',
          type: MemoryType.photo,
          title: 'Memory $i',
          content: 'Story content number $i with meaningful detail.',
          tags: const ['life'],
          createdAt: DateTime(2026, 9, day, 12 + (i ~/ 6)),
        );
      });

      final day1A = MemoryResurfacer.select(
        memories,
        now: DateTime(2026, 12, 15, 8, 0),
        limit: 3,
      );
      final day1B = MemoryResurfacer.select(
        memories,
        now: DateTime(2026, 12, 15, 22, 0),
        limit: 3,
      );
      expect(
        day1A.map((p) => p.memory.id).toList(),
        day1B.map((p) => p.memory.id).toList(),
      );

      final distinctDays = day1A
          .map((p) => '${p.memory.createdAt.year}-${p.memory.createdAt.month}-${p.memory.createdAt.day}')
          .toSet();
      expect(distinctDays.length, 3);

      // Verify at least one different pick appears across a few different dates
      final daySets = <String>{
        day1A.map((p) => p.memory.id).join(','),
        for (var d = 16; d <= 20; d++)
          MemoryResurfacer.select(
            memories,
            now: DateTime(2026, 12, d, 9, 0),
            limit: 3,
          ).map((p) => p.memory.id).join(','),
      };
      expect(daySets.length, greaterThan(1));
    });
  });
}
