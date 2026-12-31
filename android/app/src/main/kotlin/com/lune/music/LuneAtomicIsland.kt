package com.lune.music

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.WindowManager
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.graphics.drawable.RoundedBitmapDrawableFactory

/**
 * "原子岛": a compact dark playback capsule pinned at the top-center of the
 * screen (similar to the system dynamic island), rendered as a system overlay.
 *
 * It shows the current artwork, title and a play/pause button; tapping the
 * capsule opens Lune, tapping the button toggles playback. Shown only while
 * the user enabled the setting and the overlay permission is granted; the
 * default is on for systems that support overlay windows (Android 8.0+).
 */
object LuneAtomicIsland {
    private const val TAG = "LuneAtomicIsland"
    private val mainHandler = Handler(Looper.getMainLooper())

    private var root: LinearLayout? = null
    private var cover: ImageView? = null
    private var titleView: TextView? = null
    private var playView: ImageView? = null
    private var windowManager: WindowManager? = null
    private var showing = false
    private var lastTitle = ""

    /** True on systems that support the floating capsule (overlay windows). */
    fun isSupported(): Boolean = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O

    fun update(
        ctx: Context,
        title: String,
        artist: String,
        isPlaying: Boolean,
        artwork: Bitmap?,
        accentColor: Int,
        enabled: Boolean
    ) {
        val app = ctx.applicationContext
        mainHandler.post {
            if (!enabled) {
                hideOnMain(app)
                return@post
            }
            if (!canDraw(app)) {
                hideOnMain(app)
                return@post
            }
            val view = ensureView(app)
            if (view == null) return@post
            val label = title.trim().ifEmpty { "Lune 音乐" }
            lastTitle = label
            titleView?.text = label
            playView?.setImageResource(if (isPlaying) R.drawable.ic_notif_pause else R.drawable.ic_notif_play)
            if (artwork != null) {
                try {
                    val rounded = RoundedBitmapDrawableFactory.create(app.resources, artwork)
                    rounded.isCircular = true
                    cover?.setImageDrawable(rounded)
                } catch (_: Throwable) {
                }
            } else if (cover?.drawable == null) {
                cover?.setImageResource(R.drawable.launch_logo)
            }
        }
    }

    fun hide(ctx: Context) {
        val app = ctx.applicationContext
        mainHandler.post { hideOnMain(app) }
    }

    private fun hideOnMain(app: Context) {
        val view = root ?: return
        try {
            windowManager?.removeView(view)
        } catch (_: Throwable) {
        }
        root = null
        cover = null
        titleView = null
        playView = null
        showing = false
    }

    private fun canDraw(ctx: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(ctx)

    private fun ensureView(app: Context): LinearLayout? {
        val existing = root
        if (existing != null && showing) return existing
        val wm = app.getSystemService(Context.WINDOW_SERVICE) as? WindowManager ?: return null
        windowManager = wm
        val density = app.resources.displayMetrics.density
        fun dp(value: Int): Int = (value * density + 0.5f).toInt()

        val container = LinearLayout(app).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(7), dp(4), dp(12), dp(4))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#F0141418"))
                cornerRadius = dp(24).toFloat()
            }
            elevation = dp(6).toFloat()
        }
        val art = ImageView(app).apply {
            layoutParams = LinearLayout.LayoutParams(dp(24), dp(24))
            setImageResource(R.drawable.launch_logo)
            setPadding(dp(2), dp(2), dp(2), dp(2))
        }
        val label = TextView(app).apply {
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            maxWidth = dp(150)
            setPadding(dp(7), 0, dp(6), 0)
            text = lastTitle
        }
        val play = ImageView(app).apply {
            layoutParams = LinearLayout.LayoutParams(dp(26), dp(26))
            setPadding(dp(4), dp(4), dp(4), dp(4))
            setImageResource(R.drawable.ic_notif_pause)
            setOnClickListener { LuneMediaSession.dispatch(app, "toggle") }
        }
        container.addView(art)
        container.addView(label)
        container.addView(play)
        container.setOnClickListener {
            try {
                val intent = Intent(app, MainActivity::class.java).apply {
                    action = Intent.ACTION_MAIN
                    addCategory(Intent.CATEGORY_LAUNCHER)
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                }
                app.startActivity(intent)
            } catch (_: Throwable) {
            }
        }
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
            else @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
            x = 0
            y = statusBarHeight(app) + dp(4)
        }
        return try {
            wm.addView(container, params)
            root = container
            cover = art
            titleView = label
            playView = play
            showing = true
            container
        } catch (_: Throwable) {
            showing = false
            null
        }
    }

    private fun statusBarHeight(ctx: Context): Int {
        val id = ctx.resources.getIdentifier("status_bar_height", "dimen", "android")
        return if (id > 0) ctx.resources.getDimensionPixelSize(id) else (24 * ctx.resources.displayMetrics.density).toInt()
    }
}
