package com.lune.music

import android.app.Service
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.IBinder
import android.provider.Settings
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.text.style.RelativeSizeSpan
import android.text.style.StyleSpan
import android.view.Gravity
import android.view.MotionEvent
import android.view.ScaleGestureDetector
import android.view.WindowManager
import android.widget.TextView
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * 桌面歌词悬浮窗：以系统 Overlay 的形式在其他应用或桌面之上显示当前歌词。
 * 内容与样式由 Flutter 侧通过 MethodChannel 推送（update / hide）。
 *
 * 交互与 QQ 音乐类似（全部在应用外部完成，App 内不提供位置/大小入口）：
 *  - 单指拖动：移动歌词并自动记住位置；
 *  - 双指捏合：无级缩放字号并记住缩放比例；
 *  - 位置与缩放比例保存在 SharedPreferences，下次显示沿用。
 */
class DesktopLyricService : Service() {
    private var windowManager: WindowManager? = null
    private var textView: TextView? = null
    private var params: WindowManager.LayoutParams? = null
    private var scaleDetector: ScaleGestureDetector? = null

    private var prefs: android.content.SharedPreferences? = null
    private var userScale = 1f
    private var baseFontSizeSp = 22f
    private var hasSavedPosition = false
    private var lastAlignV = "center"
    private var windowWidth = 0

