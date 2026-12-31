package com.lune.music

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.Typeface
import android.graphics.drawable.Icon
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * Keeps a framework [MediaSession] alive for the currently playing track so
 * Android shows media controls in the notification shade, on the lock screen
 * and on Bluetooth / headset controls, and mirrors the same state to the
 * home-screen widget.
 *
 * Only framework APIs are used (no androidx.media dependency) so the module
 * builds with the template's existing Gradle setup.
 */
object LuneMediaSession {
    private const val TAG = "LuneMediaSession"
    private const val CHANNEL_ID = "lune_playback"
    const val NOTIFICATION_ID = 0x4C55

    const val EXTRA_COMMAND = "lune_command"

    const val ACTION_TOGGLE = "com.lune.music.action.TOGGLE"
    const val ACTION_NEXT = "com.lune.music.action.NEXT"
    const val ACTION_PREVIOUS = "com.lune.music.action.PREVIOUS"
    const val ACTION_CLOSE = "com.lune.music.action.CLOSE"
    const val ACTION_FAVORITE = "com.lune.music.action.FAVORITE"
    const val ACTION_LYRIC = "com.lune.music.action.LYRIC"

    private data class NowPlaying(
        var hasTrack: Boolean = false,
        var title: String = "",
        var artist: String = "",
        var album: String = "",
        var queue: List<Triple<String, String, String>> = emptyList(),
        var queueIndex: Int = 0,
        var artworkPath: String = "",
        var artworkUrl: String = "",
        var artworkFile: String = "",
        var isPlaying: Boolean = false,
        var positionMs: Long = 0L,
        var durationMs: Long = 0L,
        var accentColor: Int = 0xFF8B5CF6.toInt(),
        var isFavorite: Boolean = false,
        var keepAlive: Boolean = false,
        var desktopLyricEnabled: Boolean = false,
        var atomicIsland: Boolean = false,
        var widgetStyle: String = "classic",
        var widgetControlScale: Float = 1.0f
    )

    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()

    private var appContext: Context? = null
    private var channel: MethodChannel? = null
    private var flutterReady = false
    private var pendingCommand: String? = null
    private var session: MediaSession? = null
    private var nowPlaying = NowPlaying()
    private var artworkBitmap: Bitmap? = null
    private var artworkKey: String? = null
    private var artworkToken = 0
    private var widgetSignature: String? = null

    // ------------------------------------------------------------ Channel

    fun attach(methodChannel: MethodChannel, context: Context) {
        channel = methodChannel
        flutterReady = false
        appContext = context.applicationContext
    }

    fun onFlutterReady() {
        flutterReady = true
        val cmd = pendingCommand ?: return
        pendingCommand = null
        sendToFlutter(cmd)
    }

    /** Called when a command arrives from the widget / notification while the
     *  Flutter engine may not be ready yet. */
    fun deliver(command: String) {
        if (flutterReady && channel != null) {
            sendToFlutter(command)
        } else {
            pendingCommand = command
        }
    }

    private fun sendToFlutter(command: String) {
        val ch = channel
        if (ch == null) {
            pendingCommand = command
            return
        }
        mainHandler.post {
            try {
                ch.invokeMethod("command", command)
            } catch (e: Throwable) {
                Log.w(TAG, "invokeMethod failed", e)
                pendingCommand = command
            }
        }
    }

