import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../theme/app_theme.dart';

/// Shows a quick reminder picker sheet returning:
/// - a [DateTime] when selected
/// - `DateTime.fromMillisecondsSinceEpoch(0)` when cleared
/// - `null` when dismissed
Future<DateTime?> showMemoryReminderPicker(
  BuildContext context, {
  DateTime? currentReminder,
}) {
  final now = DateTime.now();
  final tonight = DateTime(now.year, now.month, now.day, 20, 0);
  final tomorrowMorning = DateTime(now.year, now.month, now.day + 1, 9, 0);

  return showModalBottomSheet<DateTime?>(
    context: context,
    backgroundColor: AppTheme.surfaceContainerLowest,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ListTile(
            title: Text(
              'Set Reminder',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.timer_outlined),
            title: const Text('In 1 hour'),
            onTap: () => Navigator.of(ctx).pop(
              now.add(const Duration(hours: 1)),
            ),
          ),
          if (tonight.isAfter(now))
            ListTile(
              leading: const Icon(Icons.nightlight_round),
              title: const Text('Tonight at 8:00 PM'),
              onTap: () => Navigator.of(ctx).pop(tonight),
            ),
          ListTile(
            leading: const Icon(Icons.wb_sunny_outlined),
            title: const Text('Tomorrow at 9:00 AM'),
            onTap: () => Navigator.of(ctx).pop(tomorrowMorning),
          ),
          ListTile(
            leading: const Icon(Icons.event_rounded),
            title: const Text('Pick date & time...'),
            onTap: () async {
              final date = await showDatePicker(
                context: ctx,
                initialDate: currentReminder ?? tomorrowMorning,
                firstDate: now,
                lastDate: now.add(const Duration(days: 365 * 5)),
              );
              if (date == null || !ctx.mounted) return;
              final time = await showTimePicker(
                context: ctx,
                initialTime: TimeOfDay.fromDateTime(
                  currentReminder ?? tomorrowMorning,
                ),
              );
              if (time == null || !ctx.mounted) return;
              Navigator.of(ctx).pop(
                DateTime(
                  date.year,
                  date.month,
                  date.day,
                  time.hour,
                  time.minute,
                ),
              );
            },
          ),
          if (currentReminder != null)
            ListTile(
              leading: const Icon(Icons.clear_rounded, color: AppTheme.error),
              title: const Text(
                'Clear reminder',
                style: TextStyle(color: AppTheme.error),
              ),
              onTap: () =>
                  Navigator.of(ctx).pop(DateTime.fromMillisecondsSinceEpoch(0)),
            ),
        ],
      ),
    ),
  );
}

class MemoryContextChips extends StatelessWidget {
  final double? latitude;
  final double? longitude;
  final String? locationName;
  final String? weatherSummary;
  final DateTime? reminderAt;
  final bool isFetchingLocation;
  final VoidCallback onAddLocation;
  final VoidCallback onClearLocation;
  final VoidCallback onPickReminder;
  final VoidCallback onClearReminder;

  const MemoryContextChips({
    super.key,
    required this.latitude,
    required this.longitude,
    required this.locationName,
    required this.weatherSummary,
    required this.reminderAt,
    required this.isFetchingLocation,
    required this.onAddLocation,
    required this.onClearLocation,
    required this.onPickReminder,
    required this.onClearReminder,
  });

  @override
  Widget build(BuildContext context) {
    final locationLabel = [
      if (locationName != null && locationName!.trim().isNotEmpty)
        locationName!.trim()
      else if (latitude != null && longitude != null)
        '${latitude!.toStringAsFixed(2)}, ${longitude!.toStringAsFixed(2)}',
      if (weatherSummary != null && weatherSummary!.trim().isNotEmpty)
        weatherSummary!.trim(),
    ].join(' · ');

    final reminderLabel = reminderAt != null
        ? DateFormat('MMM d, h:mm a').format(reminderAt!)
        : null;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        InputChip(
          avatar: isFetchingLocation
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(
                  Icons.location_on_outlined,
                  size: 16,
                  color: locationLabel.isNotEmpty
                      ? AppTheme.primary
                      : AppTheme.onSurfaceVariant,
                ),
          label: Text(
            locationLabel.isNotEmpty ? locationLabel : 'Add location',
            style: const TextStyle(fontSize: 12),
          ),
          onPressed: isFetchingLocation ? null : onAddLocation,
          onDeleted: locationLabel.isNotEmpty ? onClearLocation : null,
        ),
        InputChip(
          avatar: Icon(
            reminderLabel != null
                ? Icons.notifications_active_rounded
                : Icons.notifications_none_rounded,
            size: 16,
            color: reminderLabel != null
                ? AppTheme.secondary
                : AppTheme.onSurfaceVariant,
          ),
          label: Text(
            reminderLabel ?? 'Add reminder',
            style: const TextStyle(fontSize: 12),
          ),
          onPressed: onPickReminder,
          onDeleted: reminderLabel != null ? onClearReminder : null,
        ),
      ],
    );
  }
}
