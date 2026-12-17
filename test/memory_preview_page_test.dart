import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memorybox/models/memory.dart';
import 'package:memorybox/screens/memory_preview_page.dart';
import 'package:memorybox/utils/memory_text_utils.dart';

void main() {
  testWidgets('MemoryPreviewPage renders details, metadata, and actions',
      (tester) async {
    final memory = Memory(
      id: 'preview-1',
      type: MemoryType.text,
      title: 'Mumbai Cafe Notes',
      content: 'Great pour-over coffee near Carter Road.',
      tags: const ['coffee', 'travel'],
      createdAt: DateTime(2026, 12, 15, 9, 15),
      isPinned: true,
      locationName: 'Bandra, Mumbai',
      weatherSummary: '28°C Clear',
      reminderAt: DateTime(2026, 12, 16, 10, 0),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: MemoryPreviewPage(memory: memory),
      ),
    );
    await tester.pump();

    expect(find.text('Mumbai Cafe Notes'), findsOneWidget);
    expect(find.text('Great pour-over coffee near Carter Road.'), findsOneWidget);
    expect(find.text('Pinned'), findsOneWidget);
    expect(find.text('Bandra, Mumbai · 28°C Clear'), findsOneWidget);
    expect(find.text('#coffee'), findsOneWidget);
    expect(find.byTooltip('Edit memory'), findsOneWidget);
    expect(find.text('Read'), findsOneWidget);
  });

  testWidgets('splits legacy --- screenshot content cleanly with no duplicates',
      (tester) async {
    const desc = 'A bedtime technique post.';
    const ocr = 'Hold for 30 seconds before sleeping.';
    final memory = Memory(
      id: 'preview-dedup',
      type: MemoryType.screenshot,
      title: 'Sleep Hack',
      content: '$desc\n\n---\n\n$ocr',
      tags: const ['sleep'],
      createdAt: DateTime(2026, 12, 15, 16, 23),
      aiAnalysis: AIAnalysis(
        title: 'Sleep Hack',
        description: desc,
        extractedText: ocr,
        extractedUrls: const [],
        tags: const ['sleep'],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: MemoryPreviewPage(memory: memory),
      ),
    );
    await tester.pump();

    // No raw "---" or duplicate Note card; clean separate AI summary & Text in image.
    expect(find.textContaining('---'), findsNothing);
    expect(find.text('Note'), findsNothing);
    expect(find.text('AI summary'), findsOneWidget);
    expect(find.text('Text in image'), findsOneWidget);
    expect(find.text(desc), findsOneWidget);
    expect(find.text(ocr), findsOneWidget);
  });

  testWidgets('long note offers Read more and full-screen Reader view',
      (tester) async {
    final longText = List.generate(
      12,
      (i) => 'Line ${i + 1}: Reflections on slowing down and taking one calm step.',
    ).join('\n');
    final memory = Memory(
      id: 'preview-long',
      type: MemoryType.text,
      title: 'Long Reflection',
      content: longText,
      tags: const [],
      createdAt: DateTime(2026, 12, 15, 12, 0),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: MemoryPreviewPage(memory: memory),
      ),
    );
    await tester.pump();

    expect(find.text('Read more'), findsOneWidget);
    expect(find.text('Read'), findsOneWidget);

    await tester.tap(find.text('Read'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Copy text'), findsOneWidget);
    expect(find.textContaining('Line 12:'), findsOneWidget);
  });

  test('buildQuotedTextSpan bolds straight and curly double quotes only', () {
    const baseStyle = TextStyle(fontSize: 14, fontWeight: FontWeight.w400);
    const sample =
        'Man to man quote that\'s stuck... " You can\'t see your reflection in boiling water " love this \u201CEvery man has 2 life\'s\u201D "" "   " and "unclosed';

    final span = MemoryTextUtils.buildQuotedTextSpan(
      sample,
      baseStyle: baseStyle,
    );

    final children = (span.children ?? const <InlineSpan>[])
        .whereType<TextSpan>()
        .toList();
    expect(span.toPlainText(), sample);

    final boldTexts = children
        .where((s) => s.style?.fontWeight == FontWeight.w700)
        .map((s) => s.text)
        .toList();
    expect(boldTexts, [
      '" You can\'t see your reflection in boiling water "',
      '\u201CEvery man has 2 life\'s\u201D',
    ]);

    final unbolded = children
        .where((s) => s.style?.fontWeight != FontWeight.w700)
        .map((s) => s.text)
        .join();
    expect(unbolded, contains("that's"));
    expect(unbolded, contains('""'));
    expect(unbolded, contains('"   "'));
    expect(unbolded, contains('"unclosed'));
  });

  testWidgets('MemoryPreviewPage bolds quoted OCR text and Reader view',
      (tester) async {
    const ocr = 'Intro "Stay calm" and \u201CKeep going\u201D outro';
    final memory = Memory(
      id: 'preview-quotes',
      type: MemoryType.photo,
      title: 'Life Quotes',
      content: 'My note with "bold insight".',
      tags: const ['quotes'],
      createdAt: DateTime(2026, 12, 15, 21, 56),
      aiAnalysis: AIAnalysis(
        title: 'Life Quotes',
        description: 'Collected quotes.',
        extractedText: ocr,
        extractedUrls: const [],
        tags: const ['quotes'],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: MemoryPreviewPage(memory: memory),
      ),
    );
    await tester.pump();

    final selectableTexts = tester
        .widgetList<SelectableText>(find.byType(SelectableText))
        .where((w) => w.textSpan != null)
        .toList();

    final ocrWidget = selectableTexts.firstWhere(
      (w) => w.textSpan!.toPlainText() == ocr,
    );
    final ocrBold = ocrWidget.textSpan!.children!
        .whereType<TextSpan>()
        .where((s) => s.style?.fontWeight == FontWeight.w700)
        .map((s) => s.text)
        .toList();
    expect(ocrBold, ['"Stay calm"', '\u201CKeep going\u201D']);

    // Tap the Note section's Read button and verify bold quote renders there too.
    await tester.tap(find.text('Read').first);
    await tester.pumpAndSettle();

    final readerWidget = tester
        .widgetList<SelectableText>(find.byType(SelectableText))
        .firstWhere(
          (w) =>
              w.textSpan?.toPlainText() == 'My note with "bold insight".',
        );
    final readerBold = readerWidget.textSpan!.children!
        .whereType<TextSpan>()
        .where((s) => s.style?.fontWeight == FontWeight.w700)
        .map((s) => s.text)
        .toList();
    expect(readerBold, ['"bold insight"']);
  });

  test('normalizeExternalUri handles bare domains, punctuation, and safety', () {
    expect(
      MemoryTextUtils.normalizeExternalUri('https://example.com/path?a=1')
          .toString(),
      'https://example.com/path?a=1',
    );
    expect(
      MemoryTextUtils.normalizeExternalUri('www.instagram.com/p/abc')
          .toString(),
      'https://www.instagram.com/p/abc',
    );
    expect(
      MemoryTextUtils.normalizeExternalUri('github.com/flutter/flutter')
          .toString(),
      'https://github.com/flutter/flutter',
    );
    expect(
      MemoryTextUtils.normalizeExternalUri('example.com:8080/api').toString(),
      'https://example.com:8080/api',
    );
    expect(
      MemoryTextUtils.normalizeExternalUri('<https://example.com.>,')
          .toString(),
      'https://example.com',
    );
    expect(
      MemoryTextUtils.normalizeExternalUri(
        'https://en.wikipedia.org/wiki/Dart_(programming_language)',
      ).toString(),
      'https://en.wikipedia.org/wiki/Dart_(programming_language)',
    );
    expect(
      MemoryTextUtils.normalizeExternalUri('mailto:hi@example.com').toString(),
      'mailto:hi@example.com',
    );
    expect(
      MemoryTextUtils.normalizeExternalUri('tel:+911234567890').toString(),
      'tel:+911234567890',
    );
    expect(MemoryTextUtils.normalizeExternalUri('javascript:alert(1)'), isNull);
    expect(MemoryTextUtils.normalizeExternalUri('file:///etc/passwd'), isNull);
    expect(MemoryTextUtils.normalizeExternalUri('https://'), isNull);
    expect(MemoryTextUtils.normalizeExternalUri('not a url'), isNull);
    expect(MemoryTextUtils.normalizeExternalUri('123.45'), isNull);
    expect(MemoryTextUtils.normalizeExternalUri('   '), isNull);
  });
}
