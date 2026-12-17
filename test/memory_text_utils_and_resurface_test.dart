import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:memorybox/database/db_helper.dart';
import 'package:memorybox/models/memory.dart';
import 'package:memorybox/screens/settings_screen.dart';
import 'package:memorybox/services/llm_service.dart';
import 'package:memorybox/utils/memory_text_utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('MemoryTextUtils', () {
    test('strips "An image shows" boilerplate and keeps short subject title', () {
      expect(
        MemoryTextUtils.cleanSubjectTitle(
          'An image shows a person writing a quote on anger and clarity in a notebook',
        ),
        'Person writing a quote on anger',
      );
      expect(
        MemoryTextUtils.cleanSubjectTitle('A screenshot of a pricing page'),
        'Pricing page',
      );
    });

    test('prefers user note over AI text', () {
      expect(
        MemoryTextUtils.cleanSubjectTitle(
          'An image shows a game store listing',
          userNote: 'dungeonborn game alternative',
        ),
        'dungeonborn game alternative',
      );
    });

    test('removes duplicate description matching title', () {
      expect(
        MemoryTextUtils.cleanDescription(
          'Quote on anger and clarity',
          title: 'Quote on anger and clarity',
        ),
        '',
      );
      expect(
        MemoryTextUtils.cleanDescription(
          'A short reminder about breathing before reacting.',
          title: 'Quote on anger and clarity',
        ),
        'A short reminder about breathing before reacting.',
      );
    });

    test('detects screenshots from paths', () {
      expect(
        MemoryTextUtils.looksLikeScreenshot(
          '/storage/emulated/0/Pictures/Screenshots/Screenshot_20261214.png',
        ),
        isTrue,
      );
      expect(
        MemoryTextUtils.looksLikeScreenshot('/storage/emulated/0/DCIM/Camera/IMG_001.jpg'),
        isFalse,
      );
    });
  });

  group('Model capability labels', () {
    test('labels text vs text+image vs auto models accurately', () {
      expect(modelCapabilityLabel('gemini-3.5-flash-lite'), 'Text + Image');
      expect(modelCapabilityLabel('openai/gpt-oss-120b'), 'Text');
      expect(modelCapabilityLabel('qwen2.5:14b'), 'Text');
      expect(modelCapabilityLabel('llava'), 'Image');
      expect(modelCapabilityLabel('deepseek-chat'), 'Text');
      expect(modelCapabilityLabel('grok-3'), 'Text + Image');
      expect(modelCapabilityLabel('openrouter/free'), 'Auto');
    });
  });

  group('Don\'t resurface persistence and filtering', () {
    late DBHelper dbHelper;

    setUp(() {
      DBHelper.databaseName = inMemoryDatabasePath;
      dbHelper = DBHelper();
    });

    tearDown(() async {
      await dbHelper.close();
    });

    test('excludes dontResurface memories from getOnThisDayMemories', () async {
      final oldDate = DateTime.now().subtract(const Duration(days: 10));
      final shown = Memory(
        id: 'resurface-yes',
        type: MemoryType.text,
        title: 'Visible memory',
        content: 'Can appear in From your past',
        tags: const ['test'],
        createdAt: oldDate,
      );
      final hidden = Memory(
        id: 'resurface-no',
        type: MemoryType.text,
        title: 'Private memory',
        content: 'Should not resurface',
        tags: const ['private'],
        createdAt: oldDate,
        dontResurface: true,
      );

      await dbHelper.insertMemory(shown);
      await dbHelper.insertMemory(hidden);

      var resurfaced = await dbHelper.getOnThisDayMemories();
      expect(resurfaced.map((m) => m.id), contains('resurface-yes'));
      expect(resurfaced.map((m) => m.id), isNot(contains('resurface-no')));

      await dbHelper.toggleDontResurface('resurface-yes', true);
      resurfaced = await dbHelper.getOnThisDayMemories();
      expect(resurfaced, isEmpty);

      await dbHelper.toggleDontResurface('resurface-no', false);
      resurfaced = await dbHelper.getOnThisDayMemories();
      expect(resurfaced.map((m) => m.id), ['resurface-no']);
    });

    test('AIAnalysis preserves title field across serialization', () {
      final a = AIAnalysis(
        title: 'Anger Quote',
        description: 'Reminder to pause before reacting.',
        extractedText: 'Hold back anger.',
        extractedUrls: const [],
        tags: const ['quote'],
      );
      final restored = AIAnalysis.fromJson(a.toJson());
      expect(restored.title, 'Anger Quote');
      expect(restored.description, 'Reminder to pause before reacting.');
    });

    test('detects fallback error analyses and redacts API keys', () {
      final llm = LLMService();
      final fallback = AIAnalysis(
        description:
            'Image saved. AI vision analysis encountered an error or needs API keys configured.\n'
            'Details: Gemini Error (400): bad request at https://example.com?key=SECRET123&foo=1',
        extractedText: '',
        extractedUrls: const [],
        tags: const ['imported', 'image'],
      );
      expect(llm.isFallbackAnalysis(fallback), isTrue);
      expect(
        llm.extractFallbackError(fallback),
        'Gemini Error (400): bad request at https://example.com?key=REDACTED&foo=1',
      );
      expect(
        llm.isFallbackAnalysis(
          AIAnalysis(
            title: 'Receipt',
            description: 'Total \$12.50',
            extractedText: '',
            extractedUrls: const [],
            tags: const [],
          ),
        ),
        isFalse,
      );

      final jsonError = AIAnalysis(
        description:
            'Image saved. AI vision analysis encountered an error or needs API keys configured.\n'
            'Details: Exception: Gemini Error (503) on gemini-3.5-flash-lite: '
            '{"error":{"code":503,"message":"High demand. Try later.","status":"UNAVAILABLE"}}',
        extractedText: '',
        extractedUrls: const [],
        tags: const ['imported', 'image'],
      );
      expect(
        llm.extractFallbackError(jsonError),
        'Gemini Error (503) on gemini-3.5-flash-lite: High demand. Try later.',
      );
    });
  });
}
