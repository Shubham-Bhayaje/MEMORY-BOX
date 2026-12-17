import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memorybox/models/memory.dart';
import 'package:memorybox/utils/knowledge_graph_layout.dart';
import 'package:memorybox/utils/smart_collections.dart';
import 'package:memorybox/widgets/collections_knowledge_graph.dart';

void main() {
  Memory makeMemory(
    String id,
    String title, {
    MemoryType type = MemoryType.text,
    List<String> tags = const [],
    String? location,
    DateTime? createdAt,
  }) {
    return Memory(
      id: id,
      type: type,
      title: title,
      content: 'Content for $title',
      tags: tags,
      locationName: location,
      createdAt: createdAt ?? DateTime(2026, 12, 15, 10, 0),
    );
  }

  test('3D KnowledgeGraphLayout is deterministic, uses sqrt scaling, and finds bridges', () {
    final shared = makeMemory('m-shared', 'Calm Water Quote', tags: ['quotes', 'mind']);
    final m2 = makeMemory('m-2', 'Morning Note', tags: ['quotes']);
    final m3 = makeMemory('m-3', 'Focus Guide', tags: ['mind'], type: MemoryType.screenshot);
    final m4 = makeMemory('m-4', 'Extra Note 1', tags: ['quotes']);
    final m5 = makeMemory('m-5', 'Extra Note 2', tags: ['quotes']);

    final collections = [
      SmartCollection(
        key: 'tag:quotes',
        title: 'Quotes',
        kind: 'tag',
        status: 'suggested',
        memories: [shared, m2, m4, m5],
      ),
      SmartCollection(
        key: 'tag:mind',
        title: 'Mind',
        kind: 'tag',
        status: 'accepted',
        memories: [shared, m3],
      ),
    ];

    final g1 = KnowledgeGraphLayout.build(collections);
    final g2 = KnowledgeGraphLayout.build(collections);

    expect(g1.nodes.length, 7); // 2 hubs + 5 memories
    expect(g1.edges.length, 6);
    expect(g1.isTruncated, isFalse);

    final quotesHub = g1.nodes.firstWhere((n) => n.id == 'col:tag:quotes');
    final mindHub = g1.nodes.firstWhere((n) => n.id == 'col:tag:mind');
    expect(quotesHub.radius, greaterThan(mindHub.radius));
    expect(quotesHub.color, GraphSpacePalette.tag);

    final bridge = g1.nodes.firstWhere((n) => n.id == 'mem:m-shared');
    expect(bridge.isBridge, isTrue);
    expect(bridge.degree, 2);

    final leaf = g1.nodes.firstWhere((n) => n.id == 'mem:m-2');
    expect(leaf.isBridge, isFalse);
    expect(leaf.degree, 1);
    expect(leaf.radius, lessThan(mindHub.radius));

    for (var i = 0; i < g1.nodes.length; i++) {
      final p1 = g1.nodes[i].position;
      final p2 = g2.nodes[i].position;
      expect(p1.x.isFinite && p1.y.isFinite && p1.z.isFinite, isTrue);
      expect(p1, p2);
    }
    expect(g1.boundingRadius, greaterThan(0));
  });

  test('3D KnowledgeGraphLayout prioritizes bridge memories when truncating', () {
    final bridge = makeMemory('m-bridge', 'Shared Bridge', createdAt: DateTime(2025, 1, 1));
    final recentA = makeMemory('m-recent-a', 'Recent A', createdAt: DateTime(2026, 12, 15));
    final recentB = makeMemory('m-recent-b', 'Recent B', createdAt: DateTime(2026, 12, 14));
    final old = makeMemory('m-old', 'Old Leaf', createdAt: DateTime(2024, 1, 1));

    final graph = KnowledgeGraphLayout.build(
      [
        SmartCollection(
          key: 'tag:alpha',
          title: 'Alpha',
          kind: 'tag',
          status: 'suggested',
          memories: [bridge, recentA, old],
        ),
        SmartCollection(
          key: 'tag:beta',
          title: 'Beta',
          kind: 'tag',
          status: 'suggested',
          memories: [bridge, recentB],
        ),
      ],
      maxMemoryNodes: 2,
    );

    expect(graph.isTruncated, isTrue);
    expect(graph.totalMemoriesCount, 4);
    final memIds = graph.nodes
        .where((n) => n.kind == GraphNodeKind.memory)
        .map((n) => n.id)
        .toSet();
    expect(memIds, {'mem:m-bridge', 'mem:m-recent-a'});
  });

  testWidgets('CollectionsKnowledgeGraph renders full-screen overlays and controls',
      (tester) async {
    var switchedToList = false;
    final shared = makeMemory('m-1', 'Mumbai Coffee', location: 'Mumbai', tags: ['coffee']);
    final m2 = makeMemory('m-2', 'Carter Road Walk', location: 'Mumbai');
    final m3 = makeMemory('m-3', 'Pour Over Recipe', tags: ['coffee'], type: MemoryType.voice);

    final collections = [
      SmartCollection(
        key: 'loc:mumbai',
        title: 'Mumbai',
        kind: 'location',
        status: 'accepted',
        memories: [shared, m2],
      ),
      SmartCollection(
        key: 'tag:coffee',
        title: 'Coffee',
        kind: 'tag',
        status: 'suggested',
        memories: [shared, m3],
      ),
    ];

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(412, 915),
          padding: EdgeInsets.only(top: 32, bottom: 48),
          disableAnimations: true,
        ),
        child: MaterialApp(
          home: Scaffold(
            body: CollectionsKnowledgeGraph(
              collections: collections,
              totalMemoriesCount: 3,
              showDismissed: false,
              onSwitchToList: () => switchedToList = true,
              onToggleDismissed: () {},
              onOpenCollection: (_) {},
              onOpenMemory: (_) {},
              onSetStatus: (_, __) async {},
              onRename: (_) async {},
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Smart Collections'), findsOneWidget);
    expect(find.text('2 clusters, 3 memories'), findsOneWidget);
    expect(find.text('Place'), findsOneWidget);
    expect(find.text('Tag'), findsOneWidget);
    expect(find.text('Voice'), findsOneWidget);
    expect(find.byTooltip('Zoom in'), findsOneWidget);
    expect(find.byTooltip('Zoom out'), findsOneWidget);
    expect(find.byTooltip('Fit to view'), findsOneWidget);

    // Ensure fit-to-view button clears bottom Android nav bar (48dp inset).
    final fitBottom = tester.getBottomRight(find.byTooltip('Fit to view')).dy;
    expect(fitBottom, lessThanOrEqualTo(915 - 48));

    // Toggle filter chip (fades non-matching nodes in painter without crashing).
    await tester.tap(find.text('Place'));
    await tester.pump(const Duration(milliseconds: 50));

    // Switch back to list view button works.
    expect(find.text('List'), findsOneWidget);
    expect(find.text('Graph'), findsOneWidget);
    expect(find.text('Show dismissed'), findsOneWidget);
    await tester.tap(find.text('List'));
    await tester.pump();
    expect(switchedToList, isTrue);
  });

  test('shortens place names, flags duplicate labels, and avoids overlaps on 200 nodes', () {
    final memories = List.generate(200, (i) {
      return makeMemory(
        'm-$i',
        'Memory Item $i',
        type: MemoryType.values[i % MemoryType.values.length],
        tags: ['tag${i % 8}'],
        location: i % 10 == 0 ? 'Thane West, Thane, India' : null,
      );
    });

    final collections = [
      SmartCollection(
        key: 'loc:thane',
        title: 'Thane West, Thane, India',
        kind: 'location',
        status: 'suggested',
        memories: memories.where((m) => m.locationName != null).toList(),
      ),
      SmartCollection(
        key: 'tag:thane',
        title: 'Thane West',
        kind: 'tag',
        status: 'suggested',
        memories: memories.take(6).toList(),
      ),
      for (var t = 0; t < 8; t++)
        SmartCollection(
          key: 'tag:tag$t',
          title: 'Tag $t',
          kind: 'tag',
          status: t == 0 ? 'accepted' : 'suggested',
          memories: memories.where((m) => m.tags.contains('tag$t')).toList(),
        ),
    ];

    final sw = Stopwatch()..start();
    final graph = KnowledgeGraphLayout.build(collections, maxMemoryNodes: 200);
    sw.stop();

    final locHub = graph.nodes.firstWhere((n) => n.id == 'col:loc:thane');
    final tagHub = graph.nodes.firstWhere((n) => n.id == 'col:tag:thane');
    expect(locHub.label, 'Thane West');
    expect(locHub.hasDuplicateLabel, isTrue);
    expect(tagHub.hasDuplicateLabel, isTrue);

    // Check zero 3D overlaps across all pairs of nodes.
    var overlaps = 0;
    for (var i = 0; i < graph.nodes.length; i++) {
      for (var j = i + 1; j < graph.nodes.length; j++) {
        final a = graph.nodes[i];
        final b = graph.nodes[j];
        final dist = (a.position - b.position).length;
        if (dist < a.radius + b.radius) {
          overlaps++;
        }
      }
    }
    expect(overlaps, 0);
    // ignore: avoid_print
    print('200-node 3D layout (${graph.nodes.length} nodes, ${graph.edges.length} edges) settled in ${sw.elapsedMilliseconds}ms');
  });
}
