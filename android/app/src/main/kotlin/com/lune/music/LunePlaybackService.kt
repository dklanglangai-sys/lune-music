package com.lune.music

import android.app.Notification
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log

/**
 * Keeps Lune in the foreground while music is playing or a track is being
 * loaded (source lookup / buffering), and holds a partial wake lock for the
 * duration. Without this Android freezes the process and throttles network
 * access once the screen turns off, which made background playback and
 * "next track while screen off" fail with timeouts.
 *
 * The foreground notification reuses the media notification id, so it simply
 * doubles as the playback notification (lock screen / shade controls keep
 * working). All failures are swallowed: a denied foreground start must never
 * break playback, it only falls back to the previous in-process behaviour.
 */
class LunePlaybackService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (!wantForeground && !wantAwake) {
            shutdown()
            return START_NOT_STICKY
        }
        val notification: Notification? = try {
            LuneMediaSession.buildNotification(this)
        } catch (e: Throwable) {
            Log.w(TAG, "buildNotification failed", e)
            null
        }
        if (notification != null) {
            val started = try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    startForeground(
                        LuneMediaSession.NOTIFICATION_ID,
                        notification,
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
                    )
                } else {
                    startForeground(LuneMediaSession.NOTIFICATION_ID, notification)
                }
                true
            } catch (e: Throwable) {
                Log.w(TAG, "startForeground with type failed", e)
                try {
                    startForeground(LuneMediaSession.NOTIFICATION_ID, notification)
                    true
                } catch (e2: Throwable) {
                    Log.w(TAG, "startForeground failed", e2)
                    false
                }
            }
            if (!started) {
                shutdown()
                return START_NOT_STICKY
            }
        }
        updateWakeLock()
        return START_NOT_STICKY
    }

    private fun updateWakeLock() {
        if (wantAwake) {
            if (wakeLock?.isHeld == true) return
            try {
                val pm = applicationContext.getSystemService(Context.POWER_SERVICE) as PowerManager
                val lock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "LuneMusic:playback")
                lock.setReferenceCounted(false)
                lock.acquire()
                wakeLock = lock
            } catch (e: Throwable) {
                Log.w(TAG, "wake lock acquire failed", e)
            }
        } else {
            releaseWakeLock()
        }
    }

    private fun releaseWakeLock() {
        try {
            val lock = wakeLock
            if (lock != null && lock.isHeld) lock.release()
        } catch (_: Throwable) {
        }
        wakeLock = null
    }

    private fun shutdown() {
        releaseWakeLock()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_DETACH)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(false)
            }
        } catch (_: Throwable) {
        }
        stopSelf()
    }

    override fun onDestroy() {
        releaseWakeLock()
        if (instance === this) instance = null
        super.onDestroy()
    }

    companion object {
        private const val TAG = "LunePlayback"

        @Volatile
        private var wantForeground = false

        @Volatile
        private var wantAwake = false

        @Volatile
        private var instance: LunePlaybackService? = null

        /**
         * Called by [LuneMediaSession] whenever the media notification changes.
         * [foreground] keeps the service alive while a track is on screen;
         * [awake] holds the CPU wake lock while audio is playing or loading.
         */
        fun setForeground(ctx: Context, foreground: Boolean, awake: Boolean) {
            wantForeground = foreground
            wantAwake = awake
            apply(ctx.applicationContext)
        }

        /** Called from Dart while playing/loading, independent of notifications. */
        fun setAwake(ctx: Context, awake: Boolean) {
            wantAwake = awake
            apply(ctx.applicationContext)
        }

        private fun apply(ctx: Context) {
            val active = wantForeground || wantAwake
            val svc = instance
            if (!active) {
                if (svc != null) {
                    svc.shutdown()
                } else {
                    try {
                        ctx.stopService(Intent(ctx, LunePlaybackService::class.java))
                    } catch (_: Throwable) {
                    }
                }
                return
            }
            if (svc != null) {
                svc.updateWakeLock()
                return
            }
            try {
                val intent = Intent(ctx, LunePlaybackService::class.java)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    ctx.startForegroundService(intent)
                } else {
                    ctx.startService(intent)
                }
            } catch (e: Throwable) {
                // Background foreground-service start may be refused on some
                // ROMs; playback keeps working, just without the extra lock.
                Log.w(TAG, "start service failed", e)
            }
        }
    }
}
