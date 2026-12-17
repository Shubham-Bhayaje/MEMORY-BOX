import 'dart:math' as math;
import 'dart:ui';
import '../models/memory.dart';
import '../utils/memory_text_utils.dart';
import '../utils/smart_collections.dart';

/// Lightweight immutable 3D vector used by the custom Flutter 3D graph engine.
class Vec3 {
  final double x;
  final double y;
  final double z;

  const Vec3(this.x, this.y, this.z);

  static const Vec3 zero = Vec3(0, 0, 0);

  Vec3 operator +(Vec3 other) => Vec3(x + other.x, y + other.y, z + other.z);
  Vec3 operator -(Vec3 other) => Vec3(x - other.x, y - other.y, z - other.z);
  Vec3 operator *(double s) => Vec3(x * s, y * s, z * s);

  double get lengthSquared => x * x + y * y + z * z;
  double get length => math.sqrt(lengthSquared);

  static Vec3 lerp(Vec3 a, Vec3 b, double t) {
    return Vec3(
      a.x + (b.x - a.x) * t,
      a.y + (b.y - a.y) * t,
      a.z + (b.z - a.z) * t,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Vec3 && other.x == x && other.y == y && other.z == z;

  @override
  int get hashCode => Object.hash(x, y, z);

  @override
  String toString() => 'Vec3($x, $y, $z)';
}

/// Consistent semantic color palette for the 3D Space Knowledge Graph.
class GraphSpacePalette {
  GraphSpacePalette._();

  // Deep indigo-to-black space backdrop
  static const Color bgTop = Color(0xFF0B102B);
  static const Color bgMid = Color(0xFF060818);
  static const Color bgBottom = Color(0xFF020309);

  // Brand accent inside the dark graph view (purple / indigo)
  static const Color brandAccent = Color(0xFF8B5CF6);
  static const Color brandGlow = Color(0xFF6366F1);

  // Semantic node colors (reused in filter chips so no legend is needed)
  static const Color place = Color(0xFF22D3EE); // cyan
  static const Color tag = Color(0xFFA78BFA); // violet
  static const Color topic = Color(0xFFE879F9); // magenta
  static const Color voice = Color(0xFFFBBF24); // amber
  static const Color screenshot = Color(0xFF60A5FA); // blue
  static const Color photo = Color(0xFF2DD4BF); // teal
  static const Color note = Color(0xFFE2E8F0); // soft white

  static Color forCollectionKind(String kind) {
    switch (kind) {
      case 'location':
        return place;
      case 'tag':
        return tag;
      default:
        return topic;
    }
  }

  static Color forMemoryType(MemoryType type) {
    switch (type) {
      case MemoryType.voice:
        return voice;
      case MemoryType.screenshot:
        return screenshot;
      case MemoryType.photo:
        return photo;
      case MemoryType.text:
        return note;
    }
  }

  static String filterKeyForNode(GraphNode node) {
    if (node.kind == GraphNodeKind.collection) {
      return node.collection!.kind; // 'location' | 'tag' | 'topic'
    }
    switch (node.memory!.type) {
      case MemoryType.voice:
        return 'voice';
      case MemoryType.screenshot:
        return 'screenshot';
      case MemoryType.photo:
        return 'photo';
      case MemoryType.text:
        return 'text';
    }
  }
}

enum GraphNodeKind { collection, memory }

class GraphNode {
  final String id;
  final GraphNodeKind kind;
  final String label;
  final Vec3 position;
  final double radius;
  final Color color;
  final SmartCollection? collection;
  final Memory? memory;
  final int degree;
  final bool isLargeCluster;
  final bool hasDuplicateLabel;
  final double driftPhase;

  const GraphNode({
    required this.id,
    required this.kind,
    required this.label,
    required this.position,
    required this.radius,
    required this.color,
    this.collection,
    this.memory,
    required this.degree,
    this.isLargeCluster = false,
    this.hasDuplicateLabel = false,
    this.driftPhase = 0,
  });

  bool get isBridge => kind == GraphNodeKind.memory && degree >= 2;

  String get filterKey => GraphSpacePalette.filterKeyForNode(this);
}

class GraphEdge {
  final int sourceIndex;
  final int targetIndex;
  final String sourceId;
  final String targetId;
  final Color sourceColor;
  final Color targetColor;
  final bool isBridge;

  const GraphEdge({
    required this.sourceIndex,
    required this.targetIndex,
    required this.sourceId,
    required this.targetId,
    required this.sourceColor,
    required this.targetColor,
    required this.isBridge,
  });
}

class KnowledgeGraphData {
  final List<GraphNode> nodes;
  final List<GraphEdge> edges;
  final double boundingRadius;
  final bool isTruncated;
  final int totalMemoriesCount;
  final Map<String, int> indexById;

  const KnowledgeGraphData({
    required this.nodes,
    required this.edges,
    required this.boundingRadius,
    required this.isTruncated,
    required this.totalMemoriesCount,
    required this.indexById,
  });

  bool get isEmpty => nodes.isEmpty;

  Set<String> neighborsOf(String nodeId) {
    final result = <String>{};
    for (final e in edges) {
      if (e.sourceId == nodeId) {
        result.add(e.targetId);
      } else if (e.targetId == nodeId) {
        result.add(e.sourceId);
      }
    }
    return result;
  }
}

/// Deterministic 3D force-directed layout turning [SmartCollection] clusters
/// and their member [Memory] nodes into a floating spherical knowledge graph.
class KnowledgeGraphLayout {
  KnowledgeGraphLayout._();

  static KnowledgeGraphData build(
    List<SmartCollection> collections, {
    int maxMemoryNodes = 200,
  }) {
    if (collections.isEmpty) {
      return const KnowledgeGraphData(
        nodes: [],
        edges: [],
        boundingRadius: 160,
        isTruncated: false,
        totalMemoriesCount: 0,
        indexById: {},
      );
    }

    final sortedCollections = List<SmartCollection>.from(collections)
      ..sort((a, b) {
        final byCount = b.count.compareTo(a.count);
        if (byCount != 0) return byCount;
        return a.key.compareTo(b.key);
      });

    final memoryMap = <String, Memory>{};
    final memoryClusterCount = <String, int>{};
    for (final c in sortedCollections) {
      for (final m in c.memories) {
        memoryMap[m.id] = m;
        memoryClusterCount[m.id] = (memoryClusterCount[m.id] ?? 0) + 1;
      }
    }

    final allMemoryIds = memoryMap.keys.toList()
      ..sort((a, b) {
        final byDegree =
            (memoryClusterCount[b] ?? 0).compareTo(memoryClusterCount[a] ?? 0);
        if (byDegree != 0) return byDegree;
        final byDate =
            memoryMap[b]!.createdAt.compareTo(memoryMap[a]!.createdAt);
        if (byDate != 0) return byDate;
        return a.compareTo(b);
      });

    final totalMemoriesCount = allMemoryIds.length;
    final isTruncated = totalMemoriesCount > maxMemoryNodes;
    final includedIds = allMemoryIds.take(maxMemoryNodes).toList(growable: false);
    final includedSet = includedIds.toSet();

    // Mark top ~35% of clusters (minimum 3, max 8) with count >= 3 as large glowing hubs.
    final largeClusterThreshold = sortedCollections.length <= 4
        ? 2
        : sortedCollections[math.min(
            sortedCollections.length - 1,
            math.max(2, (sortedCollections.length * 0.35).floor()),
          )]
            .count;

    final ids = <String>[];
    final labels = <String>[];
    final kinds = <GraphNodeKind>[];
    final colors = <Color>[];
    final radii = <double>[];
    final hubCollections = <SmartCollection?>[];
    final leafMemories = <Memory?>[];
    final isLargeFlags = <bool>[];
    final indexById = <String, int>{};
    final nodeDegree = <String, int>{};

    // Collection hubs (sqrt-scaled by memory count so big clusters dominate).
    for (var i = 0; i < sortedCollections.length; i++) {
      final c = sortedCollections[i];
      final id = 'col:${c.key}';
      final radius = (11.5 + math.sqrt(c.count) * 6.2).clamp(16.0, 34.0);
      final isLarge = i < 8 && c.count >= largeClusterThreshold;
      final shortLabel = c.kind == 'location'
          ? _shortenPlaceName(c.title)
          : c.title.trim();

      indexById[id] = ids.length;
      ids.add(id);
      labels.add(shortLabel.isNotEmpty ? shortLabel : c.title);
      kinds.add(GraphNodeKind.collection);
      colors.add(GraphSpacePalette.forCollectionKind(c.kind));
      radii.add(radius);
      hubCollections.add(c);
      leafMemories.add(null);
      isLargeFlags.add(isLarge);
      nodeDegree[id] = 0;
    }

    // Memory leaves (small spheres; bridges slightly larger).
    final memIndexByRawId = <String, int>{};
    for (final memId in includedIds) {
      final m = memoryMap[memId]!;
      final id = 'mem:$memId';
      final idx = ids.length;
      memIndexByRawId[memId] = idx;
      indexById[id] = idx;

      final rawTitle = m.title.trim();
      final isUntitled = rawTitle.isEmpty ||
          rawTitle.toLowerCase().startsWith('untitled') ||
          rawTitle.toLowerCase() == 'auto-captured screenshot';
      final label = isUntitled
          ? MemoryTextUtils.cleanSubjectTitle(
              m.aiAnalysis?.title.isNotEmpty == true
                  ? m.aiAnalysis!.title
                  : (m.aiAnalysis?.description ?? ''),
              userNote: m.content.trim(),
              maxWords: 5,
              maxChars: 34,
              fallback: 'Memory',
            )
          : MemoryTextUtils.cleanSubjectTitle(
              rawTitle,
              maxWords: 5,
              maxChars: 34,
              fallback: 'Memory',
            );

      final isBridge = (memoryClusterCount[memId] ?? 0) >= 2;
      ids.add(id);
      labels.add(label);
      kinds.add(GraphNodeKind.memory);
      colors.add(GraphSpacePalette.forMemoryType(m.type));
      radii.add(isBridge ? 8.2 : 6.4);
      hubCollections.add(null);
      leafMemories.add(m);
      isLargeFlags.add(false);
      nodeDegree[id] = 0;
    }

    final edgePairs = <(int, int)>[];
    final seenEdges = <String>{};
    final memToHubs = <int, List<int>>{};

    for (var hi = 0; hi < sortedCollections.length; hi++) {
      final c = sortedCollections[hi];
      final colId = ids[hi];
      for (final m in c.memories) {
        if (!includedSet.contains(m.id)) continue;
        final mi = memIndexByRawId[m.id]!;
        final memId = ids[mi];
        final sig = '$colId|$memId';
        if (!seenEdges.add(sig)) continue;
        edgePairs.add((hi, mi));
        nodeDegree[colId] = (nodeDegree[colId] ?? 0) + 1;
        nodeDegree[memId] = (nodeDegree[memId] ?? 0) + 1;
        (memToHubs[mi] ??= <int>[]).add(hi);
      }
    }

    final nodeCount = ids.length;
    final hubCount = sortedCollections.length;
    final px = List<double>.filled(nodeCount, 0);
    final py = List<double>.filled(nodeCount, 0);
    final pz = List<double>.filled(nodeCount, 0);

    // Deterministic Fibonacci sphere placement for hubs so layout is truly 3D.
    final shellRadius = hubCount <= 1
        ? 0.0
        : (95.0 + math.sqrt(hubCount) * 42.0).clamp(115.0, 290.0);
    const goldenAngle = 2.399963229728653;

    for (var i = 0; i < hubCount; i++) {
      final yNorm = hubCount <= 1 ? 0.0 : 1.0 - (i / (hubCount - 1)) * 2.0;
      final ring = math.sqrt(math.max(0.0, 1.0 - yNorm * yNorm));
      final theta = goldenAngle * i;
      final jitter = 0.85 + 0.25 * math.sin(i * 2.13);
      px[i] = math.cos(theta) * ring * shellRadius * jitter;
      py[i] = yNorm * shellRadius * 0.82 * jitter;
      pz[i] = math.sin(theta) * ring * shellRadius * jitter;
    }

    // Place leaves tightly near parent hub centroid with 3D spherical scatter.
    for (var mi = hubCount; mi < nodeCount; mi++) {
      final hubs = memToHubs[mi] ?? const [];
      var cx = 0.0;
      var cy = 0.0;
      var cz = 0.0;
      if (hubs.isNotEmpty) {
        for (final hi in hubs) {
          cx += px[hi];
          cy += py[hi];
          cz += pz[hi];
        }
        cx /= hubs.length;
        cy /= hubs.length;
        cz /= hubs.length;
      }
      final k = mi - hubCount;
      final yNorm = math.sin(k * 1.91);
      final ring = math.sqrt(math.max(0.0, 1.0 - yNorm * yNorm));
      final theta = k * goldenAngle;
      final spread = hubs.length >= 2 ? 18.0 + (k % 3) * 8.0 : 42.0 + (k % 4) * 10.0;
      px[mi] = cx + math.cos(theta) * ring * spread;
      py[mi] = cy + yNorm * spread;
      pz[mi] = cz + math.sin(theta) * ring * spread;
    }

    // 3D Fruchterman-Reingold style settling keeping connected edges short.
    final dx = List<double>.filled(nodeCount, 0);
    final dy = List<double>.filled(nodeCount, 0);
    final dz = List<double>.filled(nodeCount, 0);
    final iterations = nodeCount > 150 ? 90 : 140;
    const maxRadius = 420.0;

    for (var iter = 0; iter < iterations; iter++) {
      for (var i = 0; i < nodeCount; i++) {
        dx[i] = 0;
        dy[i] = 0;
        dz[i] = 0;
      }

      // Pairwise 3D repulsion.
      for (var i = 0; i < nodeCount; i++) {
        final iHub = kinds[i] == GraphNodeKind.collection;
        for (var j = i + 1; j < nodeCount; j++) {
          final jHub = kinds[j] == GraphNodeKind.collection;
          var vx = px[i] - px[j];
          var vy = py[i] - py[j];
          var vz = pz[i] - pz[j];
          var distSq = vx * vx + vy * vy + vz * vz;
          if (distSq < 1.0) {
            final a = i * 1.37 + j * 2.11;
            vx = math.cos(a);
            vy = math.sin(a * 0.7);
            vz = math.sin(a);
            distSq = vx * vx + vy * vy + vz * vz;
          }
          final dist = math.sqrt(distSq);
          final bothHubs = iHub && jHub;
          final repulseStrength = bothHubs
              ? 12500.0
              : ((iHub || jHub) ? 3800.0 : 1450.0);
          var force = repulseStrength / distSq;

          final minGap = radii[i] + radii[j] + (bothHubs ? 96.0 : 30.0);
          if (dist < minGap) {
            force += (minGap - dist) * (bothHubs ? 1.25 : 0.75);
          }

          final inv = force / dist;
          final fx = vx * inv;
          final fy = vy * inv;
          final fz = vz * inv;
          dx[i] += fx;
          dy[i] += fy;
          dz[i] += fz;
          dx[j] -= fx;
          dy[j] -= fy;
          dz[j] -= fz;
        }
      }

      // Spring attraction along links (longer spacing so graph fills ~85% width).
      for (final (hi, mi) in edgePairs) {
        final vx = px[mi] - px[hi];
        final vy = py[mi] - py[hi];
        final vz = pz[mi] - pz[hi];
        final dist = math.max(1.0, math.sqrt(vx * vx + vy * vy + vz * vz));
        final isBridge = (nodeDegree[ids[mi]] ?? 0) >= 2;
        final idealLen = radii[hi] + radii[mi] + (isBridge ? 66.0 : 48.0);
        final spring = (dist - idealLen) * (isBridge ? 0.14 : 0.22);
        final inv = spring / dist;
        final fx = vx * inv;
        final fy = vy * inv;
        final fz = vz * inv;
        dx[hi] += fx * (isBridge ? 0.35 : 0.18);
        dy[hi] += fy * (isBridge ? 0.35 : 0.18);
        dz[hi] += fz * (isBridge ? 0.35 : 0.18);
        dx[mi] -= fx;
        dy[mi] -= fy;
        dz[mi] -= fz;
      }

      // Gentle gravity toward origin so floating cloud stays balanced.
      for (var i = 0; i < nodeCount; i++) {
        final g = kinds[i] == GraphNodeKind.collection ? 0.028 : 0.008;
        dx[i] -= px[i] * g;
        dy[i] -= py[i] * g;
        dz[i] -= pz[i] * g;
      }

      final temp = (1.0 - (iter / iterations)) * 24.0 + 0.8;
      for (var i = 0; i < nodeCount; i++) {
        final disp = math.sqrt(dx[i] * dx[i] + dy[i] * dy[i] + dz[i] * dz[i]);
        if (disp < 0.001) continue;
        final step = math.min(disp, temp);
        px[i] += (dx[i] / disp) * step;
        py[i] += (dy[i] / disp) * step;
        pz[i] += (dz[i] / disp) * step;

        final r = math.sqrt(px[i] * px[i] + py[i] * py[i] + pz[i] * pz[i]);
        if (r > maxRadius) {
          final clampScale = maxRadius / r;
          px[i] *= clampScale;
          py[i] *= clampScale;
          pz[i] *= clampScale;
        }
      }
    }

    // Explicit collision-resolution pass so no two spheres ever overlap.
    for (var pass = 0; pass < 18; pass++) {
      var moved = false;
      for (var i = 0; i < nodeCount; i++) {
        for (var j = i + 1; j < nodeCount; j++) {
          final minDist = radii[i] + radii[j] + 10.0;
          var vx = px[i] - px[j];
          var vy = py[i] - py[j];
          var vz = pz[i] - pz[j];
          var distSq = vx * vx + vy * vy + vz * vz;
          if (distSq >= minDist * minDist) continue;
          if (distSq < 0.01) {
            final a = i * 1.37 + j * 2.11;
            vx = math.cos(a);
            vy = math.sin(a * 0.7);
            vz = math.sin(a);
            distSq = vx * vx + vy * vy + vz * vz;
          }
          final dist = math.sqrt(distSq);
          final push = (minDist - dist) * 0.52;
          final nx = vx / dist;
          final ny = vy / dist;
          final nz = vz / dist;
          px[i] += nx * push;
          py[i] += ny * push;
          pz[i] += nz * push;
          px[j] -= nx * push;
          py[j] -= ny * push;
          pz[j] -= nz * push;
          moved = true;
        }
      }
      if (!moved) break;
    }

    // Detect duplicate display labels so those nodes get a small type icon.
    final labelCounts = <String, int>{};
    for (final lbl in labels) {
      final key = lbl.trim().toLowerCase();
      if (key.isEmpty) continue;
      labelCounts[key] = (labelCounts[key] ?? 0) + 1;
    }

    // Re-center strictly on centroid so fit-to-view is perfectly centered.
    var sumX = 0.0;
    var sumY = 0.0;
    var sumZ = 0.0;
    for (var i = 0; i < nodeCount; i++) {
      sumX += px[i];
      sumY += py[i];
      sumZ += pz[i];
    }
    final avgX = sumX / nodeCount;
    final avgY = sumY / nodeCount;
    final avgZ = sumZ / nodeCount;

    var boundingRadius = 110.0;
    final nodes = <GraphNode>[];
    for (var i = 0; i < nodeCount; i++) {
      final pos = Vec3(px[i] - avgX, py[i] - avgY, pz[i] - avgZ);
      boundingRadius = math.max(boundingRadius, pos.length + radii[i] + 8.0);
      final lblKey = labels[i].trim().toLowerCase();
      nodes.add(
        GraphNode(
          id: ids[i],
          kind: kinds[i],
          label: labels[i],
          position: pos,
          radius: radii[i],
          color: colors[i],
          collection: hubCollections[i],
          memory: leafMemories[i],
          degree: nodeDegree[ids[i]] ?? 0,
          isLargeCluster: isLargeFlags[i],
          hasDuplicateLabel: (labelCounts[lblKey] ?? 0) > 1,
          driftPhase: i * 1.6180339887,
        ),
      );
    }

    final edges = <GraphEdge>[
      for (final (hi, mi) in edgePairs)
        GraphEdge(
          sourceIndex: hi,
          targetIndex: mi,
          sourceId: ids[hi],
          targetId: ids[mi],
          sourceColor: colors[hi],
          targetColor: colors[mi],
          isBridge: (nodeDegree[ids[mi]] ?? 0) >= 2,
        ),
    ];

    return KnowledgeGraphData(
      nodes: nodes,
      edges: edges,
      boundingRadius: boundingRadius,
      isTruncated: isTruncated,
      totalMemoriesCount: totalMemoriesCount,
      indexById: indexById,
    );
  }

  /// Shortens multi-part place strings (e.g. `"Thane West, Thane"` -> `"Thane West"`).
  static String _shortenPlaceName(String raw) {
    final trimmed = raw.trim();
    final commaIdx = trimmed.indexOf(',');
    if (commaIdx > 0) {
      return trimmed.substring(0, commaIdx).trim();
    }
    return trimmed;
  }
}
