package com.lune.music

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.widget.RemoteViews

/**
 * Home-screen widget showing the current track with previous / play-pause /
 * next controls. Supports three layouts (classic, cover, minimal), resizable
 * launcher cells and a configurable control scale. State is stored in shared
 * preferences by [LuneMediaSession].
 */
open class LuneWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        val ctx = context.applicationContext
        for (id in appWidgetIds) {
            updateWidget(ctx, appWidgetManager, id)
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle?
    ) {
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
        updateWidget(context.applicationContext, appWidgetManager, appWidgetId)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            ACTION_WIDGET_TOGGLE -> LuneMediaSession.dispatch(context, "toggle")
            ACTION_WIDGET_NEXT -> LuneMediaSession.dispatch(context, "next")
            ACTION_WIDGET_PREVIOUS -> LuneMediaSession.dispatch(context, "previous")
            else -> {}
        }
    }

    companion object {
        private const val TAG = "LuneWidget"

        const val ACTION_WIDGET_TOGGLE = "com.lune.music.widget.TOGGLE"
        const val ACTION_WIDGET_NEXT = "com.lune.music.widget.NEXT"
        const val ACTION_WIDGET_PREVIOUS = "com.lune.music.widget.PREVIOUS"

        const val PREFS = "lune_widget"
        const val PREF_HAS_TRACK = "hasTrack"
        const val PREF_TITLE = "title"
        const val PREF_ARTIST = "artist"
        const val PREF_PLAYING = "playing"
        const val PREF_ARTWORK = "artwork"
        const val PREF_ACCENT = "accent"
        const val PREF_FAVORITE = "favorite"
        const val PREF_STYLE = "style"
        const val PREF_CONTROL_SCALE = "controlScale"

        private val providerClasses = listOf(
            LuneWidgetProvider::class.java,
            LuneWidgetCoverProvider::class.java,
            LuneWidgetMinimalProvider::class.java
        )

        private var cachedArtworkPath: String? = null
        private var cachedArtwork: Bitmap? = null

        /** Refreshes every placed widget from the latest saved state. */
        fun updateAll(context: Context) {
            val ctx = context.applicationContext
            val manager = AppWidgetManager.getInstance(ctx) ?: return
            for (clazz in providerClasses) {
                val ids = manager.getAppWidgetIds(ComponentName(ctx, clazz))
                if (ids.isEmpty()) continue
                for (id in ids) {
                    updateWidget(ctx, manager, id)
                }
            }
        }

        /** Asks the launcher to pin a widget of [style] at [widthCells]x[heightCells].
         *  Returns `requested`, `launcher_unsupported` or `unavailable`. */
        fun requestPin(context: Context, style: String, widthCells: Int, heightCells: Int): String {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return "launcher_unsupported"
            return try {
                val ctx = context.applicationContext
                val manager = AppWidgetManager.getInstance(ctx) ?: return "unavailable"
                if (!manager.isRequestPinAppWidgetSupported) return "launcher_unsupported"
                val provider = ComponentName(ctx, providerFor(style))
                // Launcher cells are typically ~70dp; subtract widget margins.
                val widthDp = (widthCells * 70 - 30).coerceIn(110, 480)
                val heightDp = (heightCells * 70 - 30).coerceIn(72, 320)
                val options = Bundle().apply {
                    putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, widthDp)
                    putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, widthDp)
                    putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, heightDp)
                    putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, heightDp)
                }
                val ok = manager.requestPinAppWidget(provider, options, null)
                if (ok) "requested" else "launcher_unsupported"
            } catch (e: Throwable) {
                Log.w(TAG, "requestPinAppWidget failed", e)
                "unavailable"
            }
        }

        private fun providerFor(style: String): Class<out AppWidgetProvider> = when (style) {
            "cover" -> LuneWidgetCoverProvider::class.java
            "minimal" -> LuneWidgetMinimalProvider::class.java
            else -> LuneWidgetProvider::class.java
        }

        private fun layoutFor(style: String): Int = when (style) {
            "cover" -> R.layout.lune_widget_cover
            "minimal" -> R.layout.lune_widget_minimal
            else -> R.layout.lune_widget
        }

        private fun updateWidget(ctx: Context, manager: AppWidgetManager, widgetId: Int) {
            val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val hasTrack = prefs.getBoolean(PREF_HAS_TRACK, false)
            val title = prefs.getString(PREF_TITLE, "") ?: ""
            val artist = prefs.getString(PREF_ARTIST, "") ?: ""
            val playing = prefs.getBoolean(PREF_PLAYING, false)
            val artworkPath = prefs.getString(PREF_ARTWORK, "") ?: ""
            val accent = prefs.getInt(PREF_ACCENT, 0xFF8B5CF6.toInt())
            val favorite = prefs.getBoolean(PREF_FAVORITE, false)
            val style = prefs.getString(PREF_STYLE, "classic") ?: "classic"
            val scale = prefs.getFloat(PREF_CONTROL_SCALE, 1.0f)

            val views = RemoteViews(ctx.packageName, layoutFor(style))
            val displayTitle = if (hasTrack && title.isNotEmpty()) title else "LuneMusic"
            val displayArtist = if (hasTrack) artist.ifEmpty { "未知歌手" } else "点击打开，开始播放"
            views.setTextViewText(R.id.widget_title, displayTitle)
            views.setTextViewText(R.id.widget_artist, displayArtist)
            views.setTextViewText(
                R.id.widget_badge,
                when {
                    hasTrack && playing && favorite -> "♥ 正在播放"
                    hasTrack && playing -> "正在播放 · LUNE"
                    else -> "LUNE"
                }
            )
            views.setImageViewResource(
                R.id.widget_play_icon,
                if (playing) R.drawable.ic_widget_pause else R.drawable.ic_widget_play
            )
            views.setInt(R.id.widget_play_bg, "setColorFilter", accent)
            if (style == "classic") {
                views.setInt(R.id.widget_accent_bar, "setColorFilter", accent)
            }

            // Adjust the visual size of the controls without relying on
            // API-specific RemoteViews layout actions.
            val iconPad = ((7 - (scale - 1.0f) * 9) * ctx.resources.displayMetrics.density).toInt().coerceAtLeast(0)
            views.setViewPadding(R.id.widget_prev, iconPad, iconPad, iconPad, iconPad)
            views.setViewPadding(R.id.widget_next, iconPad, iconPad, iconPad, iconPad)
            val playPad = ((2 - (scale - 1.0f) * 3) * ctx.resources.displayMetrics.density).toInt().coerceAtLeast(0)
            views.setViewPadding(R.id.widget_play_icon, playPad, playPad, playPad, playPad)

            val artwork = loadArtwork(artworkPath)
            if (artwork != null) {
                views.setImageViewBitmap(R.id.widget_artwork, artwork)
            } else {
                views.setImageViewResource(R.id.widget_artwork, R.drawable.launch_logo)
            }

            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)

            views.setOnClickPendingIntent(
                R.id.widget_play_container,
                actionIntent(ctx, ACTION_WIDGET_TOGGLE, 22, flags)
            )
            views.setOnClickPendingIntent(
                R.id.widget_next,
                actionIntent(ctx, ACTION_WIDGET_NEXT, 23, flags)
            )
            views.setOnClickPendingIntent(
                R.id.widget_prev,
                actionIntent(ctx, ACTION_WIDGET_PREVIOUS, 21, flags)
            )

            val openIntent = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)
            if (openIntent != null) {
                openIntent.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                views.setOnClickPendingIntent(
                    R.id.widget_root,
                    PendingIntent.getActivity(ctx, 30, openIntent, flags)
                )
            }

            try {
                manager.updateAppWidget(widgetId, views)
            } catch (e: Throwable) {
                Log.w(TAG, "updateAppWidget failed", e)
            }
        }

        private fun actionIntent(ctx: Context, action: String, requestCode: Int, flags: Int): PendingIntent {
            val intent = Intent(ctx, LuneWidgetProvider::class.java).apply { this.action = action }
            return PendingIntent.getBroadcast(ctx, requestCode, intent, flags)
        }

        private fun loadArtwork(path: String): Bitmap? {
            if (path.isEmpty()) {
                cachedArtworkPath = null
                cachedArtwork = null
                return null
            }
            if (path == cachedArtworkPath) return cachedArtwork
            val bitmap = try {
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFile(path, bounds)
                if (bounds.outWidth <= 0 || bounds.outHeight <= 0) {
                    null
                } else {
                    var sample = 1
                    while (bounds.outWidth / sample > 320 || bounds.outHeight / sample > 320) {
                        sample *= 2
                    }
                    BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
                }
            } catch (e: Throwable) {
                null
            }
            cachedArtworkPath = path
            cachedArtwork = bitmap
            return bitmap
        }
    }
}
