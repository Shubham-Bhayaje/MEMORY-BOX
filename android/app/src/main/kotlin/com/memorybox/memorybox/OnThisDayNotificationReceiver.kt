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
import android.database.sqlite.SQLiteDatabase
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

class OnThisDayNotificationReceiver : BroadcastReceiver() {
    companion object {
        private const val TAG = "OnThisDayNotify"
        private const val PREFS_NAME = "memorybox_on_this_day_prefs"
        private const val KEY_ENABLED = "enabled"
        private const val KEY_HOUR = "hour"
        private const val KEY_MINUTE = "minute"
        private const val DEFAULT_HOUR = 9
        private const val DEFAULT_MINUTE = 0

        const val ACTION_TRIGGER_DAILY = "com.memorybox.memorybox.ON_THIS_DAY_TRIGGER"
        private const val CHANNEL_ID = "memorybox_on_this_day"
        private const val NOTIFICATION_ID = 4901
        private const val ALARM_REQUEST_CODE = 4902

        private const val DB_NAME = "memory_box.db"

        data class ResurfacedMemory(
            val heading: String,
            val body: String,
        )

        fun getConfig(context: Context): Map<String, Any> {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            return mapOf(
                "enabled" to prefs.getBoolean(KEY_ENABLED, false),
                "hour" to prefs.getInt(KEY_HOUR, DEFAULT_HOUR),
                "minute" to prefs.getInt(KEY_MINUTE, DEFAULT_MINUTE),
            )
        }

        fun setConfig(
            context: Context,
            enabled: Boolean,
            hour: Int,
            minute: Int,
        ): Map<String, Any> {
            val safeHour = hour.coerceIn(0, 23)
            val safeMinute = minute.coerceIn(0, 59)
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit()
                .putBoolean(KEY_ENABLED, enabled)
                .putInt(KEY_HOUR, safeHour)
                .putInt(KEY_MINUTE, safeMinute)
                .apply()

            if (enabled) {
                scheduleNext(context, safeHour, safeMinute)
            } else {
                cancel(context)
            }
            return getConfig(context)
        }

        fun ensureScheduledIfEnabled(context: Context) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            if (prefs.getBoolean(KEY_ENABLED, false)) {
                scheduleNext(
                    context,
                    prefs.getInt(KEY_HOUR, DEFAULT_HOUR),
                    prefs.getInt(KEY_MINUTE, DEFAULT_MINUTE),
                )
            }
        }

        fun scheduleNext(context: Context, hour: Int, minute: Int) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val pendingIntent = buildAlarmPendingIntent(context)
            alarmManager.cancel(pendingIntent)

            val calendar = Calendar.getInstance().apply {
                set(Calendar.HOUR_OF_DAY, hour.coerceIn(0, 23))
                set(Calendar.MINUTE, minute.coerceIn(0, 59))
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
                if (timeInMillis <= System.currentTimeMillis() + 1000L) {
                    add(Calendar.DAY_OF_YEAR, 1)
                }
            }

