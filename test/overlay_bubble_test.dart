import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memorybox/screens/overlay_bubble.dart';
import 'package:memorybox/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'OverlayBubbleWidget clamps left edge, disables drag, launches Voice, and hides via bridge',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 2670);
    tester.view.devicePixelRatio = 2.8125;
    tester.platformDispatcher.displays.first
      ..size = const Size(1200, 2670)
      ..devicePixelRatio = 2.8125;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.displays.first.reset();
    });

    final channelCalls = <MethodCall>[];
    final overlayCalls = <MethodCall>[];
    final bridgeCalls = <MethodCall>[];

    const mainChannel = MethodChannel('x-slayer/overlay_channel');
    const overlayChannel = MethodChannel('x-slayer/overlay');
    const bridgeChannel = MethodChannel(
      'com.memorybox.memorybox/overlay_bridge',
    );

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(mainChannel, (call) async {
      channelCalls.add(call);
      if (call.method == 'getOverlayPosition') {
        // Simulated bubble snapped to the LEFT edge (350 dp from right edge).
        return <Object?, Object?>{'x': 350.0, 'y': 200.0};
      }
      if (call.method == 'moveOverlay' || call.method == 'closeOverlay') {
        return true;
      }
      return null;
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(overlayChannel, (call) async {
      overlayCalls.add(call);
      return true;
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(bridgeChannel, (call) async {
      bridgeCalls.add(call);
      return true;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(mainChannel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(overlayChannel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(bridgeChannel, null);
    });

    final boxSize = ValueNotifier<Size>(const Size(340, 420));
    addTearDown(boxSize.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        home: Scaffold(
          body: ValueListenableBuilder<Size>(
            valueListenable: boxSize,
            builder: (context, size, _) => SizedBox(
              width: size.width,
              height: size.height,
              child: const OverlayBubbleWidget(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    Future<void> settleOverlay() async {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 250));
    }

    // Resting bubble has no tiny accidental close X badge.
    expect(find.byIcon(Icons.close), findsNothing);
    expect(find.text('Note'), findsNothing);

    // Tap resting bubble -> waits past TrayAnimationTimerTask, opens menu.
    await tester.tap(find.byType(GestureDetector).first);
    await settleOverlay();

    expect(find.text('Note'), findsOneWidget);
    expect(find.text('Voice'), findsOneWidget);
    expect(find.text('Image'), findsOneWidget);
    expect(find.text('Recall'), findsOneWidget);
    expect(find.text('Hide bubble'), findsOneWidget);
    expect(find.text('Screenshot'), findsNothing);

    // Menu was moved inside left screen bounds (<= 426.7 - 208 = 218.7 -> 218)
    // and drag disabled while expanded.
    final menuMove = channelCalls.lastWhere((c) => c.method == 'moveOverlay');
    final menuMoveArgs = menuMove.arguments as Map;
    expect((menuMoveArgs['x'] as int), lessThanOrEqualTo(218));
    final menuResize =
        overlayCalls.lastWhere((c) => c.method == 'resizeOverlay');
    expect((menuResize.arguments as Map)['enableDrag'], isFalse);

    // Tap Note -> opens inline Quick note composer clamped above keyboard.
    await tester.tap(find.text('Note'));
    await settleOverlay();

    expect(find.text('Quick note'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
    expect(find.byTooltip('Open in full editor'), findsOneWidget);
    final noteMove = channelCalls.lastWhere((c) => c.method == 'moveOverlay');
    final noteMoveArgs = noteMove.arguments as Map;
    expect((noteMoveArgs['x'] as int), lessThanOrEqualTo(122));
    expect((noteMoveArgs['y'] as int), lessThan(0));

    // Back returns to menu cleanly.
    await tester.tap(find.text('Back'));
    await settleOverlay();
    expect(find.text('Voice'), findsOneWidget);

    // Tap Recall -> opens inline Quick Recall mini chat popup (not auto-mic).
    await tester.tap(find.text('Recall'));
    await settleOverlay();
    expect(find.text('Ask your memories…'), findsOneWidget);
    expect(find.byTooltip('Open in full Recall'), findsOneWidget);
    expect(find.byTooltip('Send'), findsOneWidget);
    final recallMove = channelCalls.lastWhere((c) => c.method == 'moveOverlay');
    final recallMoveArgs = recallMove.arguments as Map;
    expect((recallMoveArgs['x'] as int), lessThanOrEqualTo(100));
    expect((recallMoveArgs['y'] as int), lessThan(0));

    // Expanding Recall carries any draft text over via openRecallWithHistory.
    await tester.enterText(find.byType(TextField), 'clash id');
    await tester.tap(find.byTooltip('Open in full Recall'));
    await settleOverlay();
    final expandCall =
        bridgeCalls.lastWhere((c) => c.method == 'openRecallWithHistory');
    expect((expandCall.arguments as Map)['draft'], 'clash id');

    // Reopen bubble menu and test Voice launch.
    await tester.tap(find.byType(GestureDetector).first);
    await settleOverlay();
    expect(find.text('Voice'), findsOneWidget);

    // Voice launches MainActivity via native overlay bridge (never NO_ACTIVITY).
    await tester.tap(find.text('Voice'));
    await settleOverlay();
    final openCall =
        bridgeCalls.lastWhere((c) => c.method == 'openCapture');
    expect((openCall.arguments as Map)['type'], 'voice');

    // Reopen menu, simulate cached engine being reused inside a 76x76 resting
    // window (e.g. toggled off externally while expanded) -> zero overflow.
    await tester.tap(find.byType(GestureDetector).first);
    await settleOverlay();
    expect(find.text('Note'), findsOneWidget);
    boxSize.value = const Size(76, 76);
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Note'), findsNothing);

    // Once the window expands back to full size, menu renders immediately with
    // zero overflow; hiding resets local state to resting bubble.
    boxSize.value = const Size(340, 420);
    await tester.pump();
    expect(find.text('Note'), findsOneWidget);
    await tester.tap(find.text('Hide bubble'));
    await tester.pump();
    expect(bridgeCalls.any((c) => c.method == 'notifyBubbleClosed'), isTrue);
    expect(channelCalls.any((c) => c.method == 'closeOverlay'), isTrue);
    expect(find.text('Note'), findsNothing);
    expect(find.text('Hide bubble'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
