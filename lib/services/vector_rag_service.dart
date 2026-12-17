import 'dart:convert';
import 'dart:math' as math;
import 'package:http/http.dart' as http;
import '../database/db_helper.dart';
import '../models/memory.dart';

/// Semantic Vector Search (RAG) service:
/// - Uses Gemini (`text-embedding-004`) or OpenAI (`text-embedding-3-small`) embeddings when available
/// - Falls back seamlessly to a deterministic 128-dim local hashed token/trigram vector (works offline)
/// - Persists vectors in SQLite (`memory_vectors`) keyed by content hash to avoid recomputation
class VectorRagService {
  static final VectorRagService instance = VectorRagService._();
  VectorRagService._();

  static const int localDims = 128;
  static const String localModelId = 'local-hash-v1';

  final _dbHelper = DBHelper();

  static bool shouldUseFullContext(String query, List<Memory> memories) {
    if (memories.length <= 20) return true;
    final lower = query.toLowerCase();
    const globalPatterns = [
      'today',
      'yesterday',
      'this week',
      'last week',
      'this month',
      'last month',
      'all my',
      'every ',
      'everything',
      'how many',
      'list all',
      'recent',
      'latest',
      'reminder',
    ];
    return globalPatterns.any(lower.contains);
  }

  static String memoryDocumentText(Memory m) {
    final parts = <String>[
      m.type.name,
      m.title,
      m.content,
      m.tags.join(' '),
      m.locationName ?? '',
      m.weatherSummary ?? '',
      m.aiAnalysis?.description ?? '',
      m.aiAnalysis?.summary ?? '',
      (m.aiAnalysis?.keyPoints ?? const []).join(' '),
      (m.aiAnalysis?.actionItems ?? const []).join(' '),
      m.aiAnalysis?.extractedText ?? '',
      (m.aiAnalysis?.extractedUrls ?? const []).join(' '),
    ];
    return parts.where((p) => p.trim().isNotEmpty).join(' ').trim();
  }

