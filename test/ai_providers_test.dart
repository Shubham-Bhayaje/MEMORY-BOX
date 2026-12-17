import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:memorybox/database/db_helper.dart';
import 'package:memorybox/utils/input_validator.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('AI Provider Validation', () {
    test('validates API keys for new and alias providers', () {
      expect(
        InputValidator.validateApiKey('AQ.FakeTestKey_12345-abcde67890', 'gemini'),
        isNull,
      );
      expect(
        InputValidator.validateApiKey('AIzaFakeTestKey_12345-abcde', 'gemini'),
        isNull,
      );
      expect(
        InputValidator.validateApiKey('AQ.bad key with spaces', 'gemini'),
        isNotNull,
      );
      expect(InputValidator.validateApiKey('gsk_1234567890abcdef', 'groq'), isNull);
      expect(InputValidator.validateApiKey('bad_key', 'groq'), isNotNull);

      expect(
        InputValidator.validateApiKey('sk-or-v1-1234567890abcdef', 'openrouter'),
        isNull,
      );
      expect(InputValidator.validateApiKey('sk-wrong', 'openrouter'), isNotNull);

      expect(InputValidator.validateApiKey('xai-1234567890abcdef', 'grok'), isNull);
      expect(InputValidator.validateApiKey('xai-1234567890abcdef', 'xai'), isNull);
      expect(InputValidator.validateApiKey('wrong-key', 'grok'), isNotNull);

      expect(InputValidator.validateApiKey('sk-1234567890abcdef', 'deepseek'), isNull);
      expect(InputValidator.validateApiKey('wrong-key', 'deepseek'), isNotNull);

      expect(
        InputValidator.validateApiKey('sk-ant-1234567890abcdef', 'anthropic'),
        isNull,
      );
    });

    test('validates all requested free and paid model identifiers', () {
      final models = [
        'gemini-3.5-flash-lite',
        'gemini-3.5-flash',
        'gemini-3-flash-preview',
        'gemini-3.1-flash-lite-preview',
        'openai/gpt-oss-120b',
        'openai/gpt-oss-20b',
        'qwen/qwen3.8-27b',
        'openrouter/free',
        'meta-llama/llama-3.3-70b-instruct:free',
        'qwen2.5:14b',
        'qwen2.5:7b',
        'grok-3',
        'grok-3-mini',
        'gpt-4.1',
        'gpt-4.1-mini',
        'deepseek-chat',
        'claude-sonnet-4-20250514',
        'claude-haiku-4-5-20251001',
      ];

      for (final model in models) {
        expect(
          InputValidator.validateModelName(model),
          isNull,
          reason: 'Expected model "$model" to be valid',
        );
      }
    });
  });

  group('DBHelper Provider Seeding (v8)', () {
    late DBHelper dbHelper;

    setUp(() {
      DBHelper.databaseName = inMemoryDatabasePath;
      dbHelper = DBHelper();
    });

    tearDown(() async {
      await dbHelper.close();
    });

    test('seeds all new providers with expected default endpoints and models',
        () async {
      final expected = {
        'gemini': ('https://generativelanguage.googleapis.com', 'gemini-3.5-flash-lite'),
        'groq': ('https://api.groq.com/openai/v1', 'openai/gpt-oss-120b'),
        'openrouter': ('https://openrouter.ai/api/v1', 'openrouter/free'),
        'local': ('http://localhost:11434', 'qwen2.5:14b'),
        'grok': ('https://api.x.ai/v1', 'grok-3'),
        'openai': ('https://api.openai.com/v1', 'gpt-4.1-mini'),
        'deepseek': ('https://api.deepseek.com/v1', 'deepseek-chat'),
        'claude': ('https://api.anthropic.com/v1', 'claude-sonnet-4-20250514'),
      };

      for (final entry in expected.entries) {
        final cfg = await dbHelper.getProviderConfig(entry.key);
        expect(cfg, isNotNull, reason: 'Missing provider config for ${entry.key}');
        expect(cfg!['api_endpoint'], entry.value.$1);
        expect(cfg['model_name'], entry.value.$2);
      }
    });
  });
}
