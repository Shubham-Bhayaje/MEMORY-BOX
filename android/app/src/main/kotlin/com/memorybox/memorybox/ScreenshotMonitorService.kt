package com.memorybox.memorybox

import android.Manifest
import android.app.ActivityOptions
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.database.ContentObserver
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

/**
 * Foreground service that watches MediaStore.Images for newly captured screenshots
 * even when Memory Box is in the background or swiped from recents.
 *
 * When a screenshot is detected outside Memory Box:
 * - If SYSTEM_ALERT_WINDOW ("Display over other apps") is granted, launches MainActivity
 *   immediately with the screenshot payload so ScreenshotReviewSheet opens right away.
 * - Otherwise (or as fallback if background launch fails), posts a high-priority heads-up
 *   notification that opens MainActivity directly to the screenshot review sheet.
 */
class ScreenshotMonitorService : Service() {
    companion object {
        const val TAG = "ScreenshotDetector"
        const val PREFS_NAME = "screenshot_monitor_prefs"
        private const val KEY_MONITOR_ENABLED = "universal_monitor_enabled"
        private const val KEY_SEEN_IDS = "seen_media_ids"
        private const val KEY_PENDING_QUEUE = "pending_screenshots"

        const val ACTION_START = "com.memorybox.memorybox.action.START_SCREENSHOT_MONITOR"
        const val ACTION_STOP = "com.memorybox.memorybox.action.STOP_SCREENSHOT_MONITOR"
        const val ACTION_CHECK_NOW = "com.memorybox.memorybox.action.CHECK_SCREENSHOT_NOW"

        const val EXTRA_SCREENSHOT_PATH = "screenshot_path"
        const val EXTRA_SCREENSHOT_SOURCE_PATH = "screenshot_source_path"
        const val EXTRA_SCREENSHOT_NAME = "screenshot_name"
        const val EXTRA_SCREENSHOT_TIMESTAMP = "screenshot_timestamp"
        const val EXTRA_SCREENSHOT_IS_TEMP = "screenshot_is_temp_cache"

        private const val MONITOR_CHANNEL_ID = "screenshot_monitor_service"
        private const val ALERT_CHANNEL_ID = "screenshot_detected_alerts"
        private const val MONITOR_NOTIFICATION_ID = 42001
        private const val ALERT_NOTIFICATION_BASE_ID = 42100
        private const val MAX_SEEN_IDS = 120
        private const val MAX_PENDING_QUEUE = 5
        private const val MAX_PENDING_RETRIES = 5
        private const val MAX_ROWS_TO_SCAN = 15

        @Volatile
        var isRunning: Boolean = false
            private set

        @Volatile
        var isAppResumed: Boolean = false

        @Volatile
        private var liveListener: ((Map<String, Any>) -> Unit)? = null

        private val queueLock = Any()

        fun setLiveListener(listener: ((Map<String, Any>) -> Unit)?) {
            liveListener = listener
        }

        fun isMonitorEnabled(context: Context): Boolean {
            return context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .getBoolean(KEY_MONITOR_ENABLED, true)
        }

        fun setMonitorEnabled(context: Context, enabled: Boolean) {
            context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .putBoolean(KEY_MONITOR_ENABLED, enabled)
                .apply()
        }

        fun hasFullMediaPermission(context: Context): Boolean {
            return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                ContextCompat.checkSelfPermission(
                    context,
                    Manifest.permission.READ_MEDIA_IMAGES
                ) == PackageManager.PERMISSION_GRANTED
            } else {
                ContextCompat.checkSelfPermission(
                    context,
                    Manifest.permission.READ_EXTERNAL_STORAGE
                ) == PackageManager.PERMISSION_GRANTED
            }
        }

