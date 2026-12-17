import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../models/memory.dart';
import '../utils/memory_resurfacer.dart';
import '../utils/secure_storage.dart';

class VaultImportResult {
  final int imported;
  final int skipped;
  final int mediaRestored;
  final int failed;

  const VaultImportResult({
    required this.imported,
    required this.skipped,
    required this.mediaRestored,
    required this.failed,
  });
}

class DBHelper {
  static final DBHelper _instance = DBHelper._internal();
  factory DBHelper() => _instance;
  DBHelper._internal();

  static String databaseName = 'memory_box.db';
  static Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final String path;
    if (databaseName == inMemoryDatabasePath) {
      path = inMemoryDatabasePath;
    } else {
      final dbPath = await getDatabasesPath();
      path = join(dbPath, databaseName);
    }

    return await openDatabase(
      path,
      version: 11,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
      onOpen: (db) async {
        try {
          await db.execute('''
            UPDATE memories 
            SET type = 'screenshot' 
            WHERE type = 'photo' 
              AND (
                tags LIKE '%screenshot%' 
                OR media_path LIKE '%screenshot%' 
                OR media_path LIKE '%screencap%'
                OR title LIKE '%screen capture%'
              )
          ''');
        } catch (_) {}
      },
    );
  }

  Future<void> close() async {
    if (_database != null) {
      await _database!.close();
      _database = null;
    }
  }

  Future<void> _onCreate(Database db, int version) async {
    // Create memories table
    await db.execute('''
      CREATE TABLE memories (
        id TEXT PRIMARY KEY,
        type TEXT NOT NULL,
        title TEXT NOT NULL,
        content TEXT NOT NULL,
        media_path TEXT,
        ai_analysis TEXT,
        tags TEXT,
        created_at TEXT NOT NULL,
        is_pinned INTEGER DEFAULT 0,
        dont_resurface INTEGER DEFAULT 0,
        latitude REAL,
        longitude REAL,
        location_name TEXT,
        weather_summary TEXT,
        reminder_at TEXT
      )
    ''');

    // Create settings table
    await db.execute('''
      CREATE TABLE settings (
        id INTEGER PRIMARY KEY DEFAULT 1,
        provider TEXT NOT NULL,
        api_key TEXT,
        api_endpoint TEXT,
        model_name TEXT,
        use_system_stt INTEGER DEFAULT 1,
        system_overlay_enabled INTEGER DEFAULT 0,
        pending_overlay_action TEXT,
        biometric_lock_enabled INTEGER DEFAULT 0
      )
    ''');

    // Create provider_configs table
    await db.execute('''
      CREATE TABLE provider_configs (
        provider TEXT PRIMARY KEY,
        api_key TEXT,
        api_endpoint TEXT,
        model_name TEXT
      )
    ''');

    // Create memory_vectors table for semantic RAG embeddings
    await db.execute('''
      CREATE TABLE IF NOT EXISTS memory_vectors (
        memory_id TEXT PRIMARY KEY,
        embedding_json TEXT NOT NULL,
        model TEXT NOT NULL,
        content_hash TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    // Create smart_collections table for accepted/renamed/dismissed clusters
    await db.execute('''
      CREATE TABLE IF NOT EXISTS smart_collections (
        cluster_key TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        status TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    // Insert default settings
    await db.insert('settings', {
      'id': 1,
      'provider': 'github', // Default provider
      'api_key': '',
      'api_endpoint': 'https://models.github.ai/inference',
      'model_name': 'openai/gpt-4o-mini',
      'use_system_stt': 1,
      'system_overlay_enabled': 0,
    });

    // Populate default configurations for all providers
    final providers = [
      {
        'provider': 'local',
        'api_key': '',
        'api_endpoint': 'http://localhost:11434',
        'model_name': 'qwen2.5:14b',
      },
      {
        'provider': 'github',
        'api_key': '',
        'api_endpoint': 'https://models.github.ai/inference',
        'model_name': 'openai/gpt-4o-mini',
      },
      {
        'provider': 'openai',
        'api_key': '',
        'api_endpoint': 'https://api.openai.com/v1',
        'model_name': 'gpt-4.1-mini',
      },
      {
        'provider': 'gemini',
        'api_key': '',
        'api_endpoint': 'https://generativelanguage.googleapis.com',
        'model_name': 'gemini-3.5-flash-lite',
      },
      {
        'provider': 'groq',
        'api_key': '',
        'api_endpoint': 'https://api.groq.com/openai/v1',
        'model_name': 'openai/gpt-oss-120b',
      },
      {
        'provider': 'openrouter',
        'api_key': '',
        'api_endpoint': 'https://openrouter.ai/api/v1',
        'model_name': 'openrouter/free',
      },
      {
        'provider': 'grok',
        'api_key': '',
        'api_endpoint': 'https://api.x.ai/v1',
        'model_name': 'grok-3',
      },
      {
        'provider': 'deepseek',
        'api_key': '',
        'api_endpoint': 'https://api.deepseek.com/v1',
        'model_name': 'deepseek-chat',
      },
      {
        'provider': 'claude',
        'api_key': '',
        'api_endpoint': 'https://api.anthropic.com/v1',
        'model_name': 'claude-sonnet-4-20250514',
      },
      {
        'provider': 'huggingface',
        'api_key': '',
        'api_endpoint': 'https://router.huggingface.co/v1',
        'model_name': 'meta-llama/Llama-3.3-70B-Instruct',
      },
    ];

    for (final p in providers) {
      await db.insert('provider_configs', p);
    }
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      // Create provider_configs table if migrating from version 1
      await db.execute('''
        CREATE TABLE provider_configs (
          provider TEXT PRIMARY KEY,
          api_key TEXT,
          api_endpoint TEXT,
          model_name TEXT
        )
      ''');

      // Populate default configurations
      final providers = [
        {
          'provider': 'local',
          'api_key': '',
          'api_endpoint': 'http://localhost:11434',
          'model_name': 'gemma3:4b',
        },
        {
          'provider': 'github',
          'api_key': '',
          'api_endpoint': 'https://models.github.ai/inference',
          'model_name': 'openai/gpt-4o-mini',
        },
        {
          'provider': 'openai',
          'api_key': '',
          'api_endpoint': 'https://api.openai.com/v1',
          'model_name': 'gpt-4o-mini',
        },
        {
          'provider': 'gemini',
          'api_key': '',
          'api_endpoint': 'https://generativelanguage.googleapis.com',
          'model_name': 'gemini-1.5-flash',
        },
        {
          'provider': 'claude',
          'api_key': '',
          'api_endpoint': 'https://api.anthropic.com/v1',
          'model_name': 'claude-3-5-sonnet-20241022',
        },
      ];

      for (final p in providers) {
        await db.insert(
          'provider_configs',
          p,
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }

      // Migrate existing active settings in 'settings' table to the corresponding provider's configuration
      final List<Map<String, dynamic>> currentSettings = await db.query(
        'settings',
        where: 'id = 1',
      );
      if (currentSettings.isNotEmpty) {
        final currentProvider =
            currentSettings[0]['provider'] as String? ?? 'github';
        final apiKey = currentSettings[0]['api_key'] as String? ?? '';
        final apiEndpoint = currentSettings[0]['api_endpoint'] as String? ?? '';
        final modelName = currentSettings[0]['model_name'] as String? ?? '';

        await db.update(
          'provider_configs',
          {
            'api_key': apiKey,
            'api_endpoint': apiEndpoint,
            'model_name': modelName,
          },
          where: 'provider = ?',
          whereArgs: [currentProvider],
        );
      }
    }
    if (oldVersion < 3) {
      await db.execute(
        'ALTER TABLE settings ADD COLUMN use_system_stt INTEGER DEFAULT 1',
      );
    }
    if (oldVersion < 4) {
      try {
        await db.execute(
          'ALTER TABLE settings ADD COLUMN system_overlay_enabled INTEGER DEFAULT 0',
        );
      } catch (_) {}
    }
    if (oldVersion < 5) {
      try {
        await db.execute(
          'ALTER TABLE settings ADD COLUMN pending_overlay_action TEXT',
        );
      } catch (_) {}
    }
    if (oldVersion < 6) {
      await _migrateApiKeysToSecureStorage(db);
    }
    if (oldVersion < 7) {
      try {
        await db.execute(
          'ALTER TABLE memories ADD COLUMN is_pinned INTEGER DEFAULT 0',
        );
      } catch (_) {}
      try {
        await db.execute(
          'ALTER TABLE settings ADD COLUMN biometric_lock_enabled INTEGER DEFAULT 0',
        );
      } catch (_) {}
    }
    if (oldVersion < 8) {
      final newProviders = [
        {
          'provider': 'groq',
          'api_key': '',
          'api_endpoint': 'https://api.groq.com/openai/v1',
          'model_name': 'openai/gpt-oss-120b',
        },
        {
          'provider': 'openrouter',
          'api_key': '',
          'api_endpoint': 'https://openrouter.ai/api/v1',
          'model_name': 'openrouter/free',
        },
        {
          'provider': 'grok',
          'api_key': '',
          'api_endpoint': 'https://api.x.ai/v1',
          'model_name': 'grok-3',
        },
        {
          'provider': 'deepseek',
          'api_key': '',
          'api_endpoint': 'https://api.deepseek.com/v1',
          'model_name': 'deepseek-chat',
        },
        {
          'provider': 'huggingface',
          'api_key': '',
          'api_endpoint': 'https://router.huggingface.co/v1',
          'model_name': 'meta-llama/Llama-3.3-70B-Instruct',
        },
      ];
      for (final p in newProviders) {
        await db.insert(
          'provider_configs',
          p,
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    }
    if (oldVersion < 9) {
      try {
        await db.execute(
          'ALTER TABLE memories ADD COLUMN dont_resurface INTEGER DEFAULT 0',
        );
      } catch (_) {}
    }
    if (oldVersion < 10) {
      for (final statement in [
        'ALTER TABLE memories ADD COLUMN latitude REAL',
        'ALTER TABLE memories ADD COLUMN longitude REAL',
        'ALTER TABLE memories ADD COLUMN location_name TEXT',
        'ALTER TABLE memories ADD COLUMN weather_summary TEXT',
        'ALTER TABLE memories ADD COLUMN reminder_at TEXT',
      ]) {
        try {
          await db.execute(statement);
        } catch (_) {}
      }
    }
    if (oldVersion < 11) {
      try {
        await db.execute('''
          CREATE TABLE IF NOT EXISTS memory_vectors (
            memory_id TEXT PRIMARY KEY,
            embedding_json TEXT NOT NULL,
            model TEXT NOT NULL,
            content_hash TEXT NOT NULL,
            updated_at TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS smart_collections (
            cluster_key TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            status TEXT NOT NULL,
            updated_at TEXT NOT NULL
          )
        ''');
      } catch (_) {}
    }
  }

  Future<void> _migrateApiKeysToSecureStorage(Database db) async {
    try {
      final settingsRows = await db.query('settings', where: 'id = 1');
      if (settingsRows.isNotEmpty) {
        final provider = settingsRows.first['provider'] as String? ?? 'github';
        final apiKey = settingsRows.first['api_key'] as String? ?? '';
        if (apiKey.isNotEmpty) {
          await SecureStorage.saveApiKey(provider, apiKey);
        }
      }

      final providerRows = await db.query('provider_configs');
      for (final row in providerRows) {
        final provider = row['provider'] as String?;
        final apiKey = row['api_key'] as String? ?? '';
        if (provider != null && provider.isNotEmpty && apiKey.isNotEmpty) {
          await SecureStorage.saveApiKey(provider, apiKey);
        }
      }

      await db.update('settings', {'api_key': ''}, where: 'id = 1');
      await db.update('provider_configs', {'api_key': ''});
    } catch (_) {
      // Keep migration non-fatal so old databases can still open.
    }
  }

  // --- MEMORY OPERATIONS ---

  Future<int> insertMemory(Memory memory) async {
    final db = await database;
    return await db.insert(
      'memories',
      memory.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Memory>> getMemories({String? search, String? type}) async {
    final db = await database;
    String? whereClause;
    List<dynamic>? whereArgs;

    if (search != null && search.isNotEmpty && type != null && type != 'all') {
      whereClause =
          '(title LIKE ? OR content LIKE ? OR tags LIKE ? OR ai_analysis LIKE ? OR location_name LIKE ?) AND type = ?';
      whereArgs = [
        '%$search%',
        '%$search%',
        '%$search%',
        '%$search%',
        '%$search%',
        type,
      ];
    } else if (search != null && search.isNotEmpty) {
      whereClause =
          'title LIKE ? OR content LIKE ? OR tags LIKE ? OR ai_analysis LIKE ? OR location_name LIKE ?';
      whereArgs = [
        '%$search%',
        '%$search%',
        '%$search%',
        '%$search%',
        '%$search%',
      ];
    } else if (type != null && type != 'all') {
      whereClause = 'type = ?';
      whereArgs = [type];
    }

    final List<Map<String, dynamic>> maps = await db.query(
      'memories',
      where: whereClause,
      whereArgs: whereArgs,
      orderBy: 'is_pinned DESC, created_at DESC',
    );

    return List.generate(maps.length, (i) {
      return Memory.fromMap(maps[i]);
    });
  }

  Future<int> togglePin(String id, bool isPinned) async {
    final db = await database;
    return await db.update(
      'memories',
      {'is_pinned': isPinned ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> toggleDontResurface(String id, bool dontResurface) async {
    final db = await database;
    return await db.update(
      'memories',
      {'dont_resurface': dontResurface ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> updateReminder(String id, DateTime? reminderAt) async {
    final db = await database;
    return await db.update(
      'memories',
      {'reminder_at': reminderAt?.toIso8601String()},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<Memory?> getMemoryById(String id) async {
    final db = await database;
    final rows = await db.query(
      'memories',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Memory.fromMap(rows.first);
  }

  /// Retrieves Google Photos-style curated highlights for "On This Day" / "From your past".
  /// Excludes any memory marked as `dont_resurface`.
  Future<List<ResurfacedMemory>> getResurfacedHighlights({
    DateTime? now,
    int limit = 3,
  }) async {
    final memories = await getMemories();
    return MemoryResurfacer.select(memories, now: now, limit: limit);
  }

  /// Retrieves memories for the "On This Day" / "From your past" feature.
  /// Excludes any memory marked as `dont_resurface`.
  Future<List<Memory>> getOnThisDayMemories() async {
    final highlights = await getResurfacedHighlights();
    return highlights.map((h) => h.memory).toList();
  }

  Future<int> deleteMemory(String id) async {
    final db = await database;
    await db.delete('memory_vectors', where: 'memory_id = ?', whereArgs: [id]);
    return await db.delete('memories', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> purgeAllMemories() async {
    final db = await database;
    await db.delete('memory_vectors');
    await db.delete('smart_collections');
    await _ensureRecallChatTable(db);
    await db.delete('recall_chat_state');
    return await db.delete('memories');
  }

  // --- VECTOR EMBEDDING OPERATIONS (RAG) ---

  Future<void> upsertMemoryVector({
    required String memoryId,
    required List<double> embedding,
    required String model,
    required String contentHash,
  }) async {
    final db = await database;
    await db.insert(
      'memory_vectors',
      {
        'memory_id': memoryId,
        'embedding_json': json.encode(embedding),
        'model': model,
        'content_hash': contentHash,
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Map<String, ({List<double> vector, String model, String hash})>>
      getMemoryVectors({String? model}) async {
    final db = await database;
    final rows = await db.query(
      'memory_vectors',
      where: model != null ? 'model = ?' : null,
      whereArgs: model != null ? [model] : null,
    );
    final result =
        <String, ({List<double> vector, String model, String hash})>{};
    for (final row in rows) {
      final id = row['memory_id'] as String?;
      final raw = row['embedding_json'] as String?;
      if (id == null || raw == null) continue;
      try {
        final decoded = (json.decode(raw) as List)
            .map((e) => (e as num).toDouble())
            .toList();
        result[id] = (
          vector: decoded,
          model: (row['model'] ?? '').toString(),
          hash: (row['content_hash'] ?? '').toString(),
        );
      } catch (_) {}
    }
    return result;
  }

  // --- SMART COLLECTION OVERRIDES ---

  Future<void> upsertCollectionOverride({
    required String clusterKey,
    required String title,
    required String status,
  }) async {
    final db = await database;
    await db.insert(
      'smart_collections',
      {
        'cluster_key': clusterKey,
        'title': title,
        'status': status,
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Map<String, ({String title, String status})>>
      getCollectionOverrides() async {
    final db = await database;
    final rows = await db.query('smart_collections');
    final map = <String, ({String title, String status})>{};
    for (final row in rows) {
      final key = row['cluster_key'] as String?;
      if (key == null || key.isEmpty) continue;
      map[key] = (
        title: (row['title'] ?? '').toString(),
        status: (row['status'] ?? 'accepted').toString(),
      );
    }
    return map;
  }

  Future<String> exportAllDataAsJson() async {
    final memories = await getMemories();
    final data = {
      'exported_at': DateTime.now().toIso8601String(),
      'version': '1.0.0',
      'total_memories': memories.length,
      'memories': memories.map((m) => m.toMap()).toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  Future<String> exportMemoriesAsMarkdown() async {
    final memories = await getMemories();
    final buffer = StringBuffer();
    buffer.writeln('# Memory Box Vault Export');
    buffer.writeln('Exported on: ${DateTime.now().toIso8601String()}');
    buffer.writeln('Total Memories: ${memories.length}\n');

    for (final memory in memories) {
      buffer.writeln('## [${memory.type.name.toUpperCase()}] ${memory.title}');
      buffer.writeln('**Date:** ${memory.createdAt.toIso8601String()}');
      if (memory.tags.isNotEmpty) {
        buffer.writeln('**Tags:** ${memory.tags.map((t) => '#$t').join(' ')}');
      }
      if (memory.content.isNotEmpty) {
        buffer.writeln('\n${memory.content}\n');
      }
      if (memory.aiAnalysis != null) {
        buffer.writeln('### AI Analysis');
        buffer.writeln(memory.aiAnalysis!.description);
        if (memory.aiAnalysis!.extractedText.isNotEmpty) {
          buffer.writeln('\n*Extracted Text:*');
          buffer.writeln(memory.aiAnalysis!.extractedText);
        }
        if (memory.aiAnalysis!.extractedUrls.isNotEmpty) {
          buffer.writeln('\n*Extracted URLs:*');
          for (final url in memory.aiAnalysis!.extractedUrls) {
            buffer.writeln('- $url');
          }
        }
      }
      buffer.writeln('\n---\n');
    }
    return buffer.toString();
  }

  static String _yamlQuote(String value) {
    final escaped = value
        .replaceAll('\\', '\\\\')
        .replaceAll('"', '\\"')
        .replaceAll('\r', '')
        .replaceAll('\n', '\\n');
    return '"$escaped"';
  }

  /// Generates a filesystem-safe, deterministic filename for a memory's Markdown export.
  static String buildMemoryExportFileName(Memory memory) {
    final datePart =
        '${memory.createdAt.year.toString().padLeft(4, '0')}-${memory.createdAt.month.toString().padLeft(2, '0')}-${memory.createdAt.day.toString().padLeft(2, '0')}';
    final rawSlug = memory.title
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final slug = rawSlug.isEmpty
        ? memory.type.name
        : (rawSlug.length > 40 ? rawSlug.substring(0, 40) : rawSlug);
    final shortId = memory.id.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
    final suffix = shortId.length > 8 ? shortId.substring(0, 8) : shortId;
    return '${datePart}_${slug}_$suffix.md';
  }

  /// Formats a single memory as an Obsidian-compatible Markdown note with YAML frontmatter.
  static String formatMemoryAsObsidianMarkdown(
    Memory memory, {
    List<String> relativeMediaPaths = const [],
  }) {
    final buffer = StringBuffer();
    buffer.writeln('---');
    buffer.writeln('id: ${_yamlQuote(memory.id)}');
    buffer.writeln('title: ${_yamlQuote(memory.title)}');
    buffer.writeln('type: ${memory.type.name}');
    buffer.writeln('created_at: ${_yamlQuote(memory.createdAt.toIso8601String())}');
    buffer.writeln('pinned: ${memory.isPinned}');
    buffer.writeln('dont_resurface: ${memory.dontResurface}');
    if (memory.locationName != null && memory.locationName!.trim().isNotEmpty) {
      buffer.writeln('location: ${_yamlQuote(memory.locationName!.trim())}');
    }
    if (memory.weatherSummary != null &&
        memory.weatherSummary!.trim().isNotEmpty) {
      buffer.writeln('weather: ${_yamlQuote(memory.weatherSummary!.trim())}');
    }
    if (memory.reminderAt != null) {
      buffer.writeln(
        'reminder_at: ${_yamlQuote(memory.reminderAt!.toIso8601String())}',
      );
    }
    if (memory.tags.isEmpty) {
      buffer.writeln('tags: []');
    } else {
      buffer.writeln('tags:');
      for (final tag in memory.tags) {
        final trimmed = tag.trim();
        if (trimmed.isNotEmpty) {
          buffer.writeln('  - ${_yamlQuote(trimmed)}');
        }
      }
    }
    if (relativeMediaPaths.isEmpty) {
      buffer.writeln('media: []');
    } else {
      buffer.writeln('media:');
      for (final media in relativeMediaPaths) {
        buffer.writeln('  - ${_yamlQuote(media)}');
      }
    }
    final urls = memory.aiAnalysis?.extractedUrls ?? const [];
    if (urls.isNotEmpty) {
      buffer.writeln('urls:');
      for (final url in urls) {
        buffer.writeln('  - ${_yamlQuote(url)}');
      }
    }
    buffer.writeln('---');
    buffer.writeln();
    buffer.writeln('# ${memory.title}');
    buffer.writeln();

    for (final media in relativeMediaPaths) {
      final linkTarget = '../$media';
      final lower = media.toLowerCase();
      final isImage = lower.endsWith('.png') ||
          lower.endsWith('.jpg') ||
          lower.endsWith('.jpeg') ||
          lower.endsWith('.webp') ||
          lower.endsWith('.gif');
      final label = basename(media);
      if (isImage) {
        buffer.writeln('![$label]($linkTarget)');
      } else {
        buffer.writeln('[$label]($linkTarget)');
      }
    }
    if (relativeMediaPaths.isNotEmpty) {
      buffer.writeln();
    }

    if (memory.content.trim().isNotEmpty) {
      buffer.writeln(memory.content.trim());
      buffer.writeln();
    }

    if (memory.aiAnalysis != null) {
      final analysis = memory.aiAnalysis!;
      buffer.writeln('## AI Analysis');
      buffer.writeln();
      if (analysis.description.trim().isNotEmpty) {
        buffer.writeln(analysis.description.trim());
        buffer.writeln();
      }
      if (analysis.extractedText.trim().isNotEmpty) {
        buffer.writeln('### Extracted Text');
        buffer.writeln();
        buffer.writeln(analysis.extractedText.trim());
        buffer.writeln();
      }
      if (analysis.extractedUrls.isNotEmpty) {
        buffer.writeln('### Extracted URLs');
        buffer.writeln();
        for (final url in analysis.extractedUrls) {
          buffer.writeln('- $url');
        }
        buffer.writeln();
      }
    }

    return buffer.toString();
  }

  /// Exports the entire vault as a structured ZIP file containing:
  /// - `memories/*.md`: Per-memory Obsidian-compatible Markdown notes with YAML frontmatter
  /// - `memories.md`: Combined Markdown export of all memories
  /// - `memories.json`: Complete JSON database dump
  /// - `media/`: Directory with all attached photos, screenshots, and audio files
  Future<File> exportVaultAsZip({Directory? targetDirectory}) async {
    final memories = await getMemories();
    final jsonContent = await exportAllDataAsJson();
    final markdownContent = await exportMemoriesAsMarkdown();

    final archive = Archive();

    // 1. Add combined markdown file
    final mdBytes = utf8.encode(markdownContent);
    archive.addFile(ArchiveFile('memories.md', mdBytes.length, mdBytes));

    // 2. Add JSON file
    final jsonBytes = utf8.encode(jsonContent);
    archive.addFile(ArchiveFile('memories.json', jsonBytes.length, jsonBytes));

    // 3. Add media files and per-memory Obsidian Markdown notes with YAML frontmatter
    final addedFileNames = <String>{};
    final addedNoteNames = <String>{};
    for (final memory in memories) {
      final relativeMediaPaths = <String>[];
      for (final path in memory.mediaPaths) {
        final file = File(path);
        if (file.existsSync()) {
          final fileName = basename(path);
          final archiveMediaPath = 'media/$fileName';
          relativeMediaPaths.add(archiveMediaPath);
          if (!addedFileNames.contains(fileName)) {
            addedFileNames.add(fileName);
            try {
              final fileBytes = await file.readAsBytes();
              archive.addFile(
                ArchiveFile(archiveMediaPath, fileBytes.length, fileBytes),
              );
            } catch (_) {}
          }
        }
      }

      var noteFileName = buildMemoryExportFileName(memory);
      var collisionIndex = 1;
      while (addedNoteNames.contains(noteFileName)) {
        final base = noteFileName.substring(0, noteFileName.length - 3);
        noteFileName = '${base}_$collisionIndex.md';
        collisionIndex++;
      }
      addedNoteNames.add(noteFileName);

      final noteContent = formatMemoryAsObsidianMarkdown(
        memory,
        relativeMediaPaths: relativeMediaPaths,
      );
      final noteBytes = utf8.encode(noteContent);
      archive.addFile(
        ArchiveFile('memories/$noteFileName', noteBytes.length, noteBytes),
      );
    }

    final zipEncoder = ZipEncoder();
    final zipData = zipEncoder.encode(archive);

    Directory outputDir;
    if (targetDirectory != null) {
      outputDir = targetDirectory;
    } else {
      try {
        outputDir = await getTemporaryDirectory();
      } catch (_) {
        outputDir = Directory.systemTemp;
      }
    }
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final zipFile = File(join(outputDir.path, 'memory_box_backup_$timestamp.zip'));
    await zipFile.writeAsBytes(zipData);
    return zipFile;
  }

  /// Restores a Memory Box vault from either a `.zip` archive (produced by
  /// [exportVaultAsZip]) or a `.json` dump (produced by [exportAllDataAsJson]),
  /// auto-detecting format by file extension or magic bytes.
  Future<VaultImportResult> importVaultFromFile(
    File file, {
    Directory? mediaOutputDirectory,
  }) async {
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw const FormatException('The selected backup file is empty.');
    }

    final lowerName = basename(file.path).toLowerCase();
    final isZipMagic = bytes.length >= 2 && bytes[0] == 0x50 && bytes[1] == 0x4B;
    if (lowerName.endsWith('.zip') || isZipMagic) {
      return importVaultFromZipBytes(
        bytes,
        mediaOutputDirectory: mediaOutputDirectory,
      );
    }

    final content = utf8.decode(bytes);
    return importVaultFromJson(content);
  }

  /// Restores memories and `media/` attachments from a Memory Box backup ZIP.
  /// Duplicate memory IDs already stored locally are skipped.
  Future<VaultImportResult> importVaultFromZip(
    File zipFile, {
    Directory? mediaOutputDirectory,
  }) async {
    final bytes = await zipFile.readAsBytes();
    return importVaultFromZipBytes(
      bytes,
      mediaOutputDirectory: mediaOutputDirectory,
    );
  }

  Future<VaultImportResult> importVaultFromZipBytes(
    List<int> zipBytes, {
    Directory? mediaOutputDirectory,
  }) async {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(zipBytes);
    } catch (_) {
      throw const FormatException('Could not read ZIP archive.');
    }

    ArchiveFile? jsonEntry;
    final mediaEntries = <ArchiveFile>[];
    for (final entry in archive.files) {
      if (!entry.isFile) continue;
      final normalized = entry.name.replaceAll('\\', '/');
      if (normalized == 'memories.json' ||
          normalized.endsWith('/memories.json')) {
        jsonEntry ??= entry;
      } else if (normalized.startsWith('media/') ||
          normalized.contains('/media/')) {
        mediaEntries.add(entry);
      }
    }

    if (jsonEntry == null) {
      throw const FormatException(
        'This ZIP does not contain memories.json (not a Memory Box backup).',
      );
    }

    final restoredMediaByName = <String, String>{};
    var mediaRestored = 0;

    if (mediaEntries.isNotEmpty) {
      Directory mediaDir;
      if (mediaOutputDirectory != null) {
        mediaDir = mediaOutputDirectory;
      } else {
        try {
          final docs = await getApplicationDocumentsDirectory();
          mediaDir = Directory(join(docs.path, 'imported_media'));
        } catch (_) {
          mediaDir = Directory(join(Directory.systemTemp.path, 'imported_media'));
        }
      }
      if (!await mediaDir.exists()) {
        await mediaDir.create(recursive: true);
      }

      for (final entry in mediaEntries) {
        final safeName = basename(entry.name.replaceAll('\\', '/'));
        if (safeName.isEmpty || safeName == '.' || safeName == '..') continue;
        final dest = File(join(mediaDir.path, safeName));
        if (!await dest.exists()) {
          await dest.writeAsBytes(entry.content);
          mediaRestored++;
        }
        restoredMediaByName[safeName] = dest.path;
      }
    }

    final jsonContent = utf8.decode(jsonEntry.content);
    return _importMemoriesFromJsonString(
      jsonContent,
      restoredMediaByName: restoredMediaByName,
      mediaRestored: mediaRestored,
    );
  }

  /// Restores memories from a JSON string exported by [exportAllDataAsJson]
  /// (or a raw JSON array of memory maps). Duplicate memory IDs are skipped.
  Future<VaultImportResult> importVaultFromJson(String jsonContent) async {
    return _importMemoriesFromJsonString(jsonContent);
  }

  Future<VaultImportResult> _importMemoriesFromJsonString(
    String jsonContent, {
    Map<String, String> restoredMediaByName = const {},
    int mediaRestored = 0,
  }) async {
    final dynamic decoded;
    try {
      decoded = json.decode(jsonContent);
    } catch (_) {
      throw const FormatException('Invalid JSON backup format.');
    }

    final List<dynamic> rawList;
    if (decoded is Map && decoded['memories'] is List) {
      rawList = decoded['memories'] as List<dynamic>;
    } else if (decoded is List) {
      rawList = decoded;
    } else {
      throw const FormatException(
        'Backup JSON must contain a "memories" array.',
      );
    }

    final db = await database;
    final existingRows = await db.query('memories', columns: ['id']);
    final existingIds = existingRows
        .map((row) => row['id']?.toString() ?? '')
        .where((id) => id.isNotEmpty)
        .toSet();

    var imported = 0;
    var skipped = 0;
    var failed = 0;

    for (final item in rawList) {
      if (item is! Map) {
        failed++;
        continue;
      }
      final map = Map<String, dynamic>.from(item);
      final id = map['id']?.toString().trim() ?? '';
      if (id.isEmpty) {
        failed++;
        continue;
      }
      if (existingIds.contains(id)) {
        skipped++;
        continue;
      }

      try {
        // Normalize tags (supports comma-separated String or JSON List)
        if (map['tags'] is List) {
          map['tags'] = (map['tags'] as List)
              .map((t) => t.toString().trim())
              .where((t) => t.isNotEmpty)
              .join(',');
        }
        // Normalize ai_analysis (supports JSON String or nested Map)
        if (map['ai_analysis'] is Map) {
          map['ai_analysis'] = json.encode(map['ai_analysis']);
        }
        // Remap media paths to extracted files inside imported_media/
        final rawMedia = map['media_path']?.toString() ?? '';
        if (rawMedia.trim().isNotEmpty && restoredMediaByName.isNotEmpty) {
          final remapped = rawMedia
              .split('|')
              .map((p) => p.trim())
              .where((p) => p.isNotEmpty)
              .map((p) {
            final name = basename(p.replaceAll('\\', '/'));
            return restoredMediaByName[name] ?? p;
          }).toList();
          map['media_path'] = remapped.join('|');
        }

        final memory = Memory.fromMap(map);
        await db.insert(
          'memories',
          memory.toMap(),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        existingIds.add(id);
        imported++;
      } catch (_) {
        failed++;
      }
    }

    return VaultImportResult(
      imported: imported,
      skipped: skipped,
      mediaRestored: mediaRestored,
      failed: failed,
    );
  }

  // --- SETTINGS OPERATIONS ---

  Future<Map<String, String>> getSettings() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'settings',
      where: 'id = 1',
    );

    if (maps.isNotEmpty) {
      final provider = maps[0]['provider'] as String? ?? 'github';
      final legacyApiKey = maps[0]['api_key'] as String? ?? '';
      var apiKey = await SecureStorage.getApiKey(provider) ?? '';

      if (apiKey.isEmpty && legacyApiKey.isNotEmpty) {
        await SecureStorage.saveApiKey(provider, legacyApiKey);
        await db.update('settings', {'api_key': ''}, where: 'id = 1');
        apiKey = legacyApiKey;
      }

      return {
        'provider': provider,
        'api_key': apiKey,
        'api_endpoint': maps[0]['api_endpoint'] as String? ?? '',
        'model_name': maps[0]['model_name'] as String? ?? '',
        'use_system_stt': maps[0]['use_system_stt']?.toString() ?? '1',
        'system_overlay_enabled':
            maps[0]['system_overlay_enabled']?.toString() ?? '0',
        'pending_overlay_action':
            maps[0]['pending_overlay_action'] as String? ?? '',
        'biometric_lock_enabled':
            maps[0]['biometric_lock_enabled']?.toString() ?? '0',
      };
    }
    return {
      'provider': 'github',
      'api_key': await SecureStorage.getApiKey('github') ?? '',
      'api_endpoint': 'https://models.github.ai/inference',
      'model_name': 'openai/gpt-4o-mini',
      'use_system_stt': '1',
      'system_overlay_enabled': '0',
      'pending_overlay_action': '',
      'biometric_lock_enabled': '0',
    };
  }

  Future<bool> getBiometricLockEnabled() async {
    final db = await database;
    try {
      final maps = await db.query(
        'settings',
        columns: ['biometric_lock_enabled'],
        where: 'id = 1',
      );
      if (maps.isNotEmpty) {
        return (maps.first['biometric_lock_enabled'] as int? ?? 0) == 1;
      }
    } catch (_) {}
    return false;
  }

  Future<int> setBiometricLockEnabled(bool enabled) async {
    final db = await database;
    return await db.update(
      'settings',
      {'biometric_lock_enabled': enabled ? 1 : 0},
      where: 'id = 1',
    );
  }

  // --- PENDING OVERLAY ACTION OPERATIONS ---

  Future<int> updatePendingOverlayAction(String? action) async {
    final db = await database;
    return await db.update('settings', {
      'pending_overlay_action': action,
    }, where: 'id = 1');
  }

  Future<String?> getPendingOverlayAction() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'settings',
      columns: ['pending_overlay_action'],
      where: 'id = 1',
    );
    if (maps.isNotEmpty) {
      return maps[0]['pending_overlay_action'] as String?;
    }
    return null;
  }

  Future<int> updateSystemOverlayEnabled(bool enabled) async {
    final db = await database;
    return await db.update('settings', {
      'system_overlay_enabled': enabled ? 1 : 0,
    }, where: 'id = 1');
  }

  Future<int> saveSettings({
    required String provider,
    required String apiKey,
    required String apiEndpoint,
    required String modelName,
    bool? useSystemSTT,
  }) async {
    final db = await database;

    if (apiKey.trim().isEmpty) {
      await SecureStorage.deleteApiKey(provider);
    } else {
      await SecureStorage.saveApiKey(provider, apiKey.trim());
    }

    final Map<String, dynamic> updateData = {
      'provider': provider,
      'api_key': '',
      'api_endpoint': apiEndpoint,
      'model_name': modelName,
    };
    if (useSystemSTT != null) {
      updateData['use_system_stt'] = useSystemSTT ? 1 : 0;
    }

    await db.update('settings', updateData, where: 'id = 1');

    return await db.insert('provider_configs', {
      'provider': provider,
      'api_key': '',
      'api_endpoint': apiEndpoint,
      'model_name': modelName,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<Map<String, String>?> getProviderConfig(String provider) async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'provider_configs',
      where: 'provider = ?',
      whereArgs: [provider],
    );

    if (maps.isNotEmpty) {
      final legacyApiKey = maps[0]['api_key'] as String? ?? '';
      var apiKey = await SecureStorage.getApiKey(provider) ?? '';

      if (apiKey.isEmpty && legacyApiKey.isNotEmpty) {
        await SecureStorage.saveApiKey(provider, legacyApiKey);
        await db.update(
          'provider_configs',
          {'api_key': ''},
          where: 'provider = ?',
          whereArgs: [provider],
        );
        apiKey = legacyApiKey;
      }

      return {
        'provider': maps[0]['provider'] as String,
        'api_key': apiKey,
        'api_endpoint': maps[0]['api_endpoint'] as String? ?? '',
        'model_name': maps[0]['model_name'] as String? ?? '',
      };
    }
    return null;
  }

  // --- SHARED RECALL CHAT STATE (bubble Quick Recall == in-app Recall) ---

  static const int _maxRecallMessages = 60;

  Future<void> _ensureRecallChatTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS recall_chat_state (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        messages_json TEXT NOT NULL DEFAULT '[]',
        draft TEXT NOT NULL DEFAULT '',
        updated_at INTEGER NOT NULL DEFAULT 0
      )
    ''');
  }

  Future<({List<Map<String, dynamic>> messages, String draft})>
      getRecallChatState() async {
    final db = await database;
    await _ensureRecallChatTable(db);
    final rows = await db.query(
      'recall_chat_state',
      where: 'id = 1',
      limit: 1,
    );
    if (rows.isEmpty) {
      return (messages: <Map<String, dynamic>>[], draft: '');
    }
    final rawJson = rows.first['messages_json'] as String? ?? '[]';
    final draft = rows.first['draft'] as String? ?? '';
    try {
      final decoded = json.decode(rawJson);
      if (decoded is List) {
        final messages = decoded
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
        return (messages: messages, draft: draft);
      }
    } catch (_) {}
    return (messages: <Map<String, dynamic>>[], draft: draft);
  }

  Future<List<Map<String, dynamic>>> getRecallMessages() async {
    final state = await getRecallChatState();
    return state.messages;
  }

  Future<void> saveRecallMessages(
    List<Map<String, dynamic>> messages, {
    String? draft,
  }) async {
    final db = await database;
    await _ensureRecallChatTable(db);
    final trimmed = messages.length > _maxRecallMessages
        ? messages.sublist(messages.length - _maxRecallMessages)
        : messages;
    var resolvedDraft = draft;
    if (resolvedDraft == null) {
      final rows = await db.query(
        'recall_chat_state',
        columns: ['draft'],
        where: 'id = 1',
        limit: 1,
      );
      resolvedDraft =
          rows.isNotEmpty ? (rows.first['draft'] as String? ?? '') : '';
    }
    await db.insert(
      'recall_chat_state',
      {
        'id': 1,
        'messages_json': json.encode(trimmed),
        'draft': resolvedDraft,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> saveRecallDraft(String draft) async {
    final db = await database;
    await _ensureRecallChatTable(db);
    final existing = await db.query(
      'recall_chat_state',
      columns: ['messages_json'],
      where: 'id = 1',
      limit: 1,
    );
    final messagesJson = existing.isNotEmpty
        ? (existing.first['messages_json'] as String? ?? '[]')
        : '[]';
    await db.insert(
      'recall_chat_state',
      {
        'id': 1,
        'messages_json': messagesJson,
        'draft': draft,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> clearRecallMessages() async {
    final db = await database;
    await _ensureRecallChatTable(db);
    await db.insert(
      'recall_chat_state',
      {
        'id': 1,
        'messages_json': '[]',
        'draft': '',
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}