    /** Dispatches a transport command triggered outside Flutter (widget button
     *  or notification action). Opens the UI only when the engine is not alive. */
    fun dispatch(context: Context, command: String) {
        if (flutterReady && channel != null) {
            sendToFlutter(command)
            return
        }
        pendingCommand = command
        val ctx = context.applicationContext
        val intent = Intent(ctx, MainActivity::class.java).apply {
            action = Intent.ACTION_MAIN
            addCategory(Intent.CATEGORY_LAUNCHER)
            putExtra(EXTRA_COMMAND, command)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        try {
            ctx.startActivity(intent)
        } catch (e: Throwable) {
            Log.w(TAG, "Unable to open Lune from widget", e)
        }
    }

    // ------------------------------------------------------------- Update

    fun update(context: Context, args: Map<String, Any?>) {
        val ctx = context.applicationContext
        appContext = ctx
        val st = nowPlaying
        st.hasTrack = true
        st.title = args["title"] as? String ?: ""
        st.artist = args["artist"] as? String ?: ""
        st.album = args["album"] as? String ?: ""
        val rawQueue = args["queue"] as? List<*>
        st.queue = rawQueue?.mapNotNull { item ->
            val map = item as? Map<*, *> ?: return@mapNotNull null
            val id = map["id"]?.toString() ?: ""
            val title = map["title"]?.toString() ?: ""
            if (title.isEmpty()) null else Triple(id, title, map["artist"]?.toString() ?: "")
        } ?: emptyList()
        st.queueIndex = ((args["queueIndex"] as? Number)?.toInt() ?: 0).coerceAtLeast(0)
        st.artworkPath = args["artworkPath"] as? String ?: ""
        st.artworkUrl = args["artworkUrl"] as? String ?: ""
        st.isPlaying = args["isPlaying"] == true
        st.positionMs = (args["positionMs"] as? Number)?.toLong() ?: 0L
        st.durationMs = (args["durationMs"] as? Number)?.toLong() ?: 0L
        st.accentColor = (args["accentColor"] as? Number)?.toInt() ?: 0xFF8B5CF6.toInt()
        st.isFavorite = args["isFavorite"] == true
        st.keepAlive = args["keepAlive"] == true
        st.desktopLyricEnabled = args["desktopLyricEnabled"] == true
        st.atomicIsland = args["atomicIsland"] == true
        st.widgetStyle = args["widgetStyle"] as? String ?: "classic"
        st.widgetControlScale = (args["widgetControlScale"] as? Number)?.toFloat() ?: 1.0f

        val key = when {
            st.artworkPath.isNotEmpty() -> "file:${st.artworkPath}"
            st.artworkUrl.isNotEmpty() -> "url:${st.artworkUrl}"
            else -> ""
        }
        if (key != artworkKey) {
            artworkKey = key
            artworkBitmap = null
            st.artworkFile = ""
            if (key.isNotEmpty()) {
                startArtworkLoad(ctx, st.artworkPath, st.artworkUrl)
            }
        }

        try {
            ensureSession(ctx)
            updateSessionState()
        } catch (e: Throwable) {
            Log.w(TAG, "update session failed", e)
        }
        showNotification(ctx)
        refreshWidget(ctx)
        LunePlaybackService.setForeground(ctx, true, st.isPlaying || st.keepAlive)
    }

    fun clear(context: Context) {
        val ctx = context.applicationContext
        appContext = ctx
        artworkToken++
        artworkBitmap = null
        artworkKey = null
        nowPlaying = NowPlaying()
        widgetSignature = null
        try {
            val manager = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            manager?.cancel(NOTIFICATION_ID)
        } catch (_: Throwable) {
        }
        try {
            session?.setActive(false)
            session?.release()
        } catch (_: Throwable) {
        }
        session = null
        refreshWidget(ctx)
        LunePlaybackService.setForeground(ctx, false, false)
    }

    // ------------------------------------------------------------- Widget

    private fun refreshWidget(ctx: Context) {
        val st = nowPlaying
        val sig = "${st.hasTrack}|${st.title}|${st.artist}|${st.isPlaying}|${st.artworkFile}|${st.accentColor}|${st.isFavorite}|${st.widgetStyle}|${st.widgetControlScale}"
        if (sig == widgetSignature) return
        widgetSignature = sig
        val prefs = ctx.getSharedPreferences(LuneWidgetProvider.PREFS, Context.MODE_PRIVATE)
        prefs.edit()
            .putBoolean(LuneWidgetProvider.PREF_HAS_TRACK, st.hasTrack)
            .putString(LuneWidgetProvider.PREF_TITLE, st.title)
            .putString(LuneWidgetProvider.PREF_ARTIST, st.artist)
            .putBoolean(LuneWidgetProvider.PREF_PLAYING, st.isPlaying)
            .putString(LuneWidgetProvider.PREF_ARTWORK, st.artworkFile)
            .putInt(LuneWidgetProvider.PREF_ACCENT, st.accentColor)
            .putBoolean(LuneWidgetProvider.PREF_FAVORITE, st.isFavorite)
            .putString(LuneWidgetProvider.PREF_STYLE, st.widgetStyle)
            .putFloat(LuneWidgetProvider.PREF_CONTROL_SCALE, st.widgetControlScale)
            .apply()
        LuneWidgetProvider.updateAll(ctx)
    }

    // ----------------------------------------------------------- Artwork

    private fun startArtworkLoad(ctx: Context, path: String, url: String) {
        val token = ++artworkToken
        val cacheDir = ctx.cacheDir
        try {
            executor.execute {
            var file: File? = null
            if (path.isNotEmpty()) {
                val f = File(path)
                if (f.exists() && f.length() > 0L) file = f
            }
            if (file == null && (url.startsWith("http://") || url.startsWith("https://"))) {
                val out = File(cacheDir, "lune_now_playing.png")
                if (download(url, out)) file = out
            }
            val bmp = file?.let { decodeScaled(it.absolutePath, 512) }
            val resolvedPath = if (bmp != null) file?.absolutePath ?: "" else ""
            mainHandler.post {
                if (token != artworkToken) return@post
                artworkBitmap = bmp
                nowPlaying.artworkFile = resolvedPath
                if (!nowPlaying.hasTrack) return@post
                try {
                    updateSessionState()
                    showNotification(ctx)
                    refreshWidget(ctx)
                } catch (e: Throwable) {
                    Log.w(TAG, "apply artwork failed", e)
                }
            }
        }
        } catch (e: Throwable) {
            Log.w(TAG, "artwork load rejected", e)
        }
    }

    private fun download(url: String, out: File): Boolean {
        var conn: HttpURLConnection? = null
        return try {
            conn = (URL(url).openConnection() as HttpURLConnection).apply {
                connectTimeout = 8000
                readTimeout = 10000
                instanceFollowRedirects = true
                setRequestProperty("User-Agent", "Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36 LuneMusic/5.6")
            }
            conn.inputStream.use { input ->
                out.outputStream().use { output -> input.copyTo(output) }
            }
            out.length() > 0L
        } catch (e: Throwable) {
            try {
                out.delete()
            } catch (_: Throwable) {
            }
            false
        } finally {
            try {
                conn?.disconnect()
            } catch (_: Throwable) {
            }
        }
    }

    private fun decodeScaled(path: String, maxSize: Int): Bitmap? {
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, bounds)
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
            var sample = 1
            while (bounds.outWidth / sample > maxSize || bounds.outHeight / sample > maxSize) {
                sample *= 2
            }
            BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
        } catch (e: Throwable) {
            null
        }
    }

    // ------------------------------------------------------------ Session

    private fun ensureSession(ctx: Context) {
        if (session != null) return
        val created = MediaSession(ctx, "Lune")
        created.setFlags(
            MediaSession.FLAG_HANDLES_MEDIA_BUTTONS or MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS
        )
        try {
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
            created.setSessionActivity(
                PendingIntent.getActivity(
                    ctx,
                    1,
                    Intent(ctx, MainActivity::class.java).apply {
                        action = Intent.ACTION_MAIN
                        addCategory(Intent.CATEGORY_LAUNCHER)
                        setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                    },
                    flags
                )
            )
        } catch (e: Throwable) {
            Log.w(TAG, "setSessionActivity failed", e)
        }
        created.setCallback(object : MediaSession.Callback() {
            override fun onPlay() {
                sendToFlutter("play")
            }

            override fun onPause() {
                sendToFlutter("pause")
            }

            override fun onSkipToNext() {
                sendToFlutter("next")
            }

            override fun onSkipToPrevious() {
                sendToFlutter("previous")
            }

            override fun onSeekTo(pos: Long) {
                sendToFlutter("seek:$pos")
            }

            override fun onStop() {
                sendToFlutter("pause")
            }

            override fun onCustomAction(action: String, extras: Bundle?) {
                when (action) {
                    "favorite" -> sendToFlutter("favorite")
                    "lyric" -> sendToFlutter("lyric")
                }
            }
        })
        session = created
    }

    private fun updateSessionState() {
        val s = session ?: return
        val st = nowPlaying
        val metadataBuilder = MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE, st.title)
            .putString(MediaMetadata.METADATA_KEY_ARTIST, st.artist)
            .putString(MediaMetadata.METADATA_KEY_ALBUM, st.album.ifEmpty { st.artist })
            .putLong(MediaMetadata.METADATA_KEY_DURATION, st.durationMs)
            .apply { artworkBitmap?.let { putBitmap(MediaMetadata.METADATA_KEY_ART, it) } }
        if (st.atomicIsland && st.queue.isNotEmpty()) {
            metadataBuilder
                .putLong(MediaMetadata.METADATA_KEY_TRACK_NUMBER, (st.queueIndex + 1).toLong())
                .putLong(MediaMetadata.METADATA_KEY_NUM_TRACKS, st.queue.size.toLong())
        }
        s.setMetadata(metadataBuilder.build())
        val favAction = PlaybackState.CustomAction.Builder(
            "favorite",
            if (st.isFavorite) "取消喜欢" else "喜欢",
            if (st.isFavorite) R.drawable.ic_notif_fav else R.drawable.ic_notif_fav_off
        ).build()
        val lyricAction = PlaybackState.CustomAction.Builder(
            "lyric",
            if (st.desktopLyricEnabled) "关闭桌面歌词" else "桌面歌词",
            R.drawable.ic_notif_lyric
        ).build()
        val playback = PlaybackState.Builder()
            .setActions(
                PlaybackState.ACTION_PLAY or
                    PlaybackState.ACTION_PAUSE or
                    PlaybackState.ACTION_PLAY_PAUSE or
                    PlaybackState.ACTION_SKIP_TO_NEXT or
                    PlaybackState.ACTION_SKIP_TO_PREVIOUS or
                    PlaybackState.ACTION_SEEK_TO or
                    PlaybackState.ACTION_STOP
            )
            .addCustomAction(favAction)
            .addCustomAction(lyricAction)
            .setState(
                if (st.isPlaying) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                st.positionMs,
                if (st.isPlaying) 1f else 0f
            )
            .apply {
                if (st.atomicIsland && st.queue.isNotEmpty()) {
                    setActiveQueueItemId(st.queueIndex.coerceIn(0, st.queue.size - 1).toLong())
                }
            }
            .build()
        s.setPlaybackState(playback)

        // System island integration: the ROM renders its own live capsule from
        // the media session. Only publish the extended session data (queue,
        // extras) while the user has enabled「原子岛」in settings.
        try {
            if (st.atomicIsland && st.queue.isNotEmpty()) {
                val items = st.queue.mapIndexed { index, (id, title, artist) ->
                    val desc = android.media.MediaDescription.Builder()
                        .setMediaId(if (id.isEmpty()) index.toString() else id)
                        .setTitle(title)
                        .setSubtitle(artist)
                        .build()
                    MediaSession.QueueItem(desc, index.toLong())
                }
                s.setQueue(items)
                val extras = Bundle().apply {
                    putBoolean("lune.atomicIsland", true)
                    putInt("lune.queueIndex", st.queueIndex)
                    putInt("lune.queueSize", st.queue.size)
                }
                s.setExtras(extras)
            } else {
                s.setQueue(null)
                s.setExtras(null)
            }
        } catch (e: Throwable) {
            Log.w(TAG, "publish atomic island extras failed", e)
        }
        s.setActive(true)
    }

    // ------------------------------------------------------- Notification

    private fun ensureChannel(ctx: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "播放控制",
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "显示当前播放歌曲并提供播放控制"
            setShowBadge(false)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            enableVibration(false)
            setSound(null, null)
        }
        manager.createNotificationChannel(channel)
    }

    private fun showNotification(ctx: Context) {
        val st = nowPlaying
        if (!st.hasTrack) return
        val manager = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (ctx.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) !=
                PackageManager.PERMISSION_GRANTED
            ) {
                return
            }
        }
        val notification = buildNotification(ctx) ?: return
        try {
            manager.notify(NOTIFICATION_ID, notification)
        } catch (e: Throwable) {
            Log.w(TAG, "notify failed", e)
        }
    }

    /**
     * Builds the media notification for the current state. Also used by
     * [LunePlaybackService] as the foreground-service notification, so it is
     * safe to call even before POST_NOTIFICATIONS is granted or a track is set.
     */
    fun buildNotification(ctx: Context): Notification? {
        val st = nowPlaying
        ensureChannel(ctx)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)

        val contentIntent = PendingIntent.getActivity(
            ctx,
            0,
            Intent(ctx, MainActivity::class.java).apply {
                action = Intent.ACTION_MAIN
                addCategory(Intent.CATEGORY_LAUNCHER)
                setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            },
            flags
        )

        fun actionIntent(action: String, requestCode: Int): PendingIntent {
            val intent = Intent(ctx, MediaActionReceiver::class.java).apply { this.action = action }
            return PendingIntent.getBroadcast(ctx, requestCode, intent, flags)
        }

        val deleteIntent = actionIntent(ACTION_CLOSE, 10)
        // Order matches the playback card reference: 喜欢、上一首、播放/暂停、下一首、词.
        // 喜欢 is always first (and left-most) so compact-copy phones never drop it.
        val favoriteAction = Notification.Action.Builder(
            if (st.isFavorite) R.drawable.ic_notif_fav else R.drawable.ic_notif_fav_off,
            if (st.isFavorite) "取消喜欢" else "喜欢",
            actionIntent(ACTION_FAVORITE, 4)
        ).build()
        val previousAction = Notification.Action.Builder(
            R.drawable.ic_notif_prev, "上一首", actionIntent(ACTION_PREVIOUS, 1)
        ).build()
        val toggleAction = Notification.Action.Builder(
            if (st.isPlaying) R.drawable.ic_notif_pause else R.drawable.ic_notif_play,
            if (st.isPlaying) "暂停" else "播放",
            actionIntent(ACTION_TOGGLE, 2)
        ).build()
        val nextAction = Notification.Action.Builder(
            R.drawable.ic_notif_next, "下一首", actionIntent(ACTION_NEXT, 3)
        ).build()
        val lyricAction = buildLyricAction(ctx, st, actionIntent(ACTION_LYRIC, 5))

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(ctx, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(ctx)
        }
        builder
            .setSmallIcon(R.drawable.ic_stat_lune)
            .setContentTitle(st.title.ifEmpty { "Lune 音乐" })
            .setContentText(st.artist.ifEmpty { if (st.hasTrack) "未知歌手" else "正在准备播放" })
            .setSubText(if (st.desktopLyricEnabled) "桌面歌词已开启" else null)
            .setContentIntent(contentIntent)
            .setDeleteIntent(deleteIntent)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setOngoing(st.isPlaying)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setColor(st.accentColor)
            .addAction(favoriteAction)
            .addAction(previousAction)
            .addAction(toggleAction)
            .addAction(nextAction)
            .addAction(lyricAction)

        val largeIcon = artworkBitmap ?: fallbackIcon(ctx)
        if (largeIcon != null) builder.setLargeIcon(largeIcon)

        val style = Notification.MediaStyle().setShowActionsInCompactView(0, 1, 2, 3, 4)
        session?.sessionToken?.let { style.setMediaSession(it) }
        builder.setStyle(style)
        return builder.build()
    }

    /** Action for the "词" button: toggles desktop lyrics. Uses a "词" glyph
     *  bitmap on API 23+ to match the playback card reference. */
    private fun buildLyricAction(ctx: Context, st: NowPlaying, intent: PendingIntent): Notification.Action {
        val title = if (st.desktopLyricEnabled) "关闭桌面歌词" else "桌面歌词"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val density = ctx.resources.displayMetrics.density
            val px = (24 * density).toInt().coerceAtLeast(48)
            val bmp = Bitmap.createBitmap(px, px, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bmp)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = 0xFFFFFFFF.toInt()
                textSize = px * 0.74f
                typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
                textAlign = Paint.Align.CENTER
            }
            val text = "词"
            val bounds = Rect()
            paint.getTextBounds(text, 0, text.length, bounds)
            canvas.drawText(text, px / 2f, px / 2f + bounds.height() / 2f - bounds.bottom, paint)
            return Notification.Action.Builder(Icon.createWithBitmap(bmp), title, intent).build()
        }
        return Notification.Action.Builder(R.drawable.ic_notif_lyric, title, intent).build()
    }

    private var fallbackArtwork: Bitmap? = null
    private var fallbackArtworkLoaded = false

    private fun fallbackIcon(ctx: Context): Bitmap? {
        if (!fallbackArtworkLoaded) {
            fallbackArtworkLoaded = true
            fallbackArtwork = try {
                BitmapFactory.decodeResource(ctx.resources, R.drawable.launch_logo)
            } catch (e: Throwable) {
                null
            }
        }
        return fallbackArtwork
    }
}