  static String contentHash(String text) {
    var hash = 0x811c9dc5;
    for (var i = 0; i < text.length; i++) {
      hash ^= text.codeUnitAt(i);
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  static List<double> localEmbedding(String text) {
    final vec = List<double>.filled(localDims, 0.0);
    final normalized = text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    if (normalized.isEmpty) return vec;

    void addFeature(String feature, double weight) {
      var h = 0x811c9dc5;
      for (var i = 0; i < feature.length; i++) {
        h ^= feature.codeUnitAt(i);
        h = (h * 0x01000193) & 0xFFFFFFFF;
      }
      final idx = h % localDims;
      final sign = ((h >> 16) & 1) == 0 ? 1.0 : -1.0;
      vec[idx] += sign * weight;
    }

    final words = normalized.split(RegExp(r'\s+')).where((w) => w.length >= 2);
    for (final w in words) {
      addFeature('w:$w', 1.4);
      if (w.length >= 4) {
        for (var i = 0; i <= w.length - 3; i++) {
          addFeature('g:${w.substring(i, i + 3)}', 0.45);
        }
      }
    }

    double normSq = 0;
    for (final v in vec) {
      normSq += v * v;
    }
    if (normSq == 0) return vec;
    final invNorm = 1.0 / math.sqrt(normSq);
    return vec.map((v) => v * invNorm).toList();
  }

  static double cosineSimilarity(List<double> a, List<double> b) {
    if (a.isEmpty || b.isEmpty || a.length != b.length) return 0.0;
    double dot = 0;
    double normA = 0;
    double normB = 0;
    for (var i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
      normA += a[i] * a[i];
      normB += b[i] * b[i];
    }
    if (normA == 0 || normB == 0) return 0.0;
    return dot / (math.sqrt(normA) * math.sqrt(normB));
  }

  Future<List<double>?> _embedWithApi({
    required String text,
    required String provider,
    required String apiKey,
    required String endpoint,
  }) async {
    if (apiKey.trim().isEmpty) return null;
    try {
      if (provider == 'gemini') {
        final base = endpoint.trim().isNotEmpty
            ? endpoint.trim().replaceFirst(RegExp(r'/+$'), '')
            : 'https://generativelanguage.googleapis.com';
        final uri = Uri.parse(
          '$base/v1beta/models/text-embedding-004:embedContent?key=$apiKey',
        );
        final res = await http
            .post(
              uri,
              headers: {'Content-Type': 'application/json'},
              body: json.encode({
                'content': {
                  'parts': [
                    {'text': text.length > 2000 ? text.substring(0, 2000) : text},
                  ],
                },
              }),
            )
            .timeout(const Duration(seconds: 6));
        if (res.statusCode != 200) return null;
        final data = json.decode(res.body) as Map<String, dynamic>;
        final values = (data['embedding'] as Map<String, dynamic>?)?['values'];
        if (values is List) {
          return values.map((e) => (e as num).toDouble()).toList();
        }
      } else if (provider == 'openai') {
        final base = endpoint.trim().isNotEmpty
            ? endpoint.trim().replaceFirst(RegExp(r'/+$'), '')
            : 'https://api.openai.com/v1';
        final res = await http
            .post(
              Uri.parse('$base/embeddings'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $apiKey',
              },
              body: json.encode({
                'model': 'text-embedding-3-small',
                'input': text.length > 2000 ? text.substring(0, 2000) : text,
              }),
            )
            .timeout(const Duration(seconds: 6));
        if (res.statusCode != 200) return null;
        final data = json.decode(res.body) as Map<String, dynamic>;
        final list = data['data'] as List?;
        final emb = (list?.firstOrNull as Map<String, dynamic>?)?['embedding'];
        if (emb is List) {
          return emb.map((e) => (e as num).toDouble()).toList();
        }
      }
    } catch (_) {}
    return null;
  }

  /// Retrieves the top-K semantically similar memories for [query].
  /// Falls back to full context for small vaults (<= 20) or global/temporal questions.
  Future<List<Memory>> retrieveTopK(
    String query,
    List<Memory> memories, {
    int topK = 15,
    String provider = '',
    String apiKey = '',
    String endpoint = '',
  }) async {
    if (memories.isEmpty || shouldUseFullContext(query, memories)) {
      return memories;
    }

    final useCloudModel =
        (provider == 'gemini' || provider == 'openai') && apiKey.isNotEmpty;
    final cloudModelId = provider == 'gemini'
        ? 'gemini-text-embedding-004'
        : 'openai-text-embedding-3-small';

    List<double>? queryVec;
    var activeModel = localModelId;
    if (useCloudModel) {
      queryVec = await _embedWithApi(
        text: query,
        provider: provider,
        apiKey: apiKey,
        endpoint: endpoint,
      );
      if (queryVec != null) {
        activeModel = cloudModelId;
      }
    }
    queryVec ??= localEmbedding(query);

    final cached = await _dbHelper.getMemoryVectors(model: activeModel);
    final queryLower = query.toLowerCase();
    final scored = <({Memory memory, double score})>[];
    var cloudUpdates = 0;

    for (final m in memories) {
      final doc = memoryDocumentText(m);
      final hash = contentHash(doc);
      List<double>? vec;
      final existing = cached[m.id];
      if (existing != null &&
          existing.hash == hash &&
          existing.vector.length == queryVec.length) {
        vec = existing.vector;
      } else {
        if (activeModel != localModelId && cloudUpdates < 6) {
          vec = await _embedWithApi(
            text: doc,
            provider: provider,
            apiKey: apiKey,
            endpoint: endpoint,
          );
          if (vec != null) cloudUpdates++;
        }
        if (vec == null || vec.length != queryVec.length) {
          vec = activeModel == localModelId ? localEmbedding(doc) : null;
        }
        if (vec != null) {
          try {
            await _dbHelper.upsertMemoryVector(
              memoryId: m.id,
              embedding: vec,
              model: activeModel,
              contentHash: hash,
            );
          } catch (_) {}
        }
      }

      var sim = vec != null
          ? cosineSimilarity(queryVec, vec)
          : cosineSimilarity(localEmbedding(query), localEmbedding(doc));

      // Gentle lexical/location boost so exact place/tag queries never drop out
      if (m.locationName != null &&
          m.locationName!.isNotEmpty &&
          queryLower.contains(m.locationName!.toLowerCase().split(',').first.trim())) {
        sim += 0.35;
      }
      if (m.tags.any((t) => t.trim().isNotEmpty && queryLower.contains(t.toLowerCase()))) {
        sim += 0.25;
      }
      if (sim.isNaN) sim = 0.0;
      scored.add((memory: m, score: sim));
    }

    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.take(topK).map((e) => e.memory).toList();
  }
}
