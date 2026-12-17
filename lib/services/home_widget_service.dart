import 'package:flutter/services.dart';

class LaunchAction {
  final String action;
  final String? type;
  final String? memoryId;
  final String? text;

  const LaunchAction({
    required this.action,
    this.type,
    this.memoryId,
    this.text,
  });

  factory LaunchAction.fromMap(Map<dynamic, dynamic> map) {
    return LaunchAction(
      action: (map['action'] ?? '').toString(),
      type: map['type']?.toString(),
      memoryId: map['memoryId']?.toString(),
      text: map['text']?.toString(),
    );
  }
}

class HomeWidgetService {
  static final HomeWidgetService instance = HomeWidgetService._();
  HomeWidgetService._();

  static const _channel =
      MethodChannel('com.memorybox.memorybox/widget_actions');

  void setLaunchActionHandler(void Function(LaunchAction action) handler) {
    try {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onLaunchAction' && call.arguments is Map) {
          handler(LaunchAction.fromMap(call.arguments as Map));
        }
      });
    } catch (_) {}
  }

  void clearLaunchActionHandler() {
    try {
      _channel.setMethodCallHandler(null);
    } catch (_) {}
  }

  Future<LaunchAction?> consumePendingAction() async {
    try {
      final map = await _channel
          .invokeMapMethod<String, dynamic>('consumePendingAction');
      if (map == null) return null;
      return LaunchAction.fromMap(map);
    } catch (_) {
      return null;
    }
  }

  Future<void> refreshWidget() async {
    try {
      await _channel.invokeMethod('refreshWidget');
    } catch (_) {}
  }
}
