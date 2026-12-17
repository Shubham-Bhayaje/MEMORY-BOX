import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Represents a newly detected screenshot from the device.
class DetectedScreenshot {
  final File file;
  final String name;
  final DateTime timestamp;

  const DetectedScreenshot({
    required this.file,
    required this.name,
    required this.timestamp,
  });
}

/// Service that listens for new screenshots taken on the device using
/// a native Android ContentObserver on MediaStore.Images.
class ScreenshotDetectorService {
  ScreenshotDetectorService._();
  static final ScreenshotDetectorService instance = ScreenshotDetectorService._();

  static const _eventChannel = EventChannel('com.memorybox.memorybox/screenshots');
  static const _controlChannel =
      MethodChannel('com.memorybox.memorybox/screenshots_control');

  StreamController<DetectedScreenshot> _controller =
      StreamController<DetectedScreenshot>.broadcast();
  StreamSubscription? _nativeSubscription;
  bool _initialized = false;
  bool _enabled = false;

  /// Stream of newly detected screenshots.
  Stream<DetectedScreenshot> get stream => _controller.stream;

  /// Whether screenshot detection is currently active.
  bool get isEnabled => _enabled;

  /// Initialize and start listening for screenshots.
  void init() {
    if (_initialized) return;
    if (_controller.isClosed) {
      _controller = StreamController<DetectedScreenshot>.broadcast();
    }
    _initialized = true;
    _enabled = true;

    debugPrint('ScreenshotDetector: initializing event stream listener');
    _nativeSubscription = _eventChannel
        .receiveBroadcastStream()
        .listen(_handleNativeEvent, onError: (e) {
      debugPrint('ScreenshotDetector: native stream error: $e');
    });
  }

  /// Return current native media permission status:
  /// `'granted'`, `'limited'`, `'denied'`, `'cancelled'`, or `'unavailable'`.
  Future<String> getPermissionStatus() async {
    try {
      final status = await _controlChannel.invokeMethod<String>(
        'getMediaPermissionStatus',
      );
      debugPrint('ScreenshotDetector: getPermissionStatus -> $status');
      return status ?? 'unavailable';
    } on MissingPluginException {
      return 'unavailable';
    } on PlatformException catch (e) {
      debugPrint('ScreenshotDetector: getPermissionStatus error: $e');
      return 'unavailable';
    }
  }

  /// Request media permission on Android so MediaStore can emit screenshots.
  /// Returns `'granted'`, `'limited'`, `'denied'`, `'cancelled'`, or `'unavailable'`.
  Future<String> ensurePermission() async {
    try {
      final status = await _controlChannel.invokeMethod<String>(
        'requestMediaPermission',
      );
      debugPrint('ScreenshotDetector: ensurePermission -> $status');
      return status ?? 'unavailable';
    } on MissingPluginException {
      return 'unavailable';
    } on PlatformException catch (e) {
      debugPrint('ScreenshotDetector: ensurePermission error: $e');
      return 'unavailable';
    }
  }

