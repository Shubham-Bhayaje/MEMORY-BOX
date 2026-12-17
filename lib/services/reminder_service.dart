import 'package:flutter/services.dart';

class ReminderService {
  static final ReminderService instance = ReminderService._();
  ReminderService._();

  static const _channel = MethodChannel('com.memorybox.memorybox/reminders');

  Future<bool> scheduleReminder({
    required String memoryId,
    required String title,
    required DateTime reminderAt,
  }) async {
    if (reminderAt.isBefore(DateTime.now().add(const Duration(seconds: 2)))) {
      await cancelReminder(memoryId);
      return false;
    }
    try {
      final scheduled = await _channel.invokeMethod<bool>('schedule', {
        'memoryId': memoryId,
        'title': title,
        'triggerAtMillis': reminderAt.millisecondsSinceEpoch,
      });
      return scheduled == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> cancelReminder(String memoryId) async {
    try {
      await _channel.invokeMethod('cancel', {'memoryId': memoryId});
    } catch (_) {}
  }

  Future<void> rescheduleAll() async {
    try {
      await _channel.invokeMethod('rescheduleAll');
    } catch (_) {}
  }
}
