import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../database/db_helper.dart';
import '../models/memory.dart';
import '../utils/memory_text_utils.dart';
import '../utils/secure_storage.dart';
import 'home_widget_service.dart';

class TelegramSyncResult {
  final int imported;
  final String message;

  const TelegramSyncResult({required this.imported, required this.message});
}

/// Client-side Telegram Bot capture using Bot API `getUpdates` polling (no backend server required).
class TelegramBotService {
  static final TelegramBotService instance = TelegramBotService._();
  TelegramBotService._();

  static const _tokenKey = 'telegram_bot_token';
  static const _offsetKey = 'telegram_last_offset';

  final _dbHelper = DBHelper();

  Future<String> getToken() async =>
      (await SecureStorage.getSecret(_tokenKey))?.trim() ?? '';

  Future<void> saveToken(String token) async {
    final clean = token.trim();
    if (clean.isEmpty) {
      await SecureStorage.deleteSecret(_tokenKey);
    } else {
      await SecureStorage.saveSecret(_tokenKey, clean);
    }
  }

  Future<String> verifyBot(String token) async {
    final clean = token.trim();
    if (clean.isEmpty) {
      throw Exception('Enter a Telegram bot token from @BotFather.');
    }
    final res = await http
        .get(Uri.parse('https://api.telegram.org/bot$clean/getMe'))
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('Telegram rejected the token (HTTP ${res.statusCode}).');
    }
    final data = json.decode(res.body) as Map<String, dynamic>;
    if (data['ok'] != true) {
      throw Exception('Telegram bot check failed.');
    }
    final username =
        (data['result'] as Map<String, dynamic>?)?['username']?.toString() ??
            'bot';
    return '@$username';
  }

  Future<TelegramSyncResult> syncInbox() async {
    final token = await getToken();
    if (token.isEmpty) {
      return const TelegramSyncResult(
        imported: 0,
        message: 'Save a BotFather token first.',
      );
    }

    final savedOffsetStr = await SecureStorage.getSecret(_offsetKey);
    final offset = int.tryParse(savedOffsetStr ?? '') ?? 0;

    final uri = Uri.parse(
      'https://api.telegram.org/bot$token/getUpdates'
      '?timeout=0${offset > 0 ? '&offset=$offset' : ''}',
    );
    final res = await http.get(uri).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw Exception('Telegram sync failed (HTTP ${res.statusCode}).');
    }

    final payload = json.decode(res.body) as Map<String, dynamic>;
    if (payload['ok'] != true) {
      throw Exception('Telegram API returned ok=false.');
    }

    final updates = (payload['result'] as List?) ?? const [];
    if (updates.isEmpty) {
      return const TelegramSyncResult(
        imported: 0,
        message: 'No new Telegram messages.',
      );
    }

    var maxUpdateId = offset - 1;
    var imported = 0;

    for (final raw in updates) {
      if (raw is! Map<String, dynamic>) continue;
      final updateId = (raw['update_id'] as num?)?.toInt() ?? 0;
      if (updateId > maxUpdateId) maxUpdateId = updateId;

      final msg = (raw['message'] ?? raw['channel_post']) as Map<String, dynamic>?;
      if (msg == null) continue;

      final text = (msg['text'] ?? msg['caption'] ?? '').toString().trim();
      final photos = msg['photo'] as List?;
      String? localImagePath;

      if (photos != null && photos.isNotEmpty) {
        final largest = photos.last as Map<String, dynamic>?;
        final fileId = largest?['file_id']?.toString();
        if (fileId != null && fileId.isNotEmpty) {
          localImagePath = await _downloadTelegramPhoto(token, fileId, updateId);
        }
      }

      if (text.isEmpty && localImagePath == null) continue;

      final dateSec = (msg['date'] as num?)?.toInt();
      final createdAt = dateSec != null
          ? DateTime.fromMillisecondsSinceEpoch(dateSec * 1000)
          : DateTime.now();

      final title = MemoryTextUtils.cleanSubjectTitle(
        text.isNotEmpty ? text.split('\n').first : 'Telegram Photo',
        fallback: localImagePath != null ? 'Telegram Photo' : 'Telegram Note',
      );

      final memory = Memory(
        id: 'tg_$updateId',
        type: localImagePath != null ? MemoryType.photo : MemoryType.text,
        title: title,
        content: text,
        mediaPath: localImagePath,
        tags: const ['telegram', 'imported'],
        createdAt: createdAt,
      );
      await _dbHelper.insertMemory(memory);
      imported++;
    }

    if (maxUpdateId >= 0) {
      await SecureStorage.saveSecret(_offsetKey, '${maxUpdateId + 1}');
    }
    if (imported > 0) {
      await HomeWidgetService.instance.refreshWidget();
    }

    return TelegramSyncResult(
      imported: imported,
      message: imported == 0
          ? 'Checked ${updates.length} updates; nothing new to save.'
          : 'Imported $imported ${imported == 1 ? 'memory' : 'memories'} from Telegram.',
    );
  }

  Future<String?> _downloadTelegramPhoto(
    String token,
    String fileId,
    int updateId,
  ) async {
    try {
      final metaRes = await http
          .get(
            Uri.parse(
              'https://api.telegram.org/bot$token/getFile?file_id=$fileId',
            ),
          )
          .timeout(const Duration(seconds: 10));
      if (metaRes.statusCode != 200) return null;
      final meta = json.decode(metaRes.body) as Map<String, dynamic>;
      final filePath =
          (meta['result'] as Map<String, dynamic>?)?['file_path']?.toString();
      if (filePath == null || filePath.isEmpty) return null;

      final bytesRes = await http
          .get(Uri.parse('https://api.telegram.org/file/bot$token/$filePath'))
          .timeout(const Duration(seconds: 20));
      if (bytesRes.statusCode != 200) return null;

      final docs = await getApplicationDocumentsDirectory();
      final ext = filePath.contains('.') ? filePath.split('.').last : 'jpg';
      final outFile = File('${docs.path}/telegram_$updateId.$ext');
      await outFile.writeAsBytes(bytesRes.bodyBytes);
      return outFile.path;
    } catch (_) {
      return null;
    }
  }
}
