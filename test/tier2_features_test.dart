import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memorybox/database/db_helper.dart';
import 'package:memorybox/models/memory.dart';
import 'package:memorybox/screens/screenshot_review_sheet.dart';
import 'package:memorybox/services/llm_service.dart';
import 'package:memorybox/services/location_context_service.dart';
import 'package:memorybox/utils/memory_links.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('Tier 2 DB & model persistence (v10)', () {
    test('round-trips location, weather, reminder, and structured voice fields',
        () async {
      final dbHelper = DBHelper();
      await dbHelper.close();
      DBHelper.databaseName = inMemoryDatabasePath;

      final reminder = DateTime(2026, 12, 20, 9, 30);
      final memory = Memory(
        id: 'tier2-voice-1',
        type: MemoryType.voice,
        title: 'Mumbai Trip Plan',
        content: 'Book train tickets and call hotel before Friday.',
        tags: ['travel', 'mumbai'],
        createdAt: DateTime(2026, 12, 14, 10, 0),
        latitude: 19.0760,
        longitude: 72.8777,
        locationName: 'Bandra, Mumbai',
        weatherSummary: '29°C Clear',
        reminderAt: reminder,
        aiAnalysis: AIAnalysis(
          title: 'Mumbai Trip Plan',
          description: 'Planning transport and hotel booking.',
          extractedText: 'Book train tickets and call hotel before Friday.',
          extractedUrls: const [],
          tags: const ['travel', 'mumbai'],
          summary: 'Need to book Mumbai train and confirm hotel.',
          keyPoints: const ['Train tickets needed', 'Hotel confirmation pending'],
          actionItems: const ['Call hotel before Friday'],
        ),
      );

      await dbHelper.insertMemory(memory);

      final loaded = await dbHelper.getMemoryById('tier2-voice-1');
      expect(loaded, isNotNull);
      expect(loaded!.latitude, closeTo(19.0760, 0.0001));
      expect(loaded.longitude, closeTo(72.8777, 0.0001));
      expect(loaded.locationName, 'Bandra, Mumbai');
      expect(loaded.weatherSummary, '29°C Clear');
      expect(loaded.reminderAt, reminder);
      expect(loaded.aiAnalysis!.hasStructuredVoice, isTrue);
      expect(loaded.aiAnalysis!.keyPoints, hasLength(2));
      expect(loaded.aiAnalysis!.actionItems, ['Call hotel before Friday']);

      // Search by location name works
      final byPlace = await dbHelper.getMemories(search: 'Bandra');
      expect(byPlace.map((m) => m.id), contains('tier2-voice-1'));

      // Clear reminder works
      await dbHelper.updateReminder('tier2-voice-1', null);
      final cleared = await dbHelper.getMemoryById('tier2-voice-1');
      expect(cleared!.reminderAt, isNull);

      // Obsidian YAML includes Tier 2 metadata
      final md = DBHelper.formatMemoryAsObsidianMarkdown(loaded);
      expect(md, contains('location: "Bandra, Mumbai"'));
      expect(md, contains('weather: "29°C Clear"'));
      expect(md, contains('reminder_at:'));

      await dbHelper.close();
    });
  });

  group('MemoryLinks auto-linking', () {
    test('ranks related memories by tags, keywords, location, and URL host', () {
      final base = DateTime(2026, 12, 10);
      final target = Memory(
        id: 'm1',
        type: MemoryType.text,
        title: 'Coffee shop meetup',
        content: 'Discuss Flutter architecture with Rohan',
        tags: ['flutter', 'work'],
        locationName: 'Mumbai',
        createdAt: base,
        aiAnalysis: AIAnalysis(
          description: 'Architecture notes',
          extractedText: '',
          extractedUrls: ['https://flutter.dev/docs'],
          tags: ['flutter'],
        ),
      );

      final strongMatch = Memory(
        id: 'm2',
        type: MemoryType.text,
        title: 'Flutter state notes',
        content: 'Follow up on architecture diagrams',
        tags: ['flutter', 'design'],
        locationName: 'Mumbai',
        createdAt: base.add(const Duration(days: 1)),
        aiAnalysis: AIAnalysis(
          description: '',
          extractedText: '',
          extractedUrls: ['https://www.flutter.dev/learn'],
          tags: ['flutter'],
        ),
      );

      final tagMatch = Memory(
        id: 'm3',
        type: MemoryType.text,
        title: 'Sprint checklist',
        content: 'Finish code review tasks',
        tags: ['work'],
        createdAt: base.add(const Duration(days: 2)),
      );

      final unrelated = Memory(
        id: 'm4',
        type: MemoryType.text,
        title: 'Grocery list',
        content: 'Milk eggs bananas apples',
        tags: ['kitchen'],
        locationName: 'Delhi',
        createdAt: base,
      );

      final related = MemoryLinks.findRelatedMemories(
        target,
        [target, unrelated, tagMatch, strongMatch],
        limit: 3,
      );

      expect(related.map((m) => m.id).toList(), ['m2', 'm3']);
    });
  });

  group('LocationContextService weather mapping', () {
    test('maps WMO weather codes to concise labels', () {
      expect(LocationContextService.wmoWeatherLabel(0), 'Clear');
      expect(LocationContextService.wmoWeatherLabel(2), 'Partly cloudy');
      expect(LocationContextService.wmoWeatherLabel(61), 'Rain');
      expect(LocationContextService.wmoWeatherLabel(95), 'Storm');
      expect(LocationContextService.wmoWeatherLabel(null), isNull);
    });
  });

  group('Recall date/time and location context', () {
    test('includes current clock, relative day labels, time, and location coords',
        () {
      final now = DateTime(2026, 12, 15, 0, 10);
      final todayMem = Memory(
        id: 't1',
        type: MemoryType.screenshot,
        title: 'Coffee Receipt',
        content: 'Paid 250',
        tags: const ['receipt'],
        createdAt: DateTime(2026, 12, 15, 0, 4),
        latitude: 19.0760,
        longitude: 72.8777,
        locationName: 'Bandra, Mumbai',
        weatherSummary: '26°C Clear',
        reminderAt: DateTime(2026, 12, 15, 9, 0),
      );
      final yesterdayCoordsOnly = Memory(
        id: 't2',
        type: MemoryType.text,
        title: 'Quick Note',
        content: 'Remember keys',
        tags: const [],
        createdAt: DateTime(2026, 12, 14, 23, 32),
        latitude: 18.5204,
        longitude: 73.8567,
      );

      final prompt = LLMService.buildRecallContextPrompt(
        'what memories did I save today in Mumbai?',
        [todayMem, yesterdayCoordsOnly],
        now: now,
      );

      expect(prompt, contains('CURRENT LOCAL DATE & TIME:'));
      expect(prompt, contains('Today is: Dec 15, 2026'));
      expect(prompt, contains('Yesterday was: Dec 14, 2026'));
      expect(prompt, contains('12:04 AM (TODAY)'));
      expect(prompt, contains('11:32 PM (YESTERDAY)'));
      expect(prompt, contains('Location: Bandra, Mumbai (19.0760, 72.8777)'));
      expect(prompt, contains('Location coordinates: 18.5204, 73.8567'));
      expect(prompt, contains('Weather: 26°C Clear'));
      expect(prompt, contains('9:00 AM (TODAY)'));
    });
  });

  group('ScreenshotReviewSheet context chips', () {
    testWidgets('shows Add location and Add reminder chips', (tester) async {
      final fakeShot = File('${Directory.systemTemp.path}/nonexistent_scr_chips.png');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ScreenshotReviewSheet(
              screenshotFile: fakeShot,
              onMemoryAdded: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Add location'), findsOneWidget);
      expect(find.text('Add reminder'), findsOneWidget);
    });
  });
}