        fun getMediaPermissionStatus(context: Context): String {
            if (hasFullMediaPermission(context)) return "granted"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                val partial = ContextCompat.checkSelfPermission(
                    context,
                    Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED
                ) == PackageManager.PERMISSION_GRANTED
                if (partial) return "limited"
            }
            return "denied"
        }

        fun startService(context: Context) {
            if (!hasFullMediaPermission(context)) {
                Log.w(TAG, "Cannot start ScreenshotMonitorService: media permission not granted")
                return
            }
            val intent = Intent(context, ScreenshotMonitorService::class.java).apply {
                action = ACTION_START
            }
            try {
                ContextCompat.startForegroundService(context, intent)
                Log.d(TAG, "Requested startForegroundService for ScreenshotMonitorService")
            } catch (e: Exception) {
                Log.e(TAG, "Failed to start ScreenshotMonitorService", e)
            }
        }

        fun stopService(context: Context) {
            val intent = Intent(context, ScreenshotMonitorService::class.java).apply {
                action = ACTION_STOP
            }
            try {
                context.stopService(intent)
                Log.d(TAG, "Requested stopService for ScreenshotMonitorService")
            } catch (e: Exception) {
                Log.e(TAG, "Failed to stop ScreenshotMonitorService", e)
            }
        }

        fun triggerCheckNow(context: Context) {
            if (!isRunning) return
            val intent = Intent(context, ScreenshotMonitorService::class.java).apply {
                action = ACTION_CHECK_NOW
            }
            try {
                context.startService(intent)
            } catch (e: Exception) {
                Log.w(TAG, "Failed to send ACTION_CHECK_NOW: ${e.message}")
            }
        }

        fun enqueuePendingScreenshot(context: Context, payload: Map<String, Any>) {
            synchronized(queueLock) {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val existing = try {
                    JSONArray(prefs.getString(KEY_PENDING_QUEUE, "[]") ?: "[]")
                } catch (_: Exception) {
                    JSONArray()
                }
                val newPath = payload["path"] as? String ?: return
                // Avoid duplicate queue entries for the same cached file path
                for (i in 0 until existing.length()) {
                    val obj = existing.optJSONObject(i)
                    if (obj?.optString("path") == newPath) return
                }
                val entry = JSONObject().apply {
                    put("path", newPath)
                    put("sourcePath", payload["sourcePath"] as? String ?: "")
                    put("name", payload["name"] as? String ?: "screenshot.png")
                    put("timestamp", (payload["timestamp"] as? Number)?.toLong() ?: 0L)
                    put("isTempCache", payload["isTempCache"] == true)
                }
                existing.put(entry)
                while (existing.length() > MAX_PENDING_QUEUE) {
                    existing.remove(0)
                }
                prefs.edit().putString(KEY_PENDING_QUEUE, existing.toString()).apply()
                Log.d(TAG, "Queued pending screenshot (queueSize=${existing.length()}): $newPath")
            }
        }

        fun drainPendingScreenshots(context: Context): List<Map<String, Any>> {
            synchronized(queueLock) {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val raw = prefs.getString(KEY_PENDING_QUEUE, "[]") ?: "[]"
                val items = mutableListOf<Map<String, Any>>()
                try {
                    val arr = JSONArray(raw)
                    for (i in 0 until arr.length()) {
                        val obj = arr.optJSONObject(i) ?: continue
                        val path = obj.optString("path", "")
                        if (path.isEmpty()) continue
                        items.add(
                            mapOf(
                                "path" to path,
                                "sourcePath" to obj.optString("sourcePath", ""),
                                "name" to obj.optString("name", "screenshot.png"),
                                "timestamp" to obj.optLong("timestamp", 0L),
                                "isTempCache" to obj.optBoolean("isTempCache", true)
                            )
                        )
                    }
                } catch (e: Exception) {
                    Log.w(TAG, "Failed to parse pending screenshot queue: ${e.message}")
                }
                prefs.edit().putString(KEY_PENDING_QUEUE, "[]").apply()
                if (items.isNotEmpty()) {
                    Log.d(TAG, "Drained ${items.size} pending screenshot(s)")
                }
                return items
            }
        }

        fun payloadFromIntent(intent: Intent?): Map<String, Any>? {
            if (intent == null) return null
            val path = intent.getStringExtra(EXTRA_SCREENSHOT_PATH) ?: return null
            if (path.isEmpty()) return null
            val payload = mapOf<String, Any>(
                "path" to path,
                "sourcePath" to (intent.getStringExtra(EXTRA_SCREENSHOT_SOURCE_PATH) ?: ""),
                "name" to (intent.getStringExtra(EXTRA_SCREENSHOT_NAME) ?: "screenshot.png"),
                "timestamp" to intent.getLongExtra(EXTRA_SCREENSHOT_TIMESTAMP, 0L),
                "isTempCache" to intent.getBooleanExtra(EXTRA_SCREENSHOT_IS_TEMP, true)
            )
            // Clear extras so configuration changes / re-deliveries don't replay it
            intent.removeExtra(EXTRA_SCREENSHOT_PATH)
            intent.removeExtra(EXTRA_SCREENSHOT_SOURCE_PATH)
            intent.removeExtra(EXTRA_SCREENSHOT_NAME)
            intent.removeExtra(EXTRA_SCREENSHOT_TIMESTAMP)
            intent.removeExtra(EXTRA_SCREENSHOT_IS_TEMP)
            return payload
        }
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()
    private var screenshotObserver: ContentObserver? = null
    private var pendingCheckRunnable: Runnable? = null
    private var pendingRetryCount: Int = 0
    private var observerStartSeconds: Long = System.currentTimeMillis() / 1000L
    private val seenIds = LinkedHashSet<Long>()
    private var alertCounter = 0

    override fun onCreate() {
        super.onCreate()
        isRunning = true
        createNotificationChannels()
        loadSeenIds()
        Log.d(TAG, "ScreenshotMonitorService onCreate (SDK=${Build.VERSION.SDK_INT})")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                Log.d(TAG, "ScreenshotMonitorService stopping via ACTION_STOP")
                setMonitorEnabled(this, false)
                stopObserver()
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_CHECK_NOW -> {
                scheduleCheck(delayMs = 0L, reason = "service_check_now")
                return START_STICKY
            }
        }

        if (!hasFullMediaPermission(this)) {
            Log.w(TAG, "ScreenshotMonitorService stopping: missing media permission")
            stopSelf()
            return START_NOT_STICKY
        }

        startAsForeground()
        startObserver()
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        isRunning = false
        stopObserver()
        executor.shutdown()
        Log.d(TAG, "ScreenshotMonitorService onDestroy")
        super.onDestroy()
    }

    private fun startAsForeground() {
        val notification = buildMonitorNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                MONITOR_NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
            )
        } else {
            startForeground(MONITOR_NOTIFICATION_ID, notification)
        }
    }

    private fun createNotificationChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        val monitorChannel = NotificationChannel(
            MONITOR_CHANNEL_ID,
            "Screenshot Auto-Import",
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "Keeps universal screenshot detection active in the background."
            setShowBadge(false)
        }
        nm.createNotificationChannel(monitorChannel)

        val alertChannel = NotificationChannel(
            ALERT_CHANNEL_ID,
            "Detected Screenshots",
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "Alerts when a screenshot is captured outside Memory Box."
            enableVibration(true)
        }
        nm.createNotificationChannel(alertChannel)
    }

    private fun buildMonitorNotification(): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            action = Intent.ACTION_MAIN
            addCategory(Intent.CATEGORY_LAUNCHER)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        val openPendingIntent = PendingIntent.getActivity(
            this,
            0,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val stopIntent = Intent(this, ScreenshotMonitorService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPendingIntent = PendingIntent.getService(
            this,
            1,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val statusText = if (Settings.canDrawOverlays(this)) {
            "Watching for screenshots — auto-opens Memory Box"
        } else {
            "Watching for screenshots — tap notification to analyze"
        }

        return NotificationCompat.Builder(this, MONITOR_CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_menu_camera)
            .setContentTitle("Memory Box Screenshot Monitor")
            .setContentText(statusText)
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setContentIntent(openPendingIntent)
            .addAction(0, "Stop", stopPendingIntent)
            .build()
    }

    private fun imagesUri(): Uri {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
        } else {
            MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        }
    }

    private fun startObserver() {
        if (screenshotObserver != null) {
            Log.d(TAG, "ScreenshotMonitorService observer already active")
            return
        }

        val nowSec = System.currentTimeMillis() / 1000L
        observerStartSeconds = nowSec - 2L
        pendingRetryCount = 0

        executor.execute {
            try {
                seedExistingRecentIds(nowSec)
            } catch (e: Exception) {
                Log.e(TAG, "Baseline seed error", e)
            }
        }

        screenshotObserver = object : ContentObserver(mainHandler) {
            override fun onChange(selfChange: Boolean, uri: Uri?) {
                super.onChange(selfChange, uri)
                Log.d(TAG, "Service ContentObserver onChange: selfChange=$selfChange uri=$uri appResumed=$isAppResumed")
                pendingRetryCount = 0
                scheduleCheck(delayMs = 450L, reason = "service_onChange:$uri")
            }
        }

        val uri = imagesUri()
        contentResolver.registerContentObserver(uri, true, screenshotObserver!!)
        Log.d(TAG, "ScreenshotMonitorService registered ContentObserver on $uri (overlay=${Settings.canDrawOverlays(this)})")
    }

    private fun stopObserver() {
        pendingCheckRunnable?.let { mainHandler.removeCallbacks(it) }
        pendingCheckRunnable = null
        screenshotObserver?.let {
            try {
                contentResolver.unregisterContentObserver(it)
            } catch (_: Exception) {}
            Log.d(TAG, "ScreenshotMonitorService unregistered ContentObserver")
        }
        screenshotObserver = null
    }

    private fun scheduleCheck(delayMs: Long, reason: String) {
        pendingCheckRunnable?.let { mainHandler.removeCallbacks(it) }
        val runnable = Runnable {
            pendingCheckRunnable = null
            executor.execute { checkForNewScreenshot(reason) }
        }
        pendingCheckRunnable = runnable
        mainHandler.postDelayed(runnable, delayMs)
    }

    private fun seedExistingRecentIds(nowSec: Long) {
        val projection = buildList {
            add(MediaStore.Images.Media._ID)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                add(MediaStore.Images.Media.IS_PENDING)
            }
        }.toTypedArray()

        val selection = "${MediaStore.Images.Media.DATE_ADDED} >= ?"
        val selectionArgs = arrayOf((nowSec - 15L).toString())

        var seeded = 0
        contentResolver.query(imagesUri(), projection, selection, selectionArgs, null)?.use { cursor ->
            val idIdx = cursor.getColumnIndex(MediaStore.Images.Media._ID)
            val pendingIdx = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                cursor.getColumnIndex(MediaStore.Images.Media.IS_PENDING)
            } else {
                -1
            }

            while (cursor.moveToNext()) {
                if (idIdx < 0) continue
                val isPending = if (pendingIdx >= 0) cursor.getInt(pendingIdx) else 0
                if (isPending == 0) {
                    if (markSeen(cursor.getLong(idIdx))) seeded++
                }
            }
        }
        if (seeded > 0) saveSeenIds()
        Log.d(TAG, "Service baseline seeded: startSec=$observerStartSeconds, newSeeded=$seeded, totalSeen=${seenIds.size}")
    }

    private fun checkForNewScreenshot(reason: String) {
        try {
            if (!hasFullMediaPermission(this)) {
                Log.w(TAG, "Service check($reason): media permission missing")
                return
            }

            val projection = buildList {
                add(MediaStore.Images.Media._ID)
                add(MediaStore.Images.Media.DISPLAY_NAME)
                add(MediaStore.Images.Media.DATE_ADDED)
                add(MediaStore.Images.Media.DATA)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    add(MediaStore.Images.Media.RELATIVE_PATH)
                    add(MediaStore.Images.Media.IS_PENDING)
                }
            }.toTypedArray()

            val selection = "${MediaStore.Images.Media.DATE_ADDED} >= ?"
            val selectionArgs = arrayOf(observerStartSeconds.toString())
            val sortOrder = "${MediaStore.Images.Media.DATE_ADDED} DESC, ${MediaStore.Images.Media._ID} DESC"

            val queryUri = imagesUri()
            var hasPendingCandidate = false
            var rowsScanned = 0
            var seenChanged = false

            contentResolver.query(queryUri, projection, selection, selectionArgs, sortOrder)?.use { cursor ->
                Log.d(TAG, "Service check($reason): rows=${cursor.count}, startSec=$observerStartSeconds, appResumed=$isAppResumed")

                val idIdx = cursor.getColumnIndex(MediaStore.Images.Media._ID)
                val nameIdx = cursor.getColumnIndex(MediaStore.Images.Media.DISPLAY_NAME)
                val dateIdx = cursor.getColumnIndex(MediaStore.Images.Media.DATE_ADDED)
                val dataIdx = cursor.getColumnIndex(MediaStore.Images.Media.DATA)
                val relPathIdx = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    cursor.getColumnIndex(MediaStore.Images.Media.RELATIVE_PATH)
                } else {
                    -1
                }
                val pendingIdx = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    cursor.getColumnIndex(MediaStore.Images.Media.IS_PENDING)
                } else {
                    -1
                }

                while (cursor.moveToNext() && rowsScanned < MAX_ROWS_TO_SCAN) {
                    rowsScanned++
                    if (idIdx < 0) continue

                    val id = cursor.getLong(idIdx)
                    if (seenIds.contains(id)) continue

                    val name = if (nameIdx >= 0) cursor.getString(nameIdx) ?: "" else ""
                    val dateAdded = if (dateIdx >= 0) cursor.getLong(dateIdx) else 0L
                    val dataPath = if (dataIdx >= 0) cursor.getString(dataIdx) ?: "" else ""
                    val relativePath = if (relPathIdx >= 0) cursor.getString(relPathIdx) ?: "" else ""
                    val isPending = if (pendingIdx >= 0) cursor.getInt(pendingIdx) else 0

                    val isScreenshot = isScreenshotEntry(name, relativePath, dataPath)
                    Log.d(
                        TAG,
                        "Service candidate id=$id name='$name' rel='$relativePath' date=$dateAdded pending=$isPending isScreenshot=$isScreenshot"
                    )

                    if (!isScreenshot) {
                        if (isPending == 0) {
                            if (markSeen(id)) seenChanged = true
                        } else {
                            hasPendingCandidate = true
                        }
                        continue
                    }

                    if (isPending != 0) {
                        hasPendingCandidate = true
                        continue
                    }

                    val itemUri = ContentUris.withAppendedId(queryUri, id)
                    val cachedFile = copyToCache(itemUri, id, name, dataPath)
                    if (cachedFile == null || cachedFile.length() == 0L) {
                        Log.w(TAG, "Service screenshot id=$id not readable yet; retrying")
                        hasPendingCandidate = true
                        continue
                    }

                    if (markSeen(id)) seenChanged = true
                    val payload = mapOf<String, Any>(
                        "path" to cachedFile.absolutePath,
                        "sourcePath" to dataPath,
                        "name" to name.ifEmpty { "screenshot_$id.png" },
                        "timestamp" to dateAdded,
                        "isTempCache" to true
                    )
                    dispatchScreenshot(payload)
                }
            }

            if (seenChanged) saveSeenIds()

            if (hasPendingCandidate && pendingRetryCount < MAX_PENDING_RETRIES) {
                pendingRetryCount++
                Log.d(TAG, "Service scheduling pending retry #$pendingRetryCount in 1000ms")
                scheduleCheck(delayMs = 1000L, reason = "service_pending_retry_$pendingRetryCount")
            } else if (!hasPendingCandidate) {
                pendingRetryCount = 0
            }
        } catch (e: Exception) {
            Log.e(TAG, "Service error checking for new screenshot", e)
        }
    }

    private fun dispatchScreenshot(payload: Map<String, Any>) {
        val listener = liveListener
        val canOverlay = Settings.canDrawOverlays(this)
        Log.d(
            TAG,
            "Dispatching screenshot '${payload["name"]}' (appResumed=$isAppResumed, hasLiveListener=${listener != null}, canOverlay=$canOverlay)"
        )

        if (isAppResumed && listener != null) {
            mainHandler.post {
                listener(payload)
            }
            return
        }

        // Persist in queue first so even cold start or delayed resume never drops the screenshot
        enqueuePendingScreenshot(this, payload)

        if (canOverlay) {
            val launched = tryLaunchMainActivity(payload)
            if (launched) {
                Log.d(TAG, "Launched MainActivity directly via SYSTEM_ALERT_WINDOW")
                return
            }
        }

        // Fallback (or when overlay permission is off): show high-priority heads-up notification
        postScreenshotNotification(payload)
    }

    private fun tryLaunchMainActivity(payload: Map<String, Any>): Boolean {
        return try {
            val intent = buildOpenIntent(payload)
            startActivity(intent)
            true
        } catch (e: Exception) {
            Log.w(TAG, "Direct background launch failed: ${e.message}")
            false
        }
    }

    private fun postScreenshotNotification(payload: Map<String, Any>) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            Log.w(TAG, "POST_NOTIFICATIONS denied; screenshot queued for next app open")
            return
        }

        val notificationId = ALERT_NOTIFICATION_BASE_ID + (alertCounter++ % 5)
        val openIntent = buildOpenIntent(payload)
        val pendingIntentFlags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val pendingIntent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            val opts = ActivityOptions.makeBasic()
                .setPendingIntentBackgroundActivityStartMode(
                    ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED
                )
            PendingIntent.getActivity(this, notificationId, openIntent, pendingIntentFlags, opts.toBundle())
        } else {
            PendingIntent.getActivity(this, notificationId, openIntent, pendingIntentFlags)
        }

        val path = payload["path"] as? String
        val builder = NotificationCompat.Builder(this, ALERT_CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_menu_camera)
            .setContentTitle("Screenshot detected")
            .setContentText("Tap to analyze & save to Memory Box")
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setAutoCancel(true)
            .setContentIntent(pendingIntent)

        if (path != null) {
            try {
                val opts = BitmapFactory.Options().apply { inSampleSize = 4 }
                val bmp = BitmapFactory.decodeFile(path, opts)
                if (bmp != null) {
                    builder.setLargeIcon(bmp)
                    builder.setStyle(
                        NotificationCompat.BigPictureStyle()
                            .bigPicture(bmp)
                            .setSummaryText("Tap to analyze & save to Memory Box")
                    )
                }
            } catch (_: Exception) {}
        }

        try {
            NotificationManagerCompat.from(this).notify(notificationId, builder.build())
            Log.d(TAG, "Posted heads-up screenshot notification id=$notificationId")
        } catch (e: Exception) {
            Log.e(TAG, "Failed to post screenshot notification", e)
        }
    }

    private fun buildOpenIntent(payload: Map<String, Any>): Intent {
        return Intent(this, MainActivity::class.java).apply {
            action = Intent.ACTION_MAIN
            addCategory(Intent.CATEGORY_LAUNCHER)
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
            )
            putExtra(EXTRA_SCREENSHOT_PATH, payload["path"] as? String ?: "")
            putExtra(EXTRA_SCREENSHOT_SOURCE_PATH, payload["sourcePath"] as? String ?: "")
            putExtra(EXTRA_SCREENSHOT_NAME, payload["name"] as? String ?: "screenshot.png")
            putExtra(
                EXTRA_SCREENSHOT_TIMESTAMP,
                (payload["timestamp"] as? Number)?.toLong() ?: 0L
            )
            putExtra(EXTRA_SCREENSHOT_IS_TEMP, payload["isTempCache"] == true)
        }
    }

    private fun isScreenshotEntry(name: String, relativePath: String, dataPath: String): Boolean {
        val lowerName = name.lowercase()
        val lowerRel = relativePath.lowercase()
        val lowerData = dataPath.lowercase()

        return lowerName.contains("screenshot") ||
            lowerName.contains("screencap") ||
            lowerName.contains("screen_shot") ||
            lowerName.contains("screen-shot") ||
            lowerName.contains("scrnshot") ||
            lowerRel.contains("screenshot") ||
            lowerData.contains("/screenshots/")
    }

    private fun copyToCache(itemUri: Uri, id: Long, name: String, dataPath: String): File? {
        val cacheFolder = File(cacheDir, "detected_screenshots")
        if (!cacheFolder.exists() && !cacheFolder.mkdirs()) {
            Log.e(TAG, "Failed to create cache dir: ${cacheFolder.absolutePath}")
            return null
        }

        val rawExt = name.substringAfterLast('.', dataPath.substringAfterLast('.', "png"))
            .lowercase()
            .replace(Regex("[^a-z0-9]"), "")
        val ext = if (rawExt.isEmpty() || rawExt.length > 5) "png" else rawExt
        val destFile = File(cacheFolder, "scr_${id}_${System.currentTimeMillis()}.$ext")

        try {
            contentResolver.openInputStream(itemUri)?.use { input ->
                FileOutputStream(destFile).use { output ->
                    input.copyTo(output)
                }
            }
            if (destFile.exists() && destFile.length() > 0L) {
                return destFile
            }
        } catch (e: Exception) {
            Log.w(TAG, "openInputStream failed for $itemUri: ${e.message}")
            destFile.delete()
        }

        if (dataPath.isNotEmpty()) {
            try {
                val source = File(dataPath)
                if (source.exists() && source.canRead() && source.length() > 0L) {
                    source.copyTo(destFile, overwrite = true)
                    if (destFile.exists() && destFile.length() > 0L) {
                        return destFile
                    }
                }
            } catch (e: Exception) {
                Log.w(TAG, "Fallback File copy failed for $dataPath: ${e.message}")
                destFile.delete()
            }
        }

        destFile.delete()
        return null
    }

    private fun markSeen(id: Long): Boolean {
        if (seenIds.contains(id)) return false
        seenIds.add(id)
        while (seenIds.size > MAX_SEEN_IDS) {
            val iterator = seenIds.iterator()
            if (iterator.hasNext()) {
                iterator.next()
                iterator.remove()
            } else {
                break
            }
        }
        return true
    }

    private fun loadSeenIds() {
        val raw = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getString(KEY_SEEN_IDS, "") ?: ""
        if (raw.isEmpty()) return
        raw.split(',')
            .mapNotNull { it.toLongOrNull() }
            .forEach { seenIds.add(it) }
    }

    private fun saveSeenIds() {
        getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_SEEN_IDS, seenIds.joinToString(","))
            .apply()
    }
}
