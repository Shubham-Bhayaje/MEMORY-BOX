import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:memorybox/database/db_helper.dart';
import 'package:memorybox/models/memory.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('Shared Recall chat persistence', () {
    late DBHelper dbHelper;

    setUp(() {
      DBHelper.databaseName = inMemoryDatabasePath;
      dbHelper = DBHelper();
    });

    tearDown(() async {
      await dbHelper.close();
    });

    test('saves, preserves draft, caps at 60, and clears cleanly', () async {
      final initial = await dbHelper.getRecallChatState();
      expect(initial.messages, isEmpty);
      expect(initial.draft, isEmpty);

      await dbHelper.saveRecallMessages(
        [
          {
            'text': 'What did I save today?',
            'isUser': true,
            'timestamp': 1700000001000,
            'sourceIds': <String>[],
            'isError': false,
          },
          {
            'text': 'You saved a note about groceries.',
            'isUser': false,
            'timestamp': 1700000002000,
            'sourceIds': ['mem-1'],
            'isError': false,
          },
        ],
        draft: 'follow up',
      );

      // Saving messages without draft preserves existing draft.
      await dbHelper.saveRecallMessages([
        {
          'text': 'First',
          'isUser': true,
          'timestamp': 1700000001000,
          'sourceIds': <String>[],
          'isError': false,
        },
        {
          'text': 'Second',
          'isUser': false,
          'timestamp': 1700000002000,
          'sourceIds': ['mem-1'],
          'isError': false,
        },
      ]);
      var state = await dbHelper.getRecallChatState();
      expect(state.messages.length, 2);
      expect(state.draft, 'follow up');

      // Saving draft alone never wipes messages.
      await dbHelper.saveRecallDraft('updated draft');
      state = await dbHelper.getRecallChatState();
      expect(state.messages.length, 2);
      expect(state.messages.last['text'], 'Second');
      expect(state.draft, 'updated draft');

      // Caps stored history at 60 messages.
      final many = List.generate(
        75,
        (i) => {
          'text': 'msg-$i',
          'isUser': i.isEven,
          'timestamp': 1700000000000 + i,
          'sourceIds': <String>[],
          'isError': false,
        },
      );
      await dbHelper.saveRecallMessages(many, draft: '');
      state = await dbHelper.getRecallChatState();
      expect(state.messages.length, 60);
      expect(state.messages.first['text'], 'msg-15');
      expect(state.messages.last['text'], 'msg-74');
      expect(state.draft, isEmpty);

      await dbHelper.clearRecallMessages();
      state = await dbHelper.getRecallChatState();
      expect(state.messages, isEmpty);
      expect(state.draft, isEmpty);
    });

    test('purgeAllMemories also clears shared Recall chat state', () async {
      await dbHelper.insertMemory(
        Memory(
          id: 'm1',
          type: MemoryType.text,
          title: 'Secret code',
          content: '1234',
          tags: const ['test'],
          createdAt: DateTime.now(),
        ),
      );
      await dbHelper.saveRecallMessages([
        {
          'text': 'What is my secret code?',
          'isUser': true,
          'timestamp': 1700000001000,
          'sourceIds': <String>[],
          'isError': false,
        },
      ], draft: 'more');

      await dbHelper.purgeAllMemories();
      final state = await dbHelper.getRecallChatState();
      expect(state.messages, isEmpty);
      expect(state.draft, isEmpty);
    });

    test('round-trips sourceIds, isError, and draft between two DBHelper calls',
        () async {
      final shared = [
        {
          'text': 'How do I turn off floating bubble?',
          'isUser': true,
          'timestamp': 1700000010000,
          'sourceIds': <String>[],
          'isError': false,
        },
        {
          'text': 'Go to Settings > Capture & Screenshots.',
          'isUser': false,
          'timestamp': 1700000011000,
          'sourceIds': ['mem-42'],
          'isError': false,
        },
        {
          'text': 'Temporary network error',
          'isUser': false,
          'timestamp': 1700000012000,
          'sourceIds': <String>[],
          'isError': true,
        },
      ];

      await dbHelper.saveRecallMessages(shared, draft: 'next question');

      final loaded = await DBHelper().getRecallChatState();
      expect(loaded.draft, 'next question');
      expect(loaded.messages.length, 3);
      expect(loaded.messages[0]['text'], 'How do I turn off floating bubble?');
      expect(loaded.messages[1]['sourceIds'], ['mem-42']);
      expect(loaded.messages[2]['isError'], isTrue);

      final messagesOnly = await DBHelper().getRecallMessages();
      expect(messagesOnly.length, 3);
      expect(messagesOnly[1]['text'], 'Go to Settings > Capture & Screenshots.');
    });
  });
}
