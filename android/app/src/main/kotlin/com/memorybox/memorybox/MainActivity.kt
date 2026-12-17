package com.memorybox.memorybox

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.provider.Settings
import android.util.Log
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val TAG = "ScreenshotDetector"
        private const val APP_CHANNEL = "com.memorybox.memorybox/app_launcher"
        private const val OVERLAY_BRIDGE_CHANNEL = "com.memorybox.memorybox/overlay_bridge"
        private const val OVERLAY_CACHED_ENGINE_TAG = "myCachedEngine"
        private const val SCREENSHOT_CHANNEL = "com.memorybox.memorybox/screenshots"
        private const val SCREENSHOT_CONTROL_CHANNEL = "com.memorybox.memorybox/screenshots_control"
        private const val ON_THIS_DAY_CHANNEL = "com.memorybox.memorybox/on_this_day"
        private const val LOCATION_CHANNEL = "com.memorybox.memorybox/location_context"
        private const val REMINDERS_CHANNEL = "com.memorybox.memorybox/reminders"
        private const val WIDGET_ACTIONS_CHANNEL = "com.memorybox.memorybox/widget_actions"
        private const val MEDIA_PERMISSION_REQUEST_CODE = 4201
        private const val NOTIFICATION_PERMISSION_REQUEST_CODE = 4202
        private const val LOCATION_PERMISSION_REQUEST_CODE = 4203
        private const val PICK_BACKUP_REQUEST_CODE = 4204
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var eventSink: EventChannel.EventSink? = null
    private var pendingMediaPermissionResult: MethodChannel.Result? = null
    private var pendingNotificationPermissionResult: MethodChannel.Result? = null
    private var pendingLocationPermissionResult: MethodChannel.Result? = null
    private var pendingBackupPickerResult: MethodChannel.Result? = null
    private var widgetActionsChannel: MethodChannel? = null
    private var mainOverlayBridgeChannel: MethodChannel? = null
    private var attachedOverlayEngine: FlutterEngine? = null
    private var pendingLaunchAction: Map<String, String>? = null
    private var pendingRecallHistory: Map<String, Any?>? = null
    private val recentlyDeliveredPaths = LinkedHashSet<String>()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        captureScreenshotFromIntent(intent)
        captureLaunchActionFromIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureScreenshotFromIntent(intent)
        captureLaunchActionFromIntent(intent)
        drainAndEmitPendingScreenshots()
        deliverPendingLaunchAction()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        Log.d(TAG, "configureFlutterEngine (SDK=${Build.VERSION.SDK_INT})")

        // App launcher & utility channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, APP_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "bringToForeground" -> {
                        bringToForeground()
                        result.success(true)
                    }
                    "pickBackupFile" -> openBackupFilePicker(result)
                    else -> result.notImplemented()
                }
            }

        // Reliable overlay <-> main engine bridge (bypasses flutter_overlay_window
        // static WindowSetup.messenger overwrite and NO_ACTIVITY url_launcher failure).
        mainOverlayBridgeChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            OVERLAY_BRIDGE_CHANNEL,
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "consumePendingRecallHistory") {
                    val history = pendingRecallHistory
                    pendingRecallHistory = null
                    result.success(history)
                } else {
                    result.notImplemented()
                }
            }
        }
        mainHandler.post { attachOverlayBridgeToCachedEngine(flutterEngine) }

        // Screenshot permissions & universal foreground monitor control channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SCREENSHOT_CONTROL_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasMediaPermission" -> {
                        val granted = ScreenshotMonitorService.hasFullMediaPermission(this)
                        Log.d(TAG, "hasMediaPermission -> $granted")
                        result.success(granted)
                    }
                    "getMediaPermissionStatus" -> {
                        val status = ScreenshotMonitorService.getMediaPermissionStatus(this)
                        Log.d(TAG, "getMediaPermissionStatus -> $status")
                        result.success(status)
                    }
                    "requestMediaPermission" -> requestMediaPermission(result)
                    "hasNotificationPermission" -> {
                        result.success(hasNotificationPermission())
                    }
                    "requestNotificationPermission" -> requestNotificationPermission(result)
                    "canDrawOverlays" -> {
                        result.success(Settings.canDrawOverlays(this))
                    }
                    "requestOverlayPermission" -> {
                        openOverlayPermissionSettings()
                        result.success(true)
                    }
                    "isUniversalMonitorEnabled" -> {
                        result.success(ScreenshotMonitorService.isMonitorEnabled(this))
                    }
                    "isUniversalMonitorRunning" -> {
                        result.success(ScreenshotMonitorService.isRunning)
                    }
                    "startUniversalMonitor" -> {
                        ScreenshotMonitorService.setMonitorEnabled(this, true)
                        ScreenshotMonitorService.startService(this)
                        result.success(true)
                    }
                    "stopUniversalMonitor" -> {
                        ScreenshotMonitorService.setMonitorEnabled(this, false)
                        ScreenshotMonitorService.stopService(this)
                        result.success(true)
                    }
                    "checkNow" -> {
                        ScreenshotMonitorService.triggerCheckNow(this)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        // Daily "On This Day" notification scheduling channel
        OnThisDayNotificationReceiver.ensureScheduledIfEnabled(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ON_THIS_DAY_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getConfig" -> result.success(OnThisDayNotificationReceiver.getConfig(this))
                    "setConfig" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        val hour = call.argument<Int>("hour") ?: 9
                        val minute = call.argument<Int>("minute") ?: 0
                        result.success(
                            OnThisDayNotificationReceiver.setConfig(this, enabled, hour, minute)
                        )
                    }
                    "sendTestNotification" -> {
                        result.success(OnThisDayNotificationReceiver.showPreviewNotification(this))
                    }
                    else -> result.notImplemented()
                }
            }

        // Location & context logging channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LOCATION_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isEnabled" -> result.success(LocationContextHelper.isEnabled(this))
                    "setEnabled" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        LocationContextHelper.setEnabled(this, enabled)
                        result.success(enabled)
                    }
                    "hasPermission" -> result.success(LocationContextHelper.hasPermission(this))
                    "requestPermission" -> requestLocationPermission(result)
                    "getCurrentLocation" -> {
                        LocationContextHelper.getCurrentLocation(this) { payload ->
                            result.success(payload)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        // Per-memory reminder notifications channel
        ReminderNotificationReceiver.rescheduleAll(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, REMINDERS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "schedule" -> {
                        val memoryId = call.argument<String>("memoryId").orEmpty()
                        val title = call.argument<String>("title").orEmpty()
                        val triggerAtMillis = call.argument<Long>("triggerAtMillis")
                            ?: (call.argument<Number>("triggerAtMillis")?.toLong() ?: 0L)
                        result.success(
                            ReminderNotificationReceiver.schedule(
                                this,
                                memoryId,
                                title,
                                triggerAtMillis,
                            )
                        )
                    }
                    "cancel" -> {
                        val memoryId = call.argument<String>("memoryId").orEmpty()
                        ReminderNotificationReceiver.cancel(this, memoryId)
                        result.success(true)
                    }
                    "rescheduleAll" -> {
                        ReminderNotificationReceiver.rescheduleAll(this)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        // Home screen widget & deep-link actions channel
        widgetActionsChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            WIDGET_ACTIONS_CHANNEL,
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "refreshWidget" -> {
                        MemoryBoxWidgetProvider.updateAll(this)
                        result.success(true)
                    }
                    "consumePendingAction" -> {
                        val action = pendingLaunchAction
                        pendingLaunchAction = null
                        result.success(action)
                    }
                    else -> result.notImplemented()
                }
            }
        }

        // Screenshot detection event channel
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, SCREENSHOT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    val status = ScreenshotMonitorService.getMediaPermissionStatus(this@MainActivity)
                    Log.d(TAG, "EventChannel onListen; permission=$status monitorEnabled=${ScreenshotMonitorService.isMonitorEnabled(this@MainActivity)}")
                    eventSink = events
                    ScreenshotMonitorService.setLiveListener { payload ->
                        emitScreenshotPayload(payload)
                    }
                    ensureUniversalMonitorRunningIfEnabled()
                    drainAndEmitPendingScreenshots()
                }

                override fun onCancel(arguments: Any?) {
                    Log.d(TAG, "EventChannel onCancel")
                    eventSink = null
                    ScreenshotMonitorService.setLiveListener(null)
                }
            })
    }

    override fun onResume() {
        super.onResume()
        ScreenshotMonitorService.isAppResumed = true
        flutterEngine?.let { attachOverlayBridgeToCachedEngine(it) }
        ensureUniversalMonitorRunningIfEnabled()
        if (eventSink != null) {
            drainAndEmitPendingScreenshots()
        }
    }

    private fun attachOverlayBridgeToCachedEngine(mainEngine: FlutterEngine) {
        val overlayEngine = FlutterEngineCache.getInstance().get(OVERLAY_CACHED_ENGINE_TAG)
            ?: return
        if (overlayEngine === mainEngine || attachedOverlayEngine === overlayEngine) return
        attachedOverlayEngine = overlayEngine
        MethodChannel(overlayEngine.dartExecutor.binaryMessenger, OVERLAY_BRIDGE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openCapture" -> {
                        val type = call.argument<String>("type")?.trim().orEmpty()
                        val text = call.argument<String>("text")?.trim().orEmpty()
                        val ok = launchCaptureFromOverlay(type, text)
                        result.success(ok)
                    }
                    "openMemory" -> {
                        val memoryId = call.argument<String>("memoryId")?.trim().orEmpty()
                        result.success(launchMemoryFromOverlay(memoryId))
                    }
                    "openUrl" -> {
                        val rawUrl = call.argument<String>("url")?.trim().orEmpty()
                        result.success(launchUrlFromOverlay(rawUrl))
                    }
                    "openRecallWithHistory" -> {
                        val messages = call.argument<List<Map<String, Any?>>>("messages")
                            ?: emptyList()
                        val draft = call.argument<String>("draft")?.trim().orEmpty()
                        val payload = mapOf<String, Any?>(
                            "event" to "recall_history",
                            "messages" to messages,
                            "draft" to draft,
                        )
                        pendingRecallHistory = payload
                        mainHandler.post {
                            val bridge = mainOverlayBridgeChannel
                            if (bridge != null) {
                                pendingRecallHistory = null
                                bridge.invokeMethod("onOverlayEvent", payload)
                            }
                        }
                        result.success(launchCaptureFromOverlay("recall", ""))
                    }
                    "notifyMemorySaved" -> {
                        mainHandler.post {
                            mainOverlayBridgeChannel?.invokeMethod(
                                "onOverlayEvent",
                                mapOf("event" to "memory_saved"),
                            )
                        }
                        result.success(true)
                    }
                    "notifyBubbleClosed" -> {
                        mainHandler.post {
                            mainOverlayBridgeChannel?.invokeMethod(
                                "onOverlayEvent",
                                mapOf("event" to "close_bubble"),
                            )
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        Log.d(TAG, "Attached overlay bridge to cached engine")
    }

    private fun launchCaptureFromOverlay(type: String, text: String): Boolean {
        return try {
            val uriBuilder = Uri.Builder()
                .scheme("memorybox")
                .authority("capture")
                .appendQueryParameter("type", if (type.isEmpty()) "open_app" else type)
            if (text.isNotEmpty()) {
                uriBuilder.appendQueryParameter("text", text)
            }
            val uri = uriBuilder.build()
            val intent = Intent(applicationContext, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                data = uri
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP
                )
            }
            Log.d(TAG, "Launching capture from overlay: $uri")
            applicationContext.startActivity(intent)
            true
        } catch (e: Exception) {
            Log.e(TAG, "Failed to launch capture from overlay", e)
            false
        }
    }

    private fun launchMemoryFromOverlay(memoryId: String): Boolean {
        if (memoryId.isEmpty()) return false
        return try {
            val intent = Intent(applicationContext, MainActivity::class.java).apply {
                action = Intent.ACTION_MAIN
                addCategory(Intent.CATEGORY_LAUNCHER)
                putExtra("open_memory_id", memoryId)
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP
                )
            }
            applicationContext.startActivity(intent)
            true
        } catch (e: Exception) {
            Log.e(TAG, "Failed to open memory from overlay", e)
            false
        }
    }

    private fun launchUrlFromOverlay(rawUrl: String): Boolean {
        if (rawUrl.isEmpty()) return false
        return try {
            val normalized = if (rawUrl.startsWith("http://") || rawUrl.startsWith("https://")) {
                rawUrl
            } else {
                "https://$rawUrl"
            }
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(normalized)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            applicationContext.startActivity(intent)
            true
        } catch (e: Exception) {
            Log.e(TAG, "Failed to open URL from overlay", e)
            false
        }
    }

    override fun onPause() {
        ScreenshotMonitorService.isAppResumed = false
        super.onPause()
    }

    private fun ensureUniversalMonitorRunningIfEnabled() {
        if (ScreenshotMonitorService.isMonitorEnabled(this) &&
            ScreenshotMonitorService.hasFullMediaPermission(this) &&
            !ScreenshotMonitorService.isRunning
        ) {
            ScreenshotMonitorService.startService(this)
        }
    }

    private fun captureScreenshotFromIntent(intent: Intent?) {
        val payload = ScreenshotMonitorService.payloadFromIntent(intent) ?: return
        Log.d(TAG, "Captured screenshot payload from launch intent: ${payload["name"]}")
        ScreenshotMonitorService.enqueuePendingScreenshot(this, payload)
    }

    private fun captureLaunchActionFromIntent(intent: Intent?) {
        if (intent == null) return
        val reminderMemoryId = intent.getStringExtra("open_memory_id")?.trim().orEmpty()
        if (reminderMemoryId.isNotEmpty()) {
            pendingLaunchAction = mapOf(
                "action" to "open_memory",
                "memoryId" to reminderMemoryId,
            )
            return
        }
        val uri = intent.data ?: return
        if (uri.scheme == "memorybox" && uri.host == "capture") {
            val rawType = uri.getQueryParameter("type")?.trim()?.lowercase().orEmpty()
            val normalizedType = when (rawType) {
                "image", "screenshot" -> "photo"
                else -> rawType
            }
            if (normalizedType == "text" ||
                normalizedType == "voice" ||
                normalizedType == "photo" ||
                normalizedType == "voice_assistant" ||
                normalizedType == "recall" ||
                normalizedType == "open_app"
            ) {
                val payload = mutableMapOf(
                    "action" to "capture",
                    "type" to normalizedType,
                )
                val noteText = uri.getQueryParameter("text")?.trim().orEmpty()
                if (noteText.isNotEmpty()) {
                    payload["text"] = noteText
                }
                pendingLaunchAction = payload
            }
        } else if (uri.scheme == "memorybox" && uri.host == "open") {
            // Backward compatibility for any legacy shortcut using memorybox://open?action=...
            val legacy = uri.getQueryParameter("action")?.trim()?.lowercase().orEmpty()
            val mappedType = when (legacy) {
                "open_text" -> "text"
                "open_voice" -> "voice"
                "open_photo", "open_image", "open_screenshot" -> "photo"
                "open_voice_assistant" -> "voice_assistant"
                "open_recall" -> "recall"
                "open_app" -> "open_app"
                else -> ""
            }
            if (mappedType.isNotEmpty()) {
                pendingLaunchAction = mapOf(
                    "action" to "capture",
                    "type" to mappedType,
                )
            }
        }
    }

    private fun deliverPendingLaunchAction() {
        val action = pendingLaunchAction ?: return
        val channel = widgetActionsChannel ?: return
        pendingLaunchAction = null
        mainHandler.post {
            channel.invokeMethod("onLaunchAction", action)
        }
    }

    private fun requestLocationPermission(result: MethodChannel.Result) {
        if (LocationContextHelper.hasPermission(this)) {
            result.success(true)
            return
        }
        pendingLocationPermissionResult?.success(false)
        pendingLocationPermissionResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(
                Manifest.permission.ACCESS_COARSE_LOCATION,
                Manifest.permission.ACCESS_FINE_LOCATION,
            ),
            LOCATION_PERMISSION_REQUEST_CODE,
        )
    }

    private fun drainAndEmitPendingScreenshots() {
        val sink = eventSink ?: return
        val items = ScreenshotMonitorService.drainPendingScreenshots(this)
        for (item in items) {
            val path = item["path"] as? String ?: continue
            if (isRecentlyDelivered(path)) continue
            mainHandler.post {
                Log.d(TAG, "Emitting queued screenshot to Flutter: ${item["name"]}")
                sink.success(item)
            }
        }
    }

    private fun emitScreenshotPayload(payload: Map<String, Any>) {
        val sink = eventSink ?: run {
            ScreenshotMonitorService.enqueuePendingScreenshot(this, payload)
            return
        }
        val path = payload["path"] as? String ?: return
        if (isRecentlyDelivered(path)) return
        mainHandler.post {
            sink.success(payload)
        }
    }

    private fun isRecentlyDelivered(path: String): Boolean {
        if (recentlyDeliveredPaths.contains(path)) return true
        recentlyDeliveredPaths.add(path)
        while (recentlyDeliveredPaths.size > 30) {
            val it = recentlyDeliveredPaths.iterator()
            if (it.hasNext()) {
                it.next()
                it.remove()
            } else {
                break
            }
        }
        return false
    }

    private fun hasNotificationPermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS
            ) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (hasNotificationPermission() || Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(true)
            return
        }
        pendingNotificationPermissionResult?.success(false)
        pendingNotificationPermissionResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            NOTIFICATION_PERMISSION_REQUEST_CODE
        )
    }

    private fun openOverlayPermissionSettings() {
        try {
            val intent = Intent(
                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                Uri.parse("package:$packageName")
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to open overlay permission settings", e)
        }
    }

    private fun requestMediaPermission(result: MethodChannel.Result) {
        val currentStatus = ScreenshotMonitorService.getMediaPermissionStatus(this)
        if (currentStatus == "granted") {
            Log.d(TAG, "requestMediaPermission: already granted")
            ensureUniversalMonitorRunningIfEnabled()
            result.success("granted")
            return
        }

        pendingMediaPermissionResult?.let {
            Log.w(TAG, "Replacing stale pendingMediaPermissionResult")
            it.success("cancelled")
        }
        pendingMediaPermissionResult = result

        val permissions = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            arrayOf(
                Manifest.permission.READ_MEDIA_IMAGES,
                Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED
            )
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            arrayOf(Manifest.permission.READ_MEDIA_IMAGES)
        } else {
            arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE)
        }

        Log.d(TAG, "Requesting media permissions: ${permissions.joinToString()}")
        ActivityCompat.requestPermissions(this, permissions, MEDIA_PERMISSION_REQUEST_CODE)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        when (requestCode) {
            MEDIA_PERMISSION_REQUEST_CODE -> {
                val status = ScreenshotMonitorService.getMediaPermissionStatus(this)
                Log.d(
                    TAG,
                    "onRequestPermissionsResult(media): permissions=${permissions.joinToString()} " +
                        "results=${grantResults.joinToString()} status=$status"
                )
                if (status == "granted") {
                    ensureUniversalMonitorRunningIfEnabled()
                }
                val callback = pendingMediaPermissionResult
                pendingMediaPermissionResult = null
                callback?.success(status)
            }
            NOTIFICATION_PERMISSION_REQUEST_CODE -> {
                val granted = hasNotificationPermission()
                Log.d(TAG, "onRequestPermissionsResult(notifications): granted=$granted")
                val callback = pendingNotificationPermissionResult
                pendingNotificationPermissionResult = null
                callback?.success(granted)
            }
            LOCATION_PERMISSION_REQUEST_CODE -> {
                val granted = LocationContextHelper.hasPermission(this)
                Log.d(TAG, "onRequestPermissionsResult(location): granted=$granted")
                val callback = pendingLocationPermissionResult
                pendingLocationPermissionResult = null
                callback?.success(granted)
            }
        }
    }

    private fun openBackupFilePicker(result: MethodChannel.Result) {
        if (pendingBackupPickerResult != null) {
            result.error("BUSY", "File picker is already open.", null)
            return
        }
        pendingBackupPickerResult = result
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                putExtra(
                    Intent.EXTRA_MIME_TYPES,
                    arrayOf(
                        "application/zip",
                        "application/x-zip-compressed",
                        "application/json",
                        "text/plain",
                        "application/octet-stream",
                    ),
                )
            }
            @Suppress("DEPRECATION")
            startActivityForResult(intent, PICK_BACKUP_REQUEST_CODE)
        } catch (e: Exception) {
            val callback = pendingBackupPickerResult
            pendingBackupPickerResult = null
            callback?.error("PICKER_FAILED", e.message, null)
        }
    }

    private fun resolveDisplayName(uri: Uri): String {
        return try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (idx >= 0) cursor.getString(idx) else null
                    } else null
                } ?: "backup"
        } catch (_: Exception) {
            "backup"
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK_BACKUP_REQUEST_CODE) return

        val callback = pendingBackupPickerResult
        pendingBackupPickerResult = null
        if (callback == null) return

        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            callback.success(null)
            return
        }

        Thread {
            try {
                val displayName = resolveDisplayName(uri)
                val lower = displayName.lowercase()
                val ext = when {
                    lower.endsWith(".zip") -> ".zip"
                    lower.endsWith(".json") -> ".json"
                    else -> ""
                }
                val tempFile = File(cacheDir, "import_backup_${System.currentTimeMillis()}$ext")
                val input = contentResolver.openInputStream(uri)
                    ?: throw IllegalStateException("Could not open selected file.")
                input.use { src ->
                    tempFile.outputStream().use { dst ->
                        src.copyTo(dst)
                    }
                }
                mainHandler.post { callback.success(tempFile.absolutePath) }
            } catch (e: Exception) {
                mainHandler.post { callback.error("READ_FAILED", e.message, null) }
            }
        }.start()
    }

    private fun bringToForeground() {
        Log.d(TAG, "bringToForeground called")
        val intent = Intent(this, MainActivity::class.java).apply {
            action = Intent.ACTION_MAIN
            addCategory(Intent.CATEGORY_LAUNCHER)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        startActivity(intent)
    }

    override fun onDestroy() {
        ScreenshotMonitorService.setLiveListener(null)
        ScreenshotMonitorService.isAppResumed = false
        pendingMediaPermissionResult?.success("cancelled")
        pendingMediaPermissionResult = null
        pendingNotificationPermissionResult?.success(false)
        pendingNotificationPermissionResult = null
        pendingLocationPermissionResult?.success(false)
        pendingLocationPermissionResult = null
        pendingBackupPickerResult?.success(null)
        pendingBackupPickerResult = null
        super.onDestroy()
    }
}
