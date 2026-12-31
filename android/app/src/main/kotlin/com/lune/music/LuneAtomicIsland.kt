package com.lune.music

import android.os.Build

/**
 * Capability check for the system-provided live capsule ("原子岛") feature.
 *
 * Lune does NOT draw any floating capsule of its own. System islands such as
 * OriginOS 原子岛, ColorOS 流体云, HyperOS 超级岛, MagicOS 灵动胶囊, HarmonyOS
 * 实况窗 and One UI Now Bar are rendered by the system itself from the standard
 * [android.media.session.MediaSession] + media notification. When the user
 * enables「原子岛」in settings, [LuneMediaSession] publishes the extra session
 * data those systems consume (queue, track numbers, active queue item) and the
 * system decides how to present it. The setting is off by default.
 */
object LuneAtomicIsland {
    /** True on ROMs that expose a built-in system island / live capsule for media. */
    fun isSupported(): Boolean {
        return try {
            val vivoName = prop("ro.vivo.os.name")
            if (vivoName.contains("origin", ignoreCase = true) && major(prop("ro.vivo.os.version")) >= 5) return true

            val colorOs = prop("ro.build.version.oplusrom").ifEmpty { prop("ro.build.version.opporom") }
            if (colorOs.isNotEmpty() && major(colorOs) >= 14) return true

            val hyperOs = prop("ro.mi.os.version.name")
            if (hyperOs.isNotEmpty()) return true

            if (major(prop("ro.build.version.magic")) >= 8) return true

            val harmony = prop("hw_sc.build.platform.version").ifEmpty { prop("ro.build.version.harmony") }
            if (harmony.isNotEmpty() && major(harmony) >= 2) return true

            val oneUi = prop("ro.build.version.oneui").toIntOrNull() ?: 0
            if (oneUi >= 70000) return true

            false
        } catch (_: Throwable) {
            false
        }
    }

    private fun prop(key: String): String = try {
        val cls = Class.forName("android.os.SystemProperties")
        val get = cls.getMethod("get", String::class.java)
        (get.invoke(null, key) as? String)?.trim() ?: ""
    } catch (_: Throwable) {
        ""
    }

    private fun major(version: String): Int {
        if (version.isEmpty()) return 0
        val m = Regex("(\\d+)").find(version) ?: return 0
        return m.groupValues.getOrNull(1)?.toIntOrNull() ?: 0
    }

    @Suppress("unused")
    private fun apiLevel(): Int = Build.VERSION.SDK_INT
}