  /// Check if Android POST_NOTIFICATIONS permission is granted.
  Future<bool> hasNotificationPermission() async {
    try {
      return await _controlChannel.invokeMethod<bool>(
            'hasNotificationPermission',
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Request Android POST_NOTIFICATIONS permission for monitor & fallback alerts.
  Future<bool> requestNotificationPermission() async {
    try {
      final granted = await _controlChannel.invokeMethod<bool>(
            'requestNotificationPermission',
          ) ??
          false;
      debugPrint('ScreenshotDetector: requestNotificationPermission -> $granted');
      return granted;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e) {
      debugPrint('ScreenshotDetector: requestNotificationPermission error: $e');
      return false;
    }
  }

  /// Check whether SYSTEM_ALERT_WINDOW ("Display over other apps") is granted.
  /// Required on Android 10–16 to auto-open Memory Box when a screenshot is taken in another app.
  Future<bool> canDrawOverlays() async {
    try {
      return await _controlChannel.invokeMethod<bool>('canDrawOverlays') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Open Android Settings screen for granting "Display over other apps".
  Future<void> requestOverlayPermission() async {
    try {
      await _controlChannel.invokeMethod<bool>('requestOverlayPermission');
    } on MissingPluginException {
      // Non-Android / unit test environment
    } on PlatformException catch (e) {
      debugPrint('ScreenshotDetector: requestOverlayPermission error: $e');
    }
  }

  /// Whether universal background screenshot monitoring is enabled in prefs.
  Future<bool> isUniversalMonitorEnabled() async {
    try {
      return await _controlChannel.invokeMethod<bool>(
            'isUniversalMonitorEnabled',
          ) ??
          true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Whether ScreenshotMonitorService is currently running.
  Future<bool> isUniversalMonitorRunning() async {
    try {
      return await _controlChannel.invokeMethod<bool>(
            'isUniversalMonitorRunning',
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Start the persistent foreground screenshot monitor service.
  Future<bool> startUniversalMonitor() async {
    try {
      return await _controlChannel.invokeMethod<bool>(
            'startUniversalMonitor',
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e) {
      debugPrint('ScreenshotDetector: startUniversalMonitor error: $e');
      return false;
    }
  }

  /// Stop the persistent foreground screenshot monitor service.
  Future<bool> stopUniversalMonitor() async {
    try {
      return await _controlChannel.invokeMethod<bool>(
            'stopUniversalMonitor',
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e) {
      debugPrint('ScreenshotDetector: stopUniversalMonitor error: $e');
      return false;
    }
  }

  /// Process incoming screenshot events from the native layer.
  Future<void> _handleNativeEvent(dynamic event) async {
    debugPrint('ScreenshotDetector: raw native event: $event');
    if (!_enabled) {
      debugPrint('ScreenshotDetector: ignoring event because detector is paused');
      return;
    }

    try {
      if (event is Map) {
        final path = event['path'] as String?;
        final name = event['name'] as String? ?? 'screenshot';
        final rawTimestamp = event['timestamp'];
        final isTempCache = event['isTempCache'] == true;

        if (path == null || path.isEmpty) {
          debugPrint('ScreenshotDetector: event missing path');
          return;
        }

        final file = File(path);
        if (!await file.exists()) {
          debugPrint('ScreenshotDetector: file does not exist: $path');
          return;
        }

        // Copy to app documents directory so it persists
        final copied = await _copyToAppDirectory(file);
        if (copied == null) {
          debugPrint('ScreenshotDetector: failed to persist screenshot: $path');
          return;
        }

        if (isTempCache) {
          try {
            await file.delete();
          } catch (_) {}
        }

        final timestampMs = _parseTimestampMs(rawTimestamp);
        final screenshot = DetectedScreenshot(
          file: copied,
          name: name,
          timestamp: DateTime.fromMillisecondsSinceEpoch(timestampMs),
        );

        debugPrint(
          'ScreenshotDetector: emitting screenshot "$name" (${copied.path})',
        );
        if (!_controller.isClosed) {
          _controller.add(screenshot);
        }
      } else {
        debugPrint('ScreenshotDetector: unexpected event type: ${event.runtimeType}');
      }
    } catch (e) {
      debugPrint('ScreenshotDetector: error processing event: $e');
    }
  }

  int _parseTimestampMs(dynamic raw) {
    if (raw is int && raw > 0) {
      return raw > 1000000000000 ? raw : raw * 1000;
    }
    return DateTime.now().millisecondsSinceEpoch;
  }

  /// Copy the screenshot file to the app's documents directory.
  Future<File?> _copyToAppDirectory(File source) async {
    try {
      final size = await source.length();
      const maxSize = 50 * 1024 * 1024; // 50 MB
      if (size == 0 || size > maxSize) {
        debugPrint('ScreenshotDetector: skipping file with invalid size=$size');
        return null;
      }

      final dir = await getApplicationDocumentsDirectory();
      final ext = source.path
          .split('.')
          .last
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]'), '');
      final safeExt = (ext.isEmpty || ext.length > 5) ? 'png' : ext;
      final newPath =
          '${dir.path}/screenshot_auto_${DateTime.now().millisecondsSinceEpoch}.$safeExt';
      return await source.copy(newPath);
    } catch (e) {
      debugPrint('ScreenshotDetector: failed to copy file: $e');
      return null;
    }
  }

  /// Temporarily pause screenshot detection.
  void pause() => _enabled = false;

  /// Resume screenshot detection.
  void resume() => _enabled = true;

  /// Clean up resources.
  void dispose() {
    _nativeSubscription?.cancel();
    _nativeSubscription = null;
    if (!_controller.isClosed) {
      _controller.close();
    }
    _initialized = false;
    _enabled = false;
  }
}
