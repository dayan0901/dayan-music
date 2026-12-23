package com.gokadzev.musify

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.widget.RemoteViews

/** Home screen widget with the current song and its controls. */
class PlayerWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        // After a restart of the phone the last song is shown, but not playing.
        manager.updateAppWidget(ids, buildViews(context))
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action != ACTION) return
        if (NativeBridge.isRunning) {
            NativeBridge.sendWidgetAction(intent.getStringExtra(EXTRA_COMMAND) ?: return)
        } else {
            // The player was closed. From now on the buttons open the app.
            refresh(context)
        }
    }

    companion object {
        private const val ACTION = "com.gokadzev.musify.WIDGET_ACTION"
        private const val EXTRA_COMMAND = "command"
        private const val COVER_SIZE = 256

        private fun preferences(context: Context) =
            context.getSharedPreferences("player_widget", Context.MODE_PRIVATE)

        fun save(
            context: Context,
            title: String,
            artist: String,
            isPlaying: Boolean,
            coverPath: String?,
        ) {
            preferences(context).edit()
                .putString("title", title)
                .putString("artist", artist)
                .putBoolean("isPlaying", isPlaying)
                .putString("coverPath", coverPath)
                .apply()
            refresh(context)
        }

        private fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context) ?: return
            val ids = manager.getAppWidgetIds(ComponentName(context, PlayerWidget::class.java))
            if (ids.isNotEmpty()) manager.updateAppWidget(ids, buildViews(context))
        }

        private fun buildViews(context: Context): RemoteViews {
            val state = preferences(context)
            val isPlaying = NativeBridge.isRunning && state.getBoolean("isPlaying", false)
            val openApp = PendingIntent.getActivity(
                context,
                0,
                Intent(context, MainActivity::class.java)
                    .setAction(Intent.ACTION_MAIN)
                    .addCategory(Intent.CATEGORY_LAUNCHER)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )

            return RemoteViews(context.packageName, R.layout.player_widget).apply {
                setTextViewText(
                    R.id.widget_title,
                    state.getString("title", null) ?: context.getString(R.string.widget_empty),
                )
                setTextViewText(R.id.widget_artist, state.getString("artist", "").orEmpty())
                val cover = state.getString("coverPath", null)?.let(::loadCover)
                if (cover != null) {
                    setImageViewBitmap(R.id.widget_cover, cover)
                } else {
                    setImageViewResource(R.id.widget_cover, R.mipmap.ic_launcher)
                }
                setImageViewResource(
                    R.id.widget_toggle,
                    if (isPlaying) {
                        R.drawable.audio_service_pause
                    } else {
                        R.drawable.audio_service_play_arrow
                    },
                )

                setOnClickPendingIntent(R.id.widget_root, openApp)
                for ((index, button) in listOf(
                    R.id.widget_previous to "previous",
                    R.id.widget_toggle to "toggle",
                    R.id.widget_next to "next",
                ).withIndex()) {
                    val (view, command) = button
                    val intent = if (!NativeBridge.isRunning) {
                        openApp
                    } else {
                        PendingIntent.getBroadcast(
                            context,
                            index + 1,
                            Intent(context, PlayerWidget::class.java)
                                .setAction(ACTION)
                                .putExtra(EXTRA_COMMAND, command),
                            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                        )
                    }
                    setOnClickPendingIntent(view, intent)
                }
            }
        }

        /** Loads a small copy, as widgets may only hold little image data. */
        private fun loadCover(path: String): Bitmap? {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, bounds)
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

            var sample = 1
            while (minOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= COVER_SIZE) sample *= 2
            val image = BitmapFactory.decodeFile(
                path,
                BitmapFactory.Options().apply { inSampleSize = sample },
            ) ?: return null
            val side = minOf(image.width, image.height)
            val square = Bitmap.createBitmap(
                image,
                (image.width - side) / 2,
                (image.height - side) / 2,
                side,
                side,
            )
            return Bitmap.createScaledBitmap(square, COVER_SIZE, COVER_SIZE, true)
        }
    }
}