    private var dragging = false
    private var scaling = false
    private var downRawX = 0f
    private var downRawY = 0f
    private var downX = 0
    private var downY = 0

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        windowManager = applicationContext.getSystemService(Context.WINDOW_SERVICE) as WindowManager
        prefs = applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        userScale = (prefs?.getFloat(KEY_SCALE, 1f) ?: 1f).coerceIn(MIN_SCALE, MAX_SCALE)
        hasSavedPosition = prefs?.contains(KEY_X) == true && prefs?.contains(KEY_Y) == true
        val tv = TextView(this)
        tv.setPadding(dp(18), dp(10), dp(18), dp(10))
        tv.includeFontPadding = false
        val bg = GradientDrawable()
        bg.setColor(Color.argb(118, 0, 0, 0))
        bg.cornerRadius = dp(24).toFloat()
        tv.background = bg
        tv.setTextColor(Color.WHITE)
        tv.setShadowLayer(dp(3).toFloat(), 0f, dp(1).toFloat(), Color.argb(160, 0, 0, 0))
        tv.setOnTouchListener { _, event -> handleTouch(tv, event) }
        scaleDetector = ScaleGestureDetector(this, object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
            override fun onScaleBegin(detector: ScaleGestureDetector): Boolean {
                scaling = true
                dragging = false
                return true
            }

            override fun onScale(detector: ScaleGestureDetector): Boolean {
                val factor = detector.scaleFactor
                if (factor == 0f || factor.isNaN() || factor.isInfinite()) return true
                val next = (userScale * factor).coerceIn(MIN_SCALE, MAX_SCALE)
                if (kotlin.math.abs(next - userScale) > 0.002f) {
                    userScale = next
                    applyTextSize()
                }
                return true
            }

            override fun onScaleEnd(detector: ScaleGestureDetector) {
                scaling = false
                prefs?.edit()?.putFloat(KEY_SCALE, userScale)?.apply()
            }
        })
        textView = tv
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val payload = DesktopLyricHolder.payload
        if (payload == null || payload.isEmpty()) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (textView == null) return START_NOT_STICKY
        if (!DesktopLyricHolder.hasPermission(this)) {
            stopSelf()
            return START_NOT_STICKY
        }
        try {
            applyPayload(payload)
        } catch (_: Throwable) {
            // Overlay permission revoked mid-flight etc.
        }
        return START_STICKY
    }

    private fun applyPayload(payload: Map<String, Any?>) {
        val tv = textView ?: return
        val wm = windowManager ?: return
        val lines = (payload["lines"] as? List<*>)?.mapNotNull { it?.toString() } ?: emptyList()
        if (lines.isEmpty()) {
            return
        }
        val activeIndex = (payload["activeIndex"] as? Number)?.toInt() ?: 0
        baseFontSizeSp = (payload["fontSize"] as? Number)?.toFloat() ?: 22f
        val textColor = (payload["textColor"] as? Number)?.toInt() ?: Color.WHITE
        val accentColor = (payload["accentColor"] as? Number)?.toInt() ?: Color.rgb(155, 131, 245)
        val alignH = payload["alignH"] as? String ?: "center"
        lastAlignV = payload["alignV"] as? String ?: "center"

        val builder = SpannableStringBuilder()
        for (i in lines.indices) {
            if (i > 0) builder.append("\n")
            val start = builder.length
            val line = lines[i]
            builder.append(line)
            val end = builder.length
            val isActive = i == activeIndex
            if (isActive) {
                builder.setSpan(ForegroundColorSpan(accentColor), start, end, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                builder.setSpan(RelativeSizeSpan(1.0f), start, end, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                builder.setSpan(StyleSpan(Typeface.BOLD), start, end, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            } else {
                val faded = Color.argb((Color.alpha(textColor) * 0.72f).toInt(), Color.red(textColor), Color.green(textColor), Color.blue(textColor))
                builder.setSpan(ForegroundColorSpan(faded), start, end, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            }
        }
        tv.text = builder
        tv.gravity = when (alignH) {
            "left" -> Gravity.START or Gravity.CENTER_VERTICAL
            "right" -> Gravity.END or Gravity.CENTER_VERTICAL
            else -> Gravity.CENTER
        }
        tv.textAlignment = when (alignH) {
            "left" -> TextView.TEXT_ALIGNMENT_VIEW_START
            "right" -> TextView.TEXT_ALIGNMENT_VIEW_END
            else -> TextView.TEXT_ALIGNMENT_CENTER
        }
        applyTextSize()
        val metrics = resources.displayMetrics
        // Fixed-width lyric band so left / center / right alignment always has
        // a stable width to align against, even when there is only one short
        // line of lyrics. The band is nearly screen-wide on phones and capped
        // on tablets / landscape screens.
        val targetWidth = min(metrics.widthPixels - dp(32), dp(420)).coerceAtLeast(dp(160))
        windowWidth = targetWidth

        val existing = params
        if (existing == null) {
            val newParams = WindowManager.LayoutParams(
                targetWidth,
                WindowManager.LayoutParams.WRAP_CONTENT,
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
                else @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                    WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                    WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
                PixelFormat.TRANSLUCENT
            )
            newParams.gravity = Gravity.TOP or Gravity.START
            val maxX = max(0, metrics.widthPixels - targetWidth)
            if (hasSavedPosition) {
                newParams.x = (prefs?.getInt(KEY_X, 0) ?: 0).coerceIn(0, maxX)
                newParams.y = (prefs?.getInt(KEY_Y, 0) ?: 0).coerceAtLeast(0)
            } else {
                // Default: horizontally centred band near the lower third.
                newParams.x = maxX / 2
                newParams.y = defaultY(lastAlignV, metrics.heightPixels)
            }
            try {
                wm.addView(tv, newParams)
                params = newParams
            } catch (_: Throwable) {
            }
        } else if (existing.width != targetWidth) {
            // Screen rotated or density changed: keep the band's width in sync
            // and keep the lyric on screen.
            existing.width = targetWidth
            existing.x = existing.x.coerceIn(0, max(0, metrics.widthPixels - targetWidth))
            try {
                wm.updateViewLayout(tv, existing)
                params = existing
            } catch (_: Throwable) {
            }
        }
        // Position is otherwise left untouched on updates so the user's
        // dragged position stays fixed while the lyrics scroll.
    }

    private fun applyTextSize() {
        val tv = textView ?: return
        val size = (baseFontSizeSp * userScale).coerceIn(10f, 72f)
        tv.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, size)
    }

    private fun handleTouch(tv: TextView, event: MotionEvent): Boolean {
        scaleDetector?.onTouchEvent(event)
        val p = params ?: return false
        val wm = windowManager ?: return false
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                scaling = false
                dragging = true
                downRawX = event.rawX
                downRawY = event.rawY
                downX = p.x
                downY = p.y
            }
            MotionEvent.ACTION_POINTER_DOWN -> {
                dragging = false
            }
            MotionEvent.ACTION_MOVE -> {
                if (!scaling && event.pointerCount == 1 && dragging) {
                    val metrics = resources.displayMetrics
                    val contentWidth = if (tv.width > 0) tv.width else windowWidth
                    val maxX = max(0, metrics.widthPixels - contentWidth)
                    val maxY = max(0, metrics.heightPixels - tv.height)
                    p.x = (downX + (event.rawX - downRawX)).roundToInt().coerceIn(0, maxX)
                    p.y = (downY + (event.rawY - downRawY)).roundToInt().coerceIn(0, maxY)
                    try {
                        wm.updateViewLayout(tv, p)
                        params = p
                    } catch (_: Throwable) {
                    }
                }
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                if (dragging) {
                    dragging = false
                    try {
                        prefs?.edit()?.putInt(KEY_X, p.x)?.putInt(KEY_Y, p.y)?.apply()
                        hasSavedPosition = true
                    } catch (_: Throwable) {
                    }
                }
            }
        }
        return true
    }

    private fun defaultY(alignV: String, screenHeight: Int): Int = when (alignV) {
        "top" -> dp(86)
        "bottom" -> max(dp(86), screenHeight - dp(220))
        else -> max(dp(86), (screenHeight * 0.62f).toInt())
    }

    override fun onDestroy() {
        val tv = textView
        val wm = windowManager
        if (tv != null && wm != null) {
            try {
                wm.removeView(tv)
            } catch (_: Throwable) {
            }
        }
        textView = null
        params = null
        super.onDestroy()
    }

    private fun dp(value: Int): Int =
        (value * resources.displayMetrics.density + 0.5f).toInt()

    companion object {
        private const val PREFS = "lune_desktop_lyric"
        private const val KEY_X = "x"
        private const val KEY_Y = "y"
        private const val KEY_SCALE = "scale"
        private const val MIN_SCALE = 0.6f
        private const val MAX_SCALE = 2.0f
    }
}

/** Holds the latest payload and window helpers between MainActivity and the service. */
object DesktopLyricHolder {
    var payload: Map<String, Any?>? = null

    fun hasPermission(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(context)

    fun show(context: Context, args: Map<String, Any?>) {
        if (!hasPermission(context)) return
        payload = args
        try {
            val intent = Intent(context, DesktopLyricService::class.java)
            context.startService(intent)
        } catch (_: Throwable) {
        }
    }

    fun hide(context: Context) {
        payload = null
        try {
            context.stopService(Intent(context, DesktopLyricService::class.java))
        } catch (_: Throwable) {
        }
    }

    fun openPermissionSettings(context: Context) {
        try {
            val intent = Intent(
                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                android.net.Uri.parse("package:" + context.packageName)
            )
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            context.startActivity(intent)
        } catch (_: Throwable) {
        }
    }
}
