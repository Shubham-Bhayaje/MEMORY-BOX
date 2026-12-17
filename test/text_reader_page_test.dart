import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memorybox/screens/text_reader_page.dart';
import 'package:memorybox/utils/memory_text_utils.dart';

const _awsBeforeText =
    "AWS Open-Sourc... infoq.com. The framework separates an application plane from a control plane. The application plane is a sample customer-support app for an e-commerce store, built on the Strands Agents SDK and hosted on AgentCore Runtime, where a Claude Sonnet 5.5 orchestrator routes questions to Claude Haiku 5.5 specialists. After each turn the app publishes a usage event with token counts, model IDs and dollar cost to Amazon EventBridge, and a Lambda consumer writes it to a DynamoDB metrics table. The control plane reads that table to show spend by agent, user and time window. A read-only Advisor agent answers questions about that data, and an Agent Skill suggests where caching, routing or output caps belong while the agent is written. Application Plane, AgentCore Runtime, Supervisor Agent, Order Agent, Knowledge Agent, Amazon EventBridge, Usage Plans, Flags, Tokenomics Control Plane, Amazon Cognito, Advisor Worker, AgentCore Runtime, Tokenomics Advisor Agent, Metrics Consumer, Amazon Bedrock, Advisor KB, Admin, Admin UI, Amazon API Gateway, Metrics, Advisor Chats. The five optimization patterns, each toggled through feature flags without a redeploy are: prompt-cache placement, context management with Strands' sliding-window and summarizing conversation managers, model routing in which an LLM-as-a-judge sends simpler prompt to a cheaper model system prompt.";

