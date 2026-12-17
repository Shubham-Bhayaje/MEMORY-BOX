package com.memorybox.memorybox

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.database.sqlite.SQLiteDatabase
import android.net.Uri
import android.widget.RemoteViews

class MemoryBoxWidgetProvider : AppWidgetProvider() {
    companion object {
        private const val DB_NAME = "memory_box.db"

        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, MemoryBoxWidgetProvider::class.java),
            )
            if (ids.isNotEmpty()) {
                val provider = MemoryBoxWidgetProvider()
                for (id in ids) {
                    updateAppWidget(context, manager, id)
                }
                provider.hashCode()
            }
        }

        private fun updateAppWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
        ) {
            val views = RemoteViews(context.packageName, R.layout.memory_box_widget)
            val latest = queryLatestMemory(context)

            views.setTextViewText(R.id.widget_recent_label, latest.first)
            views.setTextViewText(R.id.widget_recent_title, latest.second)

            views.setOnClickPendingIntent(
                R.id.widget_root,
                buildLaunchIntent(context, "memorybox://open", 5100 + appWidgetId),
            )
            views.setOnClickPendingIntent(
                R.id.widget_btn_note,
                buildLaunchIntent(context, "memorybox://capture?type=text", 5200 + appWidgetId),
            )
            views.setOnClickPendingIntent(
                R.id.widget_btn_voice,
                buildLaunchIntent(context, "memorybox://capture?type=voice", 5300 + appWidgetId),
            )

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }

        private fun buildLaunchIntent(
            context: Context,
            uriString: String,
            requestCode: Int,
        ): PendingIntent {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(uriString), context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            return PendingIntent.getActivity(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun queryLatestMemory(context: Context): Pair<String, String> {
            val dbFile = context.getDatabasePath(DB_NAME)
            if (!dbFile.exists()) {
                return "RECENT MEMORY" to "Tap Note or Voice to capture"
            }

            return try {
                SQLiteDatabase.openDatabase(
                    dbFile.absolutePath,
                    null,
                    SQLiteDatabase.OPEN_READONLY,
                ).use { db ->
                    db.rawQuery(
                        """
                        SELECT type, title, content FROM memories
                        ORDER BY is_pinned DESC, created_at DESC
                        LIMIT 1
                        """.trimIndent(),
                        null,
                    ).use { cursor ->
                        if (cursor.moveToFirst()) {
                            val type = cursor.getString(0)?.uppercase().orEmpty()
                            val title = cursor.getString(1)?.trim().orEmpty()
                            val content = cursor.getString(2)?.trim().orEmpty()
                            val display = when {
                                title.isNotEmpty() -> title
                                content.isNotEmpty() -> content.take(60)
                                else -> "Saved memory"
                            }
                            val label = if (type.isNotEmpty()) {
                                val nice = type.lowercase().replaceFirstChar { it.uppercase() }
                                "Latest $nice"
                            } else {
                                "Latest memory"
                            }
                            label to display
                        } else {
                            "Recent memory" to "Tap Note or Voice to capture"
                        }
                    }
                }
            } catch (_: Exception) {
                "RECENT MEMORY" to "Open Memory Box to view"
            }
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (appWidgetId in appWidgetIds) {
            updateAppWidget(context, appWidgetManager, appWidgetId)
        }
    }
}
