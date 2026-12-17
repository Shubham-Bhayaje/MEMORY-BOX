import 'package:flutter/material.dart';
import '../../services/on_this_day_notification_service.dart';
import '../../services/screenshot_detector_service.dart';
import '../../theme/app_theme.dart';
import 'settings_shared.dart';

class NotificationsSettingsPage extends StatefulWidget {
  const NotificationsSettingsPage({super.key});

  @override
  State<NotificationsSettingsPage> createState() =>
      _NotificationsSettingsPageState();
}

class _NotificationsSettingsPageState extends State<NotificationsSettingsPage>
    with WidgetsBindingObserver {
  final _service = OnThisDayNotificationService.instance;
  final _screenshotDetector = ScreenshotDetectorService.instance;

  bool _isLoading = true;
  OnThisDayNotificationConfig _config = const OnThisDayNotificationConfig();
  bool _notificationAllowed = true;
  bool _isSendingTest = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _load();
    }
  }

  Future<void> _load() async {
    final config = await _service.getConfig();
    bool allowed = true;
    try {
      allowed = await _screenshotDetector.hasNotificationPermission();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _config = config;
      _notificationAllowed = allowed;
      _isLoading = false;
    });
  }

  Future<void> _toggleEnabled(bool enabled) async {
    if (enabled && !_notificationAllowed) {
      await _screenshotDetector.requestNotificationPermission();
      final allowed = await _screenshotDetector.hasNotificationPermission();
      if (!mounted) return;
      setState(() => _notificationAllowed = allowed);
      if (!allowed) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Allow notifications to receive daily "On This Day" reminders.',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
    }

    final updated = await _service.setConfig(
      enabled: enabled,
      hour: _config.hour,
      minute: _config.minute,
    );
    if (!mounted) return;
    setState(() => _config = updated);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          updated.enabled
              ? 'Daily reminder scheduled for ${updated.formattedTime()}.'
              : 'Daily "On This Day" reminders turned off.',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _config.time,
    );
    if (picked == null) return;

    final updated = await _service.setConfig(
      enabled: _config.enabled,
      hour: picked.hour,
      minute: picked.minute,
    );
    if (!mounted) return;
    setState(() => _config = updated);
    if (updated.enabled) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Daily reminder updated to ${updated.formattedTime()}.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _sendTest() async {
    setState(() => _isSendingTest = true);
    try {
      if (!_notificationAllowed) {
        await _screenshotDetector.requestNotificationPermission();
        _notificationAllowed =
            await _screenshotDetector.hasNotificationPermission();
      }
      final sent = await _service.sendTestNotification();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            sent
                ? 'Test notification sent.'
                : 'Allow notification permission first to preview reminders.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSendingTest = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSubpageScaffold(
      title: 'Notifications',
      child: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _buildContent(),
    );
  }

  Widget _buildContent() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: [
        Container(
          decoration: AppTheme.glassDecoration(),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.history_rounded,
                      color: AppTheme.primary,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'On This Day Reminders',
                          style: AppTheme.bodyMd
                              .copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Resurface one past memory each day (skips "Don\'t resurface" items).',
                          style: AppTheme.bodyMd.copyWith(
                            color: AppTheme.onSurfaceVariant,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: _config.enabled,
                    onChanged: _toggleEnabled,
                  ),
                ],
              ),
              const Divider(height: 24),
              InkWell(
                onTap: _pickTime,
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.schedule_rounded,
                        size: 20,
                        color: AppTheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Daily Reminder Time',
                              style: AppTheme.bodyMd.copyWith(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              'Tap to change time (runs offline & after reboot)',
                              style: AppTheme.bodyMd.copyWith(
                                fontSize: 11.5,
                                color: AppTheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        _config.formattedTime(),
                        style: AppTheme.bodyMd.copyWith(
                          color: AppTheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: AppTheme.outline,
                      ),
                    ],
                  ),
                ),
              ),
              if (!_notificationAllowed) ...[
                const Divider(height: 24),
                Row(
                  children: [
                    const Icon(
                      Icons.notifications_off_outlined,
                      size: 18,
                      color: AppTheme.warning,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Notification permission is turned off.',
                        style: AppTheme.bodyMd.copyWith(
                          fontSize: 12.5,
                          color: AppTheme.warning,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () async {
                        await _screenshotDetector.requestNotificationPermission();
                        await _load();
                      },
                      child: const Text('Allow'),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _isSendingTest ? null : _sendTest,
                  icon: _isSendingTest
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(
                          Icons.notifications_active_outlined,
                          size: 18,
                        ),
                  label: const Text('Send Test Notification'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    side: const BorderSide(color: AppTheme.outlineVariant),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Private lock-screen mode is enabled automatically so memory titles stay hidden until unlocked.',
                style: AppTheme.bodyMd.copyWith(
                  fontSize: 11.5,
                  color: AppTheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