void main() {
  test('formatExtractedTextForReader structures AWS screenshot text cleanly', () {
    final res = MemoryTextUtils.formatExtractedTextForReader(
      _awsBeforeText,
      pageTitle: 'AWS Agent Framework Architecture',
      extractedUrls: const ['infoq.com'],
    );

    expect(res.sourceDomain, 'infoq.com');
    expect(res.sourceUrl, 'https://infoq.com');
    expect(res.markdown, isNot(contains('infoq.com')));
    expect(res.markdown, contains('\n\n'));
    expect(res.markdown, contains('- Application Plane'));
    expect(res.markdown, contains('- Advisor Chats'));
    expect(res.markdown, contains('- prompt-cache placement'));
    expect(res.markdown, contains('Claude Sonnet 5.5'));
    expect(res.markdown, isNot(contains('Claude Sonnet 5.\n')));

    // ignore: avoid_print
    print('=== BEFORE ===\n$_awsBeforeText\n\n=== AFTER ===\nSOURCE: ${res.sourceDomain}\n\n${res.markdown}');
  });

  test('formatExtractedTextForReader preserves Markdown blocks and merges wraps', () {
    const structured = '''# AWS Agent Framework Architecture

Source: infoq.com

First line of a sentence
that wraps across two lines.

- Item one
- Item two''';

    final res = MemoryTextUtils.formatExtractedTextForReader(
      structured,
      pageTitle: 'AWS Agent Framework Architecture',
    );
    expect(res.sourceDomain, 'infoq.com');
    expect(res.markdown, startsWith('First line of a sentence that wraps across two lines.'));
    expect(res.markdown, contains('- Item one\n- Item two'));
  });

  testWidgets('TextReaderPage handles AWS text, dark mode, and 2.0x font scale',
      (tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(412, 915),
          padding: EdgeInsets.only(top: 32, bottom: 48),
          platformBrightness: Brightness.dark,
          textScaler: TextScaler.linear(2.0),
        ),
        child: MaterialApp(
          home: TextReaderPage(
            title: 'AWS Agent Framework Architecture',
            sectionLabel: 'Text in image',
            text: _awsBeforeText,
            extractedUrls: const ['infoq.com'],
            savedAt: DateTime(2026, 12, 15, 21, 47),
            formatAsImageText: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Text in image'), findsOneWidget);
    expect(find.text('AWS Agent Framework Architecture'), findsOneWidget);
    expect(find.text('infoq.com'), findsOneWidget);
    expect(find.text('Dec 15, 2026'), findsOneWidget);
    expect(find.byTooltip('Decrease text size'), findsOneWidget);
    expect(find.byTooltip('Increase text size'), findsOneWidget);
    expect(find.byTooltip('Copy text'), findsOneWidget);
    expect(find.byTooltip('Share text'), findsOneWidget);

    // Off-white on near-black (never pure #FFFFFF on #000000).
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, const Color(0xFF121417));
    expect(scaffold.backgroundColor, isNot(Colors.black));

    // Verify Markdown bullet items are rendered without raw "- " prefix.
    expect(find.textContaining('- Application Plane'), findsNothing);
    expect(find.text('Application Plane'), findsOneWidget);
  });

  testWidgets('TextReaderPage caps width on wide screens and supports A+/A-',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(1280, 800)),
        child: MaterialApp(
          home: TextReaderPage(
            title: 'AWS Agent Framework Architecture',
            sectionLabel: 'Text in image',
            text: _awsBeforeText,
            extractedUrls: const ['infoq.com'],
            savedAt: DateTime(2026, 12, 15),
            formatAsImageText: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Body text should be centered and capped well below 1280px (~65ch).
    final titleRect = tester.getRect(find.text('AWS Agent Framework Architecture'));
    expect(titleRect.width, lessThan(700));
    expect(titleRect.left, greaterThan(200));

    await tester.tap(find.byTooltip('Increase text size'));
    await tester.pump();
    await tester.tap(find.byTooltip('Copy text'));
    await tester.pump();
    expect(find.text('Copied'), findsOneWidget);
  });

  testWidgets('strips redundant bullets before N) and keeps 10.–15. on one line',
      (tester) async {
    final raw = List.generate(15, (i) => '- ${i + 1}) Item number ${i + 1}').join('\n');
    final formatted = MemoryTextUtils.formatExtractedTextForReader(
      raw,
      pageTitle: 'Numbered List',
    );
    expect(formatted.markdown, startsWith('1. Item number 1'));
    expect(formatted.markdown, contains('10. Item number 10'));
    expect(formatted.markdown, isNot(contains('- 1)')));

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(412, 915)),
        child: MaterialApp(
          home: TextReaderPage(
            title: 'Numbered List',
            sectionLabel: 'Text in image',
            text: raw,
            formatAsImageText: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // No redundant bullet markers next to numbered items.
    expect(find.text('•'), findsNothing);
    expect(find.text('10.'), findsOneWidget);
    expect(find.text('15.'), findsOneWidget);

    // Ensure "10." fits cleanly on a single line (no wrapping into "1" / "0.").
    final rect10 = tester.getRect(find.text('10.'));
    expect(rect10.height, lessThan(40));
  });

  test('cleanExtractedImageText strips glued social UI chrome but keeps real content',
      () {
    const noisy =
        "The problem with being single for too long is that your standards keep getting higher. I'm now looking for someone who can fly.daynebarkley•222K•7,173•6,995•160K•13.5K•Follow•d 2025) Haddaway - V";
    expect(
      MemoryTextUtils.cleanExtractedImageText(noisy),
      "The problem with being single for too long is that your standards keep getting higher. I'm now looking for someone who can fly.",
    );

    const multilineNoisy = '''
11:37
27%
The problem with being single for too long is that your standards keep getting higher. I'm now looking for someone who can fly.
222K
13.5K
Follow
Not interested • Interested
Add comment...
♪ Haddaway - What Is Love
Show me your...wings ...
''';
    expect(
      MemoryTextUtils.cleanExtractedImageText(multilineNoisy),
      "The problem with being single for too long is that your standards keep getting higher. I'm now looking for someone who can fly.\nShow me your...wings ...",
    );

    // Keep legitimate receipts & bullet text untouched.
    const receipt = 'Coffee Shop\nTotal: ₹1,250\n• Latte • Croissant';
    expect(MemoryTextUtils.cleanExtractedImageText(receipt), receipt);
  });
}
