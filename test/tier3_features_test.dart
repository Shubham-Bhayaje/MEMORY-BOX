import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memorybox/database/db_helper.dart';
import 'package:memorybox/models/memory.dart';
import 'package:memorybox/screens/share_card_page.dart';
import 'package:memorybox/services/cloud_sync_service.dart';
import 'package:memorybox/services/vector_rag_service.dart';
import 'package:memorybox/utils/smart_collections.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('VectorRagService (Tier 3 #12)', () {
    test('produces normalized deterministic local vectors and high cosine for similar text',
        () {
      final v1 = VectorRagService.localEmbedding('red wine dinner with Sarah');
      final v2 = VectorRagService.localEmbedding('Sarah red wine recommendation');
      final v3 = VectorRagService.localEmbedding('quarterly tax spreadsheet invoice');

      expect(v1.length, VectorRagService.localDims);
      final simClose = VectorRagService.cosineSimilarity(v1, v2);
      final simFar = VectorRagService.cosineSimilarity(v1, v3);
      expect(simClose, greaterThan(simFar));
    });

    test('shouldUseFullContext preserves temporal and small-vault queries', () {
      final small = List.generate(
        5,
        (i) => Memory(
          id: 's$i',
          type: MemoryType.text,
          title: 'Note $i',
          content: 'Body $i',
          tags: const [],
          createdAt: DateTime(2026, 12, 15),
        ),
      );
      expect(VectorRagService.shouldUseFullContext('wine', small), isTrue);

      final large = List.generate(
        25,
        (i) => Memory(
          id: 'l$i',
          type: MemoryType.text,
          title: 'Note $i',
          content: 'Body $i',
          tags: const [],
          createdAt: DateTime(2026, 12, 15),
        ),
      );
      expect(
        VectorRagService.shouldUseFullContext('what did I save today?', large),
        isTrue,
      );
      expect(
        VectorRagService.shouldUseFullContext('red wine bottle', large),
        isFalse,
      );
    });

    test('caches local embeddings in SQLite v11 and retrieves relevant top-K',
        () async {
      final dbHelper = DBHelper();
      await dbHelper.close();
      DBHelper.databaseName = inMemoryDatabasePath;

      final memories = List.generate(24, (i) {
        final isTarget = i == 22;
        return Memory(
          id: 'rag-$i',
          type: MemoryType.text,
          title: isTarget ? 'Sarah Cabernet Wine' : 'Server Log $i',
          content: isTarget
              ? 'Loved the Napa Valley red wine bottle at dinner'
              : 'Routine deployment metric number $i',
          tags: isTarget ? ['wine', 'dinner'] : ['ops'],
          createdAt: DateTime(2026, 12, 1).add(Duration(hours: i)),
        );
      });

      final top = await VectorRagService.instance.retrieveTopK(
        'that red wine Sarah liked',
        memories,
        topK: 3,
      );

      expect(top.first.id, 'rag-22');
      final vectors = await dbHelper.getMemoryVectors(
        model: VectorRagService.localModelId,
      );
      expect(vectors.length, 24);
      await dbHelper.close();
    });
  });

  group('SmartCollections (Tier 3 #17)', () {
    test('clusters by location, tag, and topic and respects rename/dismiss overrides',
        () {
      final memories = [
        Memory(
          id: 'c1',
          type: MemoryType.photo,
          title: 'Kitchen Paint Samples',
          content: 'Warm cream tiles',
          tags: const ['renovation'],
          locationName: 'Mumbai',
          createdAt: DateTime(2026, 11, 1),
        ),
        Memory(
          id: 'c2',
          type: MemoryType.text,
          title: 'Kitchen Cabinet Quote',
          content: 'Carpenter estimate',
          tags: const ['renovation'],
          locationName: 'Mumbai',
          createdAt: DateTime(2026, 11, 2),
        ),
        Memory(
          id: 'c3',
          type: MemoryType.text,
          title: 'Flutter Widgets',
          content: 'State tips',
          tags: const ['coding'],
          createdAt: DateTime(2026, 11, 3),
        ),
      ];

      final clusters = SmartCollections.buildClusters(
        memories,
        overrides: {
          'loc:mumbai': (title: 'Mumbai Home Project', status: 'accepted'),
          'tag:renovation': (title: 'Renovation', status: 'dismissed'),
        },
      );

      expect(clusters.length, 1);
      expect(clusters.first.title, 'Mumbai Home Project');
      expect(clusters.first.status, 'accepted');
      expect(clusters.first.count, 2);

      // Merged hyphenated/concatenated tags prefer human-readable label
      final merged = SmartCollections.buildClusters([
        Memory(
          id: 'sm1',
          type: MemoryType.screenshot,
          title: 'Post A',
          content: '',
          tags: const ['socialmedia'],
          createdAt: DateTime(2026, 12, 1),
        ),
        Memory(
          id: 'sm2',
          type: MemoryType.screenshot,
          title: 'Post B',
          content: '',
          tags: const ['social-media'],
          createdAt: DateTime(2026, 12, 2),
        ),
      ]);
      expect(merged.length, 1);
      expect(merged.first.title, 'Social Media');
      expect(merged.first.count, 2);
    });
  });

  group('ShareCardPage & CloudSync schema (Tier 3 #14, #16)', () {
    testWidgets('ShareCardPage renders themes and Share button', (tester) async {
      final memory = Memory(
        id: 'share-1',
        type: MemoryType.text,
        title: 'Quote of the Day',
        content: 'Simplicity is about subtracting the obvious.',
        tags: const ['design'],
        locationName: 'Pune',
        createdAt: DateTime(2026, 12, 15),
      );

      await tester.pumpWidget(
        MaterialApp(home: ShareCardPage(memory: memory)),
      );
      await tester.pump();

      expect(find.text('Quote of the Day'), findsOneWidget);
      expect(find.text('Share card as PNG'), findsOneWidget);
      expect(find.text('Slate Paper'), findsOneWidget);
      await tester.tap(find.text('Slate Paper'));
      await tester.pump();
    });

    test('Supabase schema includes Tier 2 metadata columns', () {
      expect(CloudSyncService.supabaseSchemaSql, contains('location_name'));
      expect(CloudSyncService.supabaseSchemaSql, contains('weather_summary'));
      expect(CloudSyncService.supabaseSchemaSql, contains('reminder_at'));
    });
  });
}
