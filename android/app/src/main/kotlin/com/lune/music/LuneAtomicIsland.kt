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
    /**
     * True when the device runs a ROM that ships a built-in system island /
     * live capsule for media playback.
     *
     * Detection is intentionally broad: vendors rename or hide the version
     * properties across releases, so we check several known system properties
     * first and then fall back to the manufacturer with a recent Android
     * version. Being too strict previously reported "unsupported" on phones
     * that clearly show the system capsule.
     */
    fun isSupported(): Boolean {
        return try {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false

            // 1) Explicit ROM properties (vivo OriginOS / OPPO ColorOS / Xiaomi
            //    HyperOS / Honor MagicOS / Huawei HarmonyOS / Samsung One UI).
            val vivoName = prop("ro.vivo.os.name")
            val vivoVersion = prop("ro.vivo.os.version")
            if (vivoName.contains("origin", ignoreCase = true) || vivoVersion.isNotEmpty()) return true

            val colorOs = firstNonEmpty(
                prop("ro.build.version.oplusrom"),
                prop("ro.build.version.opporom"),
                prop("ro.build.version.oplusrom.display"),
                prop("ro.build.version.oplusrom.prefix"),
                prop("ro.build.version.oplus.api")
            )
            if (colorOs.isNotEmpty()) return true

            val hyperOs = firstNonEmpty(
                prop("ro.mi.os.version.name"),
                prop("ro.mi.os.version.code"),
                prop("ro.mi.os.version.incremental"),
                prop("ro.miui.ui.version.name")
            )
            if (hyperOs.isNotEmpty()) return true

            val magicOs = firstNonEmpty(
                prop("ro.build.version.magic"),
                prop("ro.build.version.magic.version"),
                prop("hw_sc.build.platform.version"),
                prop("ro.build.version.harmony"),
                prop("ro.build.version.emui")
            )
            if (magicOs.isNotEmpty()) return true

            if (prop("ro.build.version.oneui").isNotEmpty()) return true
            if (prop("ro.build.version.sec").isNotEmpty()) return true

            // 2) Manufacturer fallback for recent ROMs that hide the properties.
            val vendor = "${Build.MANUFACTURER} ${Build.BRAND}".lowercase()
            val knownVendors = listOf(
                "vivo", "iqoo", "oppo", "oneplus", "realme", "xiaomi", "redmi", "poco",
                "honor", "huawei", "samsung", "meizu", "lenovo", "zte", "nubia", "transsion"
            )
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && knownVendors.any { vendor.contains(it) }) {
                return true
            }
            false
        } catch (_: Throwable) {
            false
        }
    }

    private fun firstNonEmpty(vararg values: String): String {
        for (v in values) {
            if (v.isNotEmpty()) return v
        }
        return ""
    }

    private fun prop(key: String): String = try {
        val cls = Class.forName("android.os.SystemProperties")
        val get = cls.getMethod("get", String::class.java)
        (get.invoke(null, key) as? String)?.trim() ?: ""
    } catch (_: Throwable) {
        ""
    }
}
