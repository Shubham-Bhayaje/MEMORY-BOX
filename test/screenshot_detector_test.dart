import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memorybox/services/screenshot_detector_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const controlChannel =
      MethodChannel('com.memorybox.memorybox/screenshots_control');
  const eventChannelName = 'com.memorybox.memorybox/screenshots';
  const pathProviderChannel =
      MethodChannel('plugins.flutter.io/path_provider');

  late Directory tempRoot;
  late Directory docsDir;
  late Directory cacheDir;
  String permissionResponse = 'granted';

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('memorybox_scr_test_');
    docsDir = Directory('${tempRoot.path}/docs')..createSync();
    cacheDir = Directory('${tempRoot.path}/cache')..createSync();
    permissionResponse = 'granted';

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(controlChannel, (call) async {
      switch (call.method) {
        case 'getMediaPermissionStatus':
        case 'requestMediaPermission':
          return permissionResponse;
        case 'hasNotificationPermission':
        case 'requestNotificationPermission':
        case 'canDrawOverlays':
        case 'isUniversalMonitorEnabled':
        case 'isUniversalMonitorRunning':
        case 'startUniversalMonitor':
        case 'stopUniversalMonitor':
        case 'requestOverlayPermission':
          return true;
        default:
          return null;
      }
    });

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return docsDir.path;
      }
      return tempRoot.path;
    });

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(eventChannelName, (ByteData? message) async {
      const codec = StandardMethodCodec();
      final call = codec.decodeMethodCall(message);
      if (call.method == 'listen' || call.method == 'cancel') {
        return codec.encodeSuccessEnvelope(null);
      }
      return null;
    });
  });

  tearDown(() async {
    ScreenshotDetectorService.instance.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(controlChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(eventChannelName, null);
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  Future<void> emitNativeEvent(dynamic payload) async {
    const codec = StandardMethodCodec();
    final encoded = codec.encodeSuccessEnvelope(payload);
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(eventChannelName, encoded, (_) {});
  }

  group('ScreenshotDetectorService permissions', () {
    test('reports granted, limited, and denied statuses', () async {
      final service = ScreenshotDetectorService.instance;

      permissionResponse = 'granted';
      expect(await service.getPermissionStatus(), 'granted');
      expect(await service.ensurePermission(), 'granted');

      permissionResponse = 'limited';
      expect(await service.ensurePermission(), 'limited');

      permissionResponse = 'denied';
      expect(await service.getPermissionStatus(), 'denied');
    });

    test('returns unavailable when plugin is missing', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(controlChannel, null);

      final service = ScreenshotDetectorService.instance;
      expect(await service.ensurePermission(), 'unavailable');
      expect(await service.canDrawOverlays(), isFalse);
      expect(await service.isUniversalMonitorRunning(), isFalse);
    });

    test('exposes universal monitor and overlay control methods', () async {
      final service = ScreenshotDetectorService.instance;
      expect(await service.hasNotificationPermission(), isTrue);
      expect(await service.requestNotificationPermission(), isTrue);
      expect(await service.canDrawOverlays(), isTrue);
      expect(await service.isUniversalMonitorEnabled(), isTrue);
      expect(await service.isUniversalMonitorRunning(), isTrue);
      expect(await service.startUniversalMonitor(), isTrue);
      expect(await service.stopUniversalMonitor(), isTrue);
    });
  });

  group('ScreenshotDetectorService event handling', () {
    test('copies temp cached screenshot to docs dir and deletes temp cache',
        () async {
      final service = ScreenshotDetectorService.instance;
      service.init();

      final src = File('${cacheDir.path}/scr_10.png')
        ..writeAsBytesSync(const [137, 80, 78, 71, 13, 10, 26, 10]);

      final future = service.stream.first;
      await emitNativeEvent({
        'path': src.path,
        'name': 'Screenshot_20261214-220000_Chrome.png',
        'timestamp': 1765729800,
        'isTempCache': true,
      });

      final detected = await future.timeout(const Duration(seconds: 2));
      expect(detected.name, 'Screenshot_20261214-220000_Chrome.png');
      expect(detected.file.path, startsWith(docsDir.path));
      expect(await detected.file.exists(), isTrue);
      expect(await detected.file.length(), 8);
      expect(await src.exists(), isFalse);
      expect(detected.timestamp.millisecondsSinceEpoch, 1765729800 * 1000);
    });

    test('ignores events while paused and resumes normally', () async {
      final service = ScreenshotDetectorService.instance;
      service.init();

      final emitted = <DetectedScreenshot>[];
      final sub = service.stream.listen(emitted.add);
      addTearDown(sub.cancel);

      final src1 = File('${cacheDir.path}/scr_paused.png')
        ..writeAsBytesSync(const [1, 2, 3, 4]);
      service.pause();
      await emitNativeEvent({
        'path': src1.path,
        'name': 'Screenshot_paused.png',
        'timestamp': 1765729801,
        'isTempCache': false,
      });
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(emitted, isEmpty);

      service.resume();
      final src2 = File('${cacheDir.path}/scr_resumed.png')
        ..writeAsBytesSync(const [5, 6, 7, 8]);
      await emitNativeEvent({
        'path': src2.path,
        'name': 'Screenshot_resumed.png',
        'timestamp': 1765729802000,
        'isTempCache': false,
      });
      await Future<void>.delayed(const Duration(milliseconds: 150));

      expect(emitted.length, 1);
      expect(emitted.first.name, 'Screenshot_resumed.png');
      expect(emitted.first.timestamp.millisecondsSinceEpoch, 1765729802000);
      expect(await src2.exists(), isTrue);
    });

    test('ignores empty files and missing paths', () async {
      final service = ScreenshotDetectorService.instance;
      service.init();

      final emitted = <DetectedScreenshot>[];
      final sub = service.stream.listen(emitted.add);
      addTearDown(sub.cancel);

      final emptyFile = File('${cacheDir.path}/empty.png')..writeAsBytesSync([]);
      await emitNativeEvent({
        'path': emptyFile.path,
        'name': 'empty.png',
        'timestamp': 1765729803,
      });
      await emitNativeEvent({
        'path': '${cacheDir.path}/does_not_exist.png',
        'name': 'missing.png',
        'timestamp': 1765729804,
      });
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(emitted, isEmpty);
    });
  });
}
