import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memorybox/database/db_helper.dart';
import 'package:memorybox/models/memory.dart';
import 'package:memorybox/services/on_this_day_notification_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('Obsidian YAML frontmatter export', () {
    test('formats metadata, YAML escaping, relative media links, and AI analysis',
        () {
      final memory = Memory(
        id: 'abc-12345-def',
        type: MemoryType.photo,
        title: 'Trip: "Mumbai" \\ Notes',
        content: 'Visited Marine Drive at sunset.',
        tags: ['travel', 'sunset "2026"'],
        createdAt: DateTime(2026, 5, 14, 18, 30),
        isPinned: true,
        dontResurface: true,
        aiAnalysis: AIAnalysis(
          title: 'Marine Drive sunset',
          description: 'Evening sea view.',
          extractedText: 'Marine Drive',
          extractedUrls: ['https://example.com/mumbai'],
          tags: ['travel'],
        ),
      );

      final md = DBHelper.formatMemoryAsObsidianMarkdown(
        memory,
        relativeMediaPaths: ['media/sunset.jpg', 'media/voice.m4a'],
      );

      expect(md, startsWith('---\n'));
      expect(md, contains('id: "abc-12345-def"'));
      expect(md, contains('title: "Trip: \\"Mumbai\\" \\\\ Notes"'));
      expect(md, contains('type: photo'));
      expect(md, contains('pinned: true'));
      expect(md, contains('dont_resurface: true'));
      expect(md, contains('  - "travel"'));
      expect(md, contains('  - "sunset \\"2026\\""'));
      expect(md, contains('  - "media/sunset.jpg"'));
      expect(md, contains('  - "https://example.com/mumbai"'));
      expect(md, contains('![sunset.jpg](../media/sunset.jpg)'));
      expect(md, contains('[voice.m4a](../media/voice.m4a)'));
      expect(md, contains('Visited Marine Drive at sunset.'));
      expect(md, contains('## AI Analysis'));
      expect(md, contains('Evening sea view.'));
    });

    test('buildMemoryExportFileName sanitizes characters and keeps date prefix',
        () {
      final memory = Memory(
        id: '9f8e7d6c-5b4a-3210',
        type: MemoryType.text,
        title: 'Hello: World / Test?!',
        content: 'Body',
        tags: const [],
        createdAt: DateTime(2026, 12, 14),
      );

      final fileName = DBHelper.buildMemoryExportFileName(memory);
      expect(fileName, '2026-12-14_hello-world-test_9f8e7d6c.md');
    });

    test('exportVaultAsZip includes per-memory YAML notes alongside media and dumps',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('memorybox_zip_');
      addTearDown(() async {
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });

      final dbHelper = DBHelper();
      await dbHelper.close();
      DBHelper.databaseName = inMemoryDatabasePath;

      final imageFile = File(p.join(tempDir.path, 'sample_shot.png'));
      await imageFile.writeAsBytes([137, 80, 78, 71, 13, 10, 26, 10]);

      final memory = Memory(
        id: 'zip-mem-11223344',
        type: MemoryType.screenshot,
        title: 'Receipt from Cafe',
        content: 'Paid 250 INR',
        mediaPath: imageFile.path,
        tags: ['receipt', 'cafe'],
        createdAt: DateTime(2026, 11, 20, 10, 15),
        isPinned: true,
      );
      await dbHelper.insertMemory(memory);

      final zipFile = await dbHelper.exportVaultAsZip(targetDirectory: tempDir);
      final archive = ZipDecoder().decodeBytes(await zipFile.readAsBytes());
      final fileNames = archive.files.map((f) => f.name).toSet();

      expect(fileNames, contains('memories.md'));
      expect(fileNames, contains('memories.json'));
      expect(fileNames, contains('media/sample_shot.png'));

      final expectedNote =
          'memories/${DBHelper.buildMemoryExportFileName(memory)}';
      expect(fileNames, contains(expectedNote));

      final noteEntry = archive.findFile(expectedNote)!;
      final noteText = utf8.decode(noteEntry.content as List<int>);
      expect(noteText, startsWith('---\n'));
      expect(noteText, contains('title: "Receipt from Cafe"'));
      expect(noteText, contains('![sample_shot.png](../media/sample_shot.png)'));
      expect(noteText, contains('Paid 250 INR'));

      await dbHelper.close();
    });
  });

  group('OnThisDayNotificationConfig', () {
    test('formats AM/PM times and clamps invalid values', () {
      const morning = OnThisDayNotificationConfig(
        enabled: true,
        hour: 9,
        minute: 5,
      );
      expect(morning.formattedTime(), '9:05 AM');

      final midnight = OnThisDayNotificationConfig.fromMap({
        'enabled': true,
        'hour': 0,
        'minute': 0,
      });
      expect(midnight.formattedTime(), '12:00 AM');

      final evening = OnThisDayNotificationConfig.fromMap({
        'enabled': true,
        'hour': 19,
        'minute': 30,
      });
      expect(evening.formattedTime(), '7:30 PM');

      final clamped = OnThisDayNotificationConfig.fromMap({
        'enabled': false,
        'hour': 99,
        'minute': -5,
      });
      expect(clamped.hour, 23);
      expect(clamped.minute, 0);
    });
  });
}
