import 'package:flutter_test/flutter_test.dart';
import 'package:memorybox/services/app_help_service.dart';

void main() {
  group('AppHelpService built-in zero-API answers', () {
    test('handles exact typo query for turning off floating bubble', () {
      final answer = AppHelpService.matchQuery('how to tun of floting bubbel');
      expect(answer, isNotNull);
      expect(answer, contains('Hide bubble'));
      expect(answer, contains('Capture & Screenshots'));
      expect(answer, contains('No AI API used'));
    });

    test('answers core system and settings questions', () {
      expect(
        AppHelpService.matchQuery('How do I turn on universal screenshot capture?'),
        contains('Photos Access'),
      );
      expect(
        AppHelpService.matchQuery('Which free AI models work without paying?'),
        contains('Google Gemini'),
      );
      expect(
        AppHelpService.matchQuery('how to setup biometric lock'),
        contains('Biometric App Lock'),
      );
      expect(
        AppHelpService.matchQuery('what data is sent for privacy?'),
        contains('Open-Meteo'),
      );
      expect(
        AppHelpService.matchQuery('how to export backup zip'),
        contains('Full Backup (ZIP with Media)'),
      );
      expect(
        AppHelpService.matchQuery('how to delete all data'),
        contains('Delete All Data'),
      );
      expect(
        AppHelpService.matchQuery('how to turn off on this day notification'),
        contains('On This Day Reminders'),
      );
      expect(
        AppHelpService.matchQuery('where is the map view?'),
        contains('Map'),
      );
      expect(
        AppHelpService.matchQuery('where is the 3d knowledge graph?'),
        contains('Collections'),
      );
      expect(
        AppHelpService.matchQuery('how to set up telegram bot'),
        contains('Telegram Bot Capture'),
      );
      expect(
        AppHelpService.matchQuery('how to configure supabase cloud sync'),
        contains('Copy Table SQL Schema'),
      );
      expect(
        AppHelpService.matchQuery('how to add quick settings tile or widget'),
        contains('Quick Settings tile'),
      );
      expect(
        AppHelpService.matchQuery('help'),
        contains('Built-in Memory Box Help'),
      );
    });

    test('does not hijack genuine personal memory searches', () {
      expect(
        AppHelpService.matchQuery('what did I save about floating bubble ideas?'),
        isNull,
      );
      expect(
        AppHelpService.matchQuery('tell me about my Gemini screenshot'),
        isNull,
      );
      expect(
        AppHelpService.matchQuery('find my note about privacy settings'),
        isNull,
      );
      expect(AppHelpService.matchQuery('tell me about God'), isNull);
      expect(AppHelpService.matchQuery('Gemini'), isNull);
      expect(AppHelpService.matchQuery('clash of clans id'), isNull);
    });

    test('stripForSpeech removes built-in footer and markdown symbols', () {
      final raw = AppHelpService.matchQuery('hide bubble')!;
      final spoken = AppHelpService.stripForSpeech(raw);
      expect(spoken, isNot(contains('No AI API used')));
      expect(spoken, isNot(contains('*')));
      expect(spoken, isNot(contains('→')));
      expect(spoken, contains('Hide bubble'));
    });
  });
}
