package com.lune.music

import android.app.Service
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.IBinder
import android.provider.Settings
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.text.style.RelativeSizeSpan
import android.text.style.StyleSpan
import android.graphics.Typeface
import android.view.Gravity
import android.view.WindowManager
import android.widget.TextView

/**
 * 桌面歌词悬浮窗：以系统 Overlay 的形式在其他应用或桌面之上显示当前歌词。
 * 内容与样式由 Flutter 侧通过 MethodChannel 推送（update / hide）。
 */
class DesktopLyricService : Service() {
    private var windowManager: WindowManager? = null
    private var textView: TextView? = null
    private var params: WindowManager.LayoutParams? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        windowManager = applicationContext.getSystemService(Context.WINDOW_SERVICE) as WindowManager
        val tv = TextView(this)
        tv.setPadding(dp(16), dp(10), dp(16), dp(10))
        tv.includeFontPadding = false
        val bg = GradientDrawable()
        bg.setColor(Color.argb(112, 0, 0, 0))
        bg.cornerRadius = dp(22).toFloat()
        tv.background = bg
        tv.setTextColor(Color.WHITE)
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
        val fontSizeSp = (payload["fontSize"] as? Number)?.toFloat() ?: 22f
        val textColor = (payload["textColor"] as? Number)?.toInt() ?: Color.WHITE
        val accentColor = (payload["accentColor"] as? Number)?.toInt() ?: Color.rgb(155, 131, 245)
        val alignH = payload["alignH"] as? String ?: "center"
        val alignV = payload["alignV"] as? String ?: "center"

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
        tv.textSize = fontSizeSp
        tv.text = builder
        tv.gravity = when (alignH) {
            "left" -> Gravity.START or Gravity.CENTER_VERTICAL
            "right" -> Gravity.END or Gravity.CENTER_VERTICAL
            else -> Gravity.CENTER
        }
        // 多行文本整体对齐使用 textAlignment 之外，这里通过布局 gravity 控制水平位置。
        tv.textAlignment = when (alignH) {
            "left" -> TextView.TEXT_ALIGNMENT_VIEW_START
            "right" -> TextView.TEXT_ALIGNMENT_VIEW_END
            else -> TextView.TEXT_ALIGNMENT_CENTER
        }

        val horizontal = when (alignH) {
            "left" -> Gravity.START
            "right" -> Gravity.END
            else -> Gravity.CENTER_HORIZONTAL
        }
        val vertical = when (alignV) {
            "top" -> Gravity.TOP
            "bottom" -> Gravity.BOTTOM
            else -> Gravity.CENTER_VERTICAL
        }
        val newParams = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
            else @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT
        )
        newParams.gravity = horizontal or vertical
        newParams.x = dp(24)
        newParams.y = when (alignV) {
            "top" -> dp(78)
            "bottom" -> dp(170)
            else -> 0
        }
        val existing = params
        if (existing == null) {
            try {
                wm.addView(tv, newParams)
                params = newParams
            } catch (_: Throwable) {
            }
        } else {
            try {
                wm.updateViewLayout(tv, newParams)
                params = newParams
            } catch (_: Throwable) {
            }
        }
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
