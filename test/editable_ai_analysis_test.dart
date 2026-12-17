import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memorybox/models/memory.dart';
import 'package:memorybox/screens/add_memory_sheet.dart';
import 'package:memorybox/theme/app_theme.dart';

void main() {
  testWidgets(
      'AddMemorySheet renders editable AI summary and Text in image fields when editing',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    final memory = Memory(
      id: 'edit-ai-1',
      type: MemoryType.screenshot,
      title: 'AWS Agent Architecture',
      content: 'My own note about cost routing.',
      aiAnalysis: AIAnalysis(
        title: 'AWS Agent Architecture',
        description: 'Separates application plane and control plane.',
        extractedText: 'Strands Agents SDK\nAgentCore Runtime',
        extractedUrls: const [],
        tags: const ['aws', 'ai'],
      ),
      tags: const ['aws', 'ai'],
      createdAt: DateTime(2026, 12, 15, 21, 47),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        home: Scaffold(
          body: AddMemorySheet(
            memoryToEdit: memory,
            onMemoryAdded: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Editable'), findsOneWidget);
    expect(find.text('AI summary'), findsOneWidget);
    expect(find.text('Text in image'), findsOneWidget);

    final summaryField = find.widgetWithText(
      TextField,
      'Separates application plane and control plane.',
    );
    final ocrField = find.widgetWithText(
      TextField,
      'Strands Agents SDK\nAgentCore Runtime',
    );
    expect(summaryField, findsOneWidget);
    expect(ocrField, findsOneWidget);

    // Editing both fields works and clearing doesn't collapse the TextField.
    await tester.enterText(summaryField, 'Updated AI summary text.');
    await tester.enterText(ocrField, '');
    await tester.pump();

    expect(find.text('Updated AI summary text.'), findsOneWidget);
    expect(find.text('Text in image'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