            try {
                alarmManager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    calendar.timeInMillis,
                    pendingIntent,
                )
                Log.d(TAG, "Scheduled On This Day alarm for ${calendar.time}")
            } catch (e: Exception) {
                Log.e(TAG, "Failed to schedule On This Day alarm", e)
            }
        }

        fun cancel(context: Context) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            alarmManager.cancel(buildAlarmPendingIntent(context))
            Log.d(TAG, "Cancelled On This Day alarm")
        }

        fun showPreviewNotification(context: Context): Boolean {
            if (!hasNotificationPermission(context)) {
                Log.w(TAG, "POST_NOTIFICATIONS permission missing for preview")
                return false
            }
            val memory = queryResurfacedMemory(context) ?: ResurfacedMemory(
                heading = "On This Day reminders active",
                body = "Memories older than 2 days will resurface here each day.",
            )
            postNotification(context, memory.heading, memory.body)
            return true
        }

        private fun buildAlarmPendingIntent(context: Context): PendingIntent {
            val intent = Intent(context, OnThisDayNotificationReceiver::class.java).apply {
                action = ACTION_TRIGGER_DAILY
            }
            return PendingIntent.getBroadcast(
                context,
                ALARM_REQUEST_CODE,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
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
                    "On This Day Reminders",
                    NotificationManager.IMPORTANCE_DEFAULT,
                ).apply {
                    description = "Daily notification resurfacing a past memory from your vault."
                }
                nm.createNotificationChannel(channel)
            }
        }

        private fun postNotification(context: Context, heading: String, body: String) {
            ensureChannel(context)
            val openIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra("open_from_on_this_day", true)
            }
            val contentPendingIntent = PendingIntent.getActivity(
                context,
                NOTIFICATION_ID,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val publicVersion = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(android.R.drawable.ic_menu_recent_history)
                .setContentTitle("Memory Box")
                .setContentText("You have a past memory to revisit")
                .build()

            val notification = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(android.R.drawable.ic_menu_recent_history)
                .setContentTitle(heading)
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
                .setPublicVersion(publicVersion)
                .setAutoCancel(true)
                .setContentIntent(contentPendingIntent)
                .setPriority(NotificationCompat.PRIORITY_DEFAULT)
                .build()

            try {
                NotificationManagerCompat.from(context).notify(NOTIFICATION_ID, notification)
                Log.d(TAG, "Posted On This Day notification: $heading")
            } catch (e: SecurityException) {
                Log.e(TAG, "Missing notification permission", e)
            }
        }

        private fun queryResurfacedMemory(context: Context): ResurfacedMemory? {
            val dbFile = context.getDatabasePath(DB_NAME)
            if (!dbFile.exists()) {
                return null
            }

            return try {
                SQLiteDatabase.openDatabase(
                    dbFile.absolutePath,
                    null,
                    SQLiteDatabase.OPEN_READONLY,
                ).use { db ->
                    val todayCal = Calendar.getInstance().apply {
                        set(Calendar.HOUR_OF_DAY, 0)
                        set(Calendar.MINUTE, 0)
                        set(Calendar.SECOND, 0)
                        set(Calendar.MILLISECOND, 0)
                    }
                    val todayYear = todayCal.get(Calendar.YEAR)
                    val todayMonth = todayCal.get(Calendar.MONTH) + 1
                    val todayDay = todayCal.get(Calendar.DAY_OF_MONTH)
                    val seedDay = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(todayCal.time)
                    val milestoneDays = setOf(7, 14, 30, 60, 90, 120, 180, 270)
                    val clutterKeywords = listOf(
                        "receipt",
                        "invoice",
                        "otp",
                        "verification code",
                        "password",
                        "transaction",
                        "payment failed",
                        "order #",
                        "upi",
                    )

                    var best: ResurfacedMemory? = null
                    var bestScore = Double.NEGATIVE_INFINITY

                    db.rawQuery(
                        """
                        SELECT id, type, title, content, tags, media_path, created_at, is_pinned, location_name
                        FROM memories
                        WHERE COALESCE(dont_resurface, 0) = 0
                        """.trimIndent(),
                        null,
                    ).use { cursor ->
                        while (cursor.moveToNext()) {
                            val id = cursor.getString(0).orEmpty()
                            val type = cursor.getString(1).orEmpty().lowercase(Locale.US)
                            val title = cursor.getString(2)?.trim().orEmpty()
                            val content = cursor.getString(3)?.trim().orEmpty()
                            val tags = cursor.getString(4)?.trim().orEmpty()
                            val mediaPath = cursor.getString(5)?.trim().orEmpty()
                            val createdAt = cursor.getString(6)?.trim().orEmpty()
                            val isPinned = cursor.getInt(7) == 1
                            val locationName = cursor.getString(8)?.trim().orEmpty()

                            val memCal = parseLocalDate(createdAt) ?: continue
                            val daysAgo = ((todayCal.timeInMillis - memCal.timeInMillis) / 86_400_000L).toInt()
                            if (daysAgo < 2) continue

                            val memYear = memCal.get(Calendar.YEAR)
                            val memMonth = memCal.get(Calendar.MONTH) + 1
                            val memDay = memCal.get(Calendar.DAY_OF_MONTH)
                            val yearDiff = todayYear - memYear
                            val monthsAgo = (todayYear - memYear) * 12 + (todayMonth - memMonth)

                            var score = 0.0
                            val heading: String
                            if (memMonth == todayMonth && memDay == todayDay && yearDiff >= 1) {
                                score += 100.0
                                heading = if (yearDiff == 1) "1 year ago today" else "$yearDiff years ago today"
                            } else if (milestoneDays.contains(daysAgo) || (monthsAgo in 1..11 && memDay == todayDay)) {
                                score += 40.0
                                heading = when {
                                    monthsAgo >= 1 && memDay == todayDay -> if (monthsAgo == 1) "1 month ago" else "$monthsAgo months ago"
                                    daysAgo == 7 -> "1 week ago"
                                    daysAgo == 14 -> "2 weeks ago"
                                    daysAgo == 30 -> "1 month ago"
                                    daysAgo == 60 -> "2 months ago"
                                    daysAgo == 90 -> "3 months ago"
                                    daysAgo == 120 -> "4 months ago"
                                    daysAgo == 180 -> "6 months ago"
                                    daysAgo == 270 -> "9 months ago"
                                    else -> "$daysAgo days ago"
                                }
                            } else if (yearDiff >= 1 && isNearAnniversary(todayYear, memMonth, memDay, todayCal)) {
                                score += 22.0
                                heading = if (yearDiff == 1) "Around 1 year ago" else "Around $yearDiff years ago"
                            } else {
                                score += 5.0
                                heading = if (locationName.isNotEmpty()) {
                                    "From $locationName"
                                } else {
                                    "From your past · ${SimpleDateFormat("MMM yyyy", Locale.US).format(memCal.time)}"
                                }
                            }

                            // Richness curation & clutter penalty
                            score += when (type) {
                                "photo" -> 3.5 + if (mediaPath.contains("|")) 1.5 else 0.0
                                "voice" -> 1.5
                                "text" -> if (content.length >= 40) 1.5 else 0.5
                                "screenshot" -> -1.5
                                else -> 0.0
                            }
                            if (locationName.isNotEmpty()) score += 2.0
                            if (isPinned) score += 1.5

                            val meaningfulTags = tags.split(",")
                                .map { it.trim().lowercase(Locale.US) }
                                .count {
                                    it.isNotEmpty() &&
                                        it != "screenshot" &&
                                        it != "auto-captured" &&
                                        it != "imported" &&
                                        it != "image"
                                }
                            if (meaningfulTags > 0) score += 1.0

                            val titleLower = title.lowercase(Locale.US)
                            if (titleLower.isNotEmpty() &&
                                !titleLower.startsWith("untitled") &&
                                titleLower != "auto-captured screenshot"
                            ) {
                                score += 1.0
                            }

                            val blob = "$title $content $tags".lowercase(Locale.US)
                            if (clutterKeywords.any { blob.contains(it) }) {
                                score -= 3.0
                            }

                            score += dailyJitter(seedDay, id) * 6.0

                            if (score > bestScore) {
                                bestScore = score
                                val label = if (title.isNotEmpty()) title else content.take(80)
                                best = ResurfacedMemory(
                                    heading = heading,
                                    body = label.ifEmpty { "Tap to revisit a saved memory." },
                                )
                            }
                        }
                    }
                    best
                }
            } catch (e: Exception) {
                Log.e(TAG, "Failed to query memories for On This Day notification", e)
                null
            }
        }

        private fun parseLocalDate(iso: String): Calendar? {
            if (iso.length < 10) return null
            val parts = iso.take(10).split("-")
            if (parts.size != 3) return null
            val y = parts[0].toIntOrNull() ?: return null
            val m = parts[1].toIntOrNull() ?: return null
            val d = parts[2].toIntOrNull() ?: return null
            return Calendar.getInstance().apply {
                set(Calendar.YEAR, y)
                set(Calendar.MONTH, m - 1)
                set(Calendar.DAY_OF_MONTH, d)
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
        }

        private fun isNearAnniversary(
            todayYear: Int,
            memMonth: Int,
            memDay: Int,
            todayCal: Calendar,
        ): Boolean {
            val anchor = Calendar.getInstance().apply {
                set(Calendar.YEAR, todayYear)
                set(Calendar.MONTH, memMonth - 1)
                set(Calendar.DAY_OF_MONTH, memDay)
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            val diff = kotlin.math.abs((todayCal.timeInMillis - anchor.timeInMillis) / 86_400_000L)
            return diff == 1L
        }

        private fun dailyJitter(seedDay: String, memoryId: String): Double {
            val input = "$seedDay:$memoryId"
            var hash = 0x811c9dc5L
            for (ch in input) {
                hash = hash xor ch.code.toLong()
                hash = (hash * 0x01000193L) and 0xFFFFFFFFL
            }
            return (hash and 0xFFFFFFL).toDouble() / 0x1000000.toDouble()
        }
    }

    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        Log.d(TAG, "onReceive action=$action")
        when (action) {
            Intent.ACTION_BOOT_COMPLETED -> {
                ensureScheduledIfEnabled(context)
            }
            ACTION_TRIGGER_DAILY -> {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val enabled = prefs.getBoolean(KEY_ENABLED, false)
                if (!enabled) return

                if (hasNotificationPermission(context)) {
                    val memory = queryResurfacedMemory(context)
                    if (memory != null) {
                        postNotification(context, memory.heading, memory.body)
                    } else {
                        Log.d(TAG, "No eligible memories to resurface today")
                    }
                } else {
                    Log.w(TAG, "Skipping daily notification: permission denied")
                }

                scheduleNext(
                    context,
                    prefs.getInt(KEY_HOUR, DEFAULT_HOUR),
                    prefs.getInt(KEY_MINUTE, DEFAULT_MINUTE),
                )
            }
        }
    }
}
