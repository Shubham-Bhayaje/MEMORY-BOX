import 'dart:convert';
import 'package:http/http.dart' as http;
import '../database/db_helper.dart';
import '../models/memory.dart';
import '../utils/secure_storage.dart';
import 'home_widget_service.dart';

class CloudSyncConfig {
  final String url;
  final String anonKey;
  final String? lastSyncedAt;

  const CloudSyncConfig({
    this.url = '',
    this.anonKey = '',
    this.lastSyncedAt,
  });

  bool get isConfigured => url.trim().isNotEmpty && anonKey.trim().isNotEmpty;
}

class CloudSyncResult {
  final int pushed;
  final int pulled;
  final String message;

  const CloudSyncResult({
    required this.pushed,
    required this.pulled,
    required this.message,
  });
}

/// Bring-Your-Own Supabase REST sync service (no hardcoded cloud backend).
/// Syncs memory text/metadata across devices with ID-based merge resolution.
class CloudSyncService {
  static final CloudSyncService instance = CloudSyncService._();
  CloudSyncService._();

  static const _urlKey = 'cloud_sync_url';
  static const _anonKey = 'cloud_sync_anon_key';
  static const _lastKey = 'cloud_sync_last_at';

  static const String supabaseSchemaSql = '''
create table if not exists public.memories (
  id text primary key,
  type text not null,
  title text not null,
  content text not null,
  media_path text,
  ai_analysis text,
  tags text,
  created_at text not null,
  is_pinned integer default 0,
  dont_resurface integer default 0,
  latitude double precision,
  longitude double precision,
  location_name text,
  weather_summary text,
  reminder_at text
);''';

  final _dbHelper = DBHelper();

  Future<CloudSyncConfig> getConfig() async {
    return CloudSyncConfig(
      url: (await SecureStorage.getSecret(_urlKey))?.trim() ?? '',
      anonKey: (await SecureStorage.getSecret(_anonKey))?.trim() ?? '',
      lastSyncedAt: await SecureStorage.getSecret(_lastKey),
    );
  }

  Future<void> saveConfig({required String url, required String anonKey}) async {
    final cleanUrl = url.trim().replaceFirst(RegExp(r'/+$'), '');
    final cleanKey = anonKey.trim();
    if (cleanUrl.isEmpty) {
      await SecureStorage.deleteSecret(_urlKey);
    } else {
      await SecureStorage.saveSecret(_urlKey, cleanUrl);
    }
    if (cleanKey.isEmpty) {
      await SecureStorage.deleteSecret(_anonKey);
    } else {
      await SecureStorage.saveSecret(_anonKey, cleanKey);
    }
  }

  /// Pushes local memories via upsert and pulls remote memories into local SQLite.
  /// Conflict rule: preserves whichever copy has the newer `created_at`, and
  /// adds any memories missing on either side.
  Future<CloudSyncResult> syncNow() async {
    final cfg = await getConfig();
    if (!cfg.isConfigured) {
      return const CloudSyncResult(
        pushed: 0,
        pulled: 0,
        message: 'Enter your Supabase URL and Anon Key first.',
      );
    }

    final baseUri = '${cfg.url}/rest/v1/memories';
    final headers = {
      'Content-Type': 'application/json',
      'apikey': cfg.anonKey,
      'Authorization': 'Bearer ${cfg.anonKey}',
    };

    // 1. Pull remote state
    final pullRes = await http
        .get(Uri.parse('$baseUri?select=*'), headers: headers)
        .timeout(const Duration(seconds: 20));
    if (pullRes.statusCode != 200) {
      throw Exception(
        'Cloud pull failed (HTTP ${pullRes.statusCode}): check URL, key, and table schema.',
      );
    }

    final remoteList = (json.decode(pullRes.body) as List)
        .whereType<Map<String, dynamic>>()
        .toList();
    final remoteById = <String, Memory>{};
    for (final row in remoteList) {
      try {
        final mem = Memory.fromMap(row);
        remoteById[mem.id] = mem;
      } catch (_) {}
    }

    final localList = await _dbHelper.getMemories();
    final localById = {for (final m in localList) m.id: m};

    // 2. Pull newer/missing remote memories into local DB
    var pulled = 0;
    for (final remote in remoteById.values) {
      final local = localById[remote.id];
      if (local == null || remote.createdAt.isAfter(local.createdAt)) {
        // Keep existing local media path if remote only stores another device's path
        final merged = local != null && local.mediaPath != null
            ? remote.copyWith(mediaPath: local.mediaPath)
            : remote;
        await _dbHelper.insertMemory(merged);
        pulled++;
      }
    }

    // 3. Push local memories that are missing or newer than remote
    final toPush = <Map<String, dynamic>>[];
    for (final local in localList) {
      final remote = remoteById[local.id];
      if (remote == null || !remote.createdAt.isAfter(local.createdAt)) {
        toPush.add(local.toMap());
      }
    }

    if (toPush.isNotEmpty) {
      final pushRes = await http
          .post(
            Uri.parse('$baseUri?on_conflict=id'),
            headers: {
              ...headers,
              'Prefer': 'resolution=merge-duplicates',
            },
            body: json.encode(toPush),
          )
          .timeout(const Duration(seconds: 25));
      if (pushRes.statusCode != 200 && pushRes.statusCode != 201) {
        throw Exception('Cloud push failed (HTTP ${pushRes.statusCode}).');
      }
    }

    await SecureStorage.saveSecret(_lastKey, DateTime.now().toIso8601String());
    if (pulled > 0) {
      await HomeWidgetService.instance.refreshWidget();
    }

    return CloudSyncResult(
      pushed: toPush.length,
      pulled: pulled,
      message: 'Synced: pushed ${toPush.length}, pulled $pulled.',
    );
  }
}
