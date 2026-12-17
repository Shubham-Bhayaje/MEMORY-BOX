import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class OnThisDayNotificationConfig {
  final bool enabled;
  final int hour;
  final int minute;

  const OnThisDayNotificationConfig({
    this.enabled = false,
    this.hour = 9,
    this.minute = 0,
  });

  TimeOfDay get time => TimeOfDay(hour: hour, minute: minute);

  String formattedTime() {
    final period = hour >= 12 ? 'PM' : 'AM';
    final displayHour = hour % 12 == 0 ? 12 : hour % 12;
    final displayMinute = minute.toString().padLeft(2, '0');
    return '$displayHour:$displayMinute $period';
  }

  factory OnThisDayNotificationConfig.fromMap(Map<dynamic, dynamic>? map) {
    if (map == null) return const OnThisDayNotificationConfig();
    return OnThisDayNotificationConfig(
      enabled: map['enabled'] == true,
      hour: (map['hour'] as num?)?.toInt().clamp(0, 23) ?? 9,
      minute: (map['minute'] as num?)?.toInt().clamp(0, 59) ?? 0,
    );
  }
}

class OnThisDayNotificationService {
  static final OnThisDayNotificationService instance =
      OnThisDayNotificationService._();
  OnThisDayNotificationService._();

  static const _channel = MethodChannel('com.memorybox.memorybox/on_this_day');

  Future<OnThisDayNotificationConfig> getConfig() async {
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>('getConfig');
      return OnThisDayNotificationConfig.fromMap(result);
    } catch (_) {
      return const OnThisDayNotificationConfig();
    }
  }

  Future<OnThisDayNotificationConfig> setConfig({
    required bool enabled,
    required int hour,
    required int minute,
  }) async {
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'setConfig',
        {
          'enabled': enabled,
          'hour': hour,
          'minute': minute,
        },
      );
      return OnThisDayNotificationConfig.fromMap(result);
    } catch (_) {
      return OnThisDayNotificationConfig(
        enabled: enabled,
        hour: hour,
        minute: minute,
      );
    }
  }

  Future<bool> sendTestNotification() async {
    try {
      final sent = await _channel.invokeMethod<bool>('sendTestNotification');
      return sent == true;
    } catch (_) {
      return false;
    }
  }
}
