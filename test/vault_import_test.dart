import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:memorybox/database/db_helper.dart';
import 'package:memorybox/models/memory.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('Vault Backup Import (ZIP & JSON)', () {
    late DBHelper dbHelper;
    late Directory tempDir;

    setUp(() async {
      DBHelper.databaseName = inMemoryDatabasePath;
      dbHelper = DBHelper();
      tempDir = await Directory.systemTemp.createTemp('memorybox_import_test_');
    });

    tearDown(() async {
      await dbHelper.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('exports ZIP with media, restores after purge, and skips duplicates',
        () async {
      final sourceMedia = File(p.join(tempDir.path, 'sample_photo.jpg'));
      await sourceMedia.writeAsBytes([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);

      final original = Memory(
        id: 'import-mem-1',
        type: MemoryType.photo,
        title: 'Sunset over the lake',
        content: 'Taken after work.',
        mediaPath: sourceMedia.path,
        tags: const ['travel', 'sunset'],
        createdAt: DateTime(2026, 12, 17, 18, 30),
        aiAnalysis: AIAnalysis(
          title: 'Sunset over the lake',
          description: 'Warm orange sky reflecting on calm water.',
          extractedText: '',
          extractedUrls: const ['https://example.com'],
          tags: const ['lake'],
        ),
        locationName: 'Sample Park',
      );
      await dbHelper.insertMemory(original);

      final zipFile = await dbHelper.exportVaultAsZip(targetDirectory: tempDir);
      expect(await zipFile.exists(), isTrue);

      await dbHelper.purgeAllMemories();
      expect(await dbHelper.getMemories(), isEmpty);

      final restoreDir = Directory(p.join(tempDir.path, 'restored_media'));
      final result = await dbHelper.importVaultFromFile(
        zipFile,
        mediaOutputDirectory: restoreDir,
      );
      expect(result.imported, 1);
      expect(result.skipped, 0);
      expect(result.mediaRestored, 1);
      expect(result.failed, 0);

      final restored = await dbHelper.getMemories();
      expect(restored.length, 1);
      final mem = restored.first;
      expect(mem.id, 'import-mem-1');
      expect(mem.title, 'Sunset over the lake');
      expect(mem.tags, ['travel', 'sunset']);
      expect(mem.locationName, 'Sample Park');
      expect(mem.aiAnalysis?.extractedUrls, ['https://example.com']);
      expect(mem.mediaPath, isNotNull);
      expect(mem.mediaPath!.startsWith(restoreDir.path), isTrue);
      expect(await File(mem.mediaPath!).exists(), isTrue);

      // Re-importing the exact same ZIP skips duplicates and avoids rewriting media.
      final secondRun = await dbHelper.importVaultFromFile(
        zipFile,
        mediaOutputDirectory: restoreDir,
      );
      expect(secondRun.imported, 0);
      expect(secondRun.skipped, 1);
      expect(secondRun.mediaRestored, 0);
      expect((await dbHelper.getMemories()).length, 1);
    });

    test('imports JSON array with List tags and Map ai_analysis', () async {
      final rawJson = json.encode([
        {
          'id': 'json-mem-1',
          'type': 'text',
          'title': 'Quick idea',
          'content': 'Build vault import.',
          'tags': ['idea', 'app'],
          'created_at': '2026-12-17T10:00:00.000Z',
          'ai_analysis': {
            'description': 'Feature note',
            'extracted_text': '',
            'extracted_urls': <String>[],
            'tags': ['feature'],
          },
        },
        {
          'id': '',
          'type': 'text',
          'title': 'Invalid missing ID',
          'created_at': '2026-12-17T10:00:00.000Z',
        },
      ]);

      final result = await dbHelper.importVaultFromJson(rawJson);
      expect(result.imported, 1);
      expect(result.skipped, 0);
      expect(result.failed, 1);

      final memories = await dbHelper.getMemories();
      expect(memories.length, 1);
      expect(memories.first.tags, ['idea', 'app']);
      expect(memories.first.aiAnalysis?.description, 'Feature note');
    });

    test('rejects invalid ZIP and invalid JSON with FormatException', () async {
      final badArchive = Archive()
        ..addFile(ArchiveFile('notes.txt', 5, utf8.encode('hello')));
      final badZipBytes = ZipEncoder().encode(badArchive);

      expect(
        () => dbHelper.importVaultFromZipBytes(badZipBytes),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => dbHelper.importVaultFromJson('not valid json'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => dbHelper.importVaultFromJson('{"wrong_key": []}'),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
