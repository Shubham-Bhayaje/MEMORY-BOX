package com.memorybox.memorybox

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import org.json.JSONObject

class ReminderNotificationReceiver : BroadcastReceiver() {
    companion object {
        private const val TAG = "MemoryReminder"
        private const val PREFS_NAME = "memorybox_reminders_prefs"
        private const val KEY_ITEMS = "scheduled_items"
        const val ACTION_TRIGGER_REMINDER = "com.memorybox.memorybox.MEMORY_REMINDER_TRIGGER"
        private const val CHANNEL_ID = "memorybox_reminders"
        private const val EXTRA_MEMORY_ID = "reminder_memory_id"
        private const val EXTRA_TITLE = "reminder_title"

        fun schedule(
            context: Context,
            memoryId: String,
            title: String,
            triggerAtMillis: Long,
        ): Boolean {
            if (memoryId.isBlank() || triggerAtMillis <= System.currentTimeMillis() + 500L) {
                cancel(context, memoryId)
                return false
            }

            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val all = loadAll(prefs.getString(KEY_ITEMS, null))
            val obj = JSONObject()
                .put("title", title.ifBlank { "Saved memory reminder" })
                .put("triggerAtMillis", triggerAtMillis)
            all.put(memoryId, obj)
            prefs.edit().putString(KEY_ITEMS, all.toString()).apply()

            scheduleAlarm(context, memoryId, title, triggerAtMillis)
            return true
        }

        fun cancel(context: Context, memoryId: String) {
            if (memoryId.isBlank()) return
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val all = loadAll(prefs.getString(KEY_ITEMS, null))
            if (all.has(memoryId)) {
                all.remove(memoryId)
                prefs.edit().putString(KEY_ITEMS, all.toString()).apply()
            }
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            alarmManager.cancel(buildPendingIntent(context, memoryId, ""))
        }

        fun rescheduleAll(context: Context) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val all = loadAll(prefs.getString(KEY_ITEMS, null))
            val now = System.currentTimeMillis()
            val keysToRemove = mutableListOf<String>()

            val keys = all.keys()
            while (keys.hasNext()) {
                val id = keys.next()
                val item = all.optJSONObject(id) ?: continue
                val triggerAt = item.optLong("triggerAtMillis", 0L)
                val title = item.optString("title", "Saved memory reminder")
                if (triggerAt > now + 1000L) {
                    scheduleAlarm(context, id, title, triggerAt)
                } else {
                    keysToRemove.add(id)
                }
            }
            if (keysToRemove.isNotEmpty()) {
                for (id in keysToRemove) all.remove(id)
                prefs.edit().putString(KEY_ITEMS, all.toString()).apply()
            }
        }

        private fun scheduleAlarm(
            context: Context,
            memoryId: String,
            title: String,
            triggerAtMillis: Long,
        ) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val pendingIntent = buildPendingIntent(context, memoryId, title)
            alarmManager.cancel(pendingIntent)
            try {
                alarmManager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    triggerAtMillis,
                    pendingIntent,
                )
                Log.d(TAG, "Scheduled reminder for $memoryId at $triggerAtMillis")
            } catch (e: Exception) {
                Log.e(TAG, "Failed to schedule reminder for $memoryId", e)
            }
        }

        private fun buildPendingIntent(
            context: Context,
            memoryId: String,
            title: String,
        ): PendingIntent {
            val intent = Intent(context, ReminderNotificationReceiver::class.java).apply {
                action = ACTION_TRIGGER_REMINDER
                putExtra(EXTRA_MEMORY_ID, memoryId)
                putExtra(EXTRA_TITLE, title)
            }
            return PendingIntent.getBroadcast(
                context,
                memoryId.hashCode(),
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun loadAll(raw: String?): JSONObject {
            if (raw.isNullOrBlank()) return JSONObject()
            return try {
                JSONObject(raw)
            } catch (_: Exception) {
                JSONObject()
            }
        }

        private fun hasNotificationPermission(context: Context): Boolean {
            return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                ContextCompat.checkSelfPermission(
                    context,
                    Manifest.permission.POST_NOTIFICATIONS,
                ) == PackageManager.PERMISSION_GRANTED
            } else {
                true
            }
        }

        private fun ensureChannel(context: Context) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    "Memory Reminders",
                    NotificationManager.IMPORTANCE_HIGH,
                ).apply {
                    description = "Follow-up reminders attached to your saved memories."
                }
                nm.createNotificationChannel(channel)
            }
        }

        private fun postNotification(context: Context, memoryId: String, title: String) {
            ensureChannel(context)
            val openIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra("open_memory_id", memoryId)
            }
            val contentIntent = PendingIntent.getActivity(
                context,
                memoryId.hashCode(),
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val publicVersion = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(android.R.drawable.ic_popup_reminder)
                .setContentTitle("Memory Box")
                .setContentText("You have a memory reminder")
                .build()

            val body = title.ifBlank { "Tap to revisit this memory." }
            val notification = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(android.R.drawable.ic_popup_reminder)
                .setContentTitle("Memory Reminder")
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
                .setPublicVersion(publicVersion)
                .setAutoCancel(true)
                .setContentIntent(contentIntent)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .build()

            try {
                NotificationManagerCompat.from(context).notify(memoryId.hashCode(), notification)
            } catch (e: SecurityException) {
                Log.e(TAG, "Missing notification permission for reminder", e)
            }
        }
    }

    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        when (action) {
            Intent.ACTION_BOOT_COMPLETED -> rescheduleAll(context)
            ACTION_TRIGGER_REMINDER -> {
                val memoryId = intent.getStringExtra(EXTRA_MEMORY_ID).orEmpty()
                val title = intent.getStringExtra(EXTRA_TITLE).orEmpty()
                if (memoryId.isNotBlank()) {
                    cancel(context, memoryId)
                    if (hasNotificationPermission(context)) {
                        postNotification(context, memoryId, title)
                    }
                }
            }
        }
    }
}
