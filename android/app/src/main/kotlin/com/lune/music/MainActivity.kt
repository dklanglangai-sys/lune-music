package com.lune.music

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        LuneMediaSession.attach(channel, applicationContext)
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "ready" -> {
                    LuneMediaSession.onFlutterReady()
                    result.success(null)
                }
                "update" -> {
                    val args = call.arguments
                    @Suppress("UNCHECKED_CAST")
                    val map = (args as? Map<String, Any?>) ?: emptyMap()
                    LuneMediaSession.update(applicationContext, map)
                    result.success(null)
                }
                "clear" -> {
                    LuneMediaSession.clear(applicationContext)
                    result.success(null)
                }
                "keepAlive" -> {
                    val args = call.arguments
                    @Suppress("UNCHECKED_CAST")
                    val map = (args as? Map<String, Any?>) ?: emptyMap()
                    try {
                        LunePlaybackService.setAwake(applicationContext, map["active"] == true)
                    } catch (_: Throwable) {
                    }
                    result.success(null)
                }
                "requestPinWidget" -> {
                    @Suppress("UNCHECKED_CAST")
                    val args = (call.arguments as? Map<String, Any?>) ?: emptyMap()
                    val style = args["style"] as? String ?: "classic"
                    val widthCells = (args["widthCells"] as? Number)?.toInt() ?: 4
                    val heightCells = (args["heightCells"] as? Number)?.toInt() ?: 2
                    result.success(LuneWidgetProvider.requestPin(applicationContext, style, widthCells, heightCells))
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LIFECYCLE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Back on the home page: keep the process alive and just
                    // move the task to background; a recent-task swipe kills it.
                    "moveTaskToBack" -> result.success(moveTaskToBack(true))
                    "systemInfo" -> {
                        val map = mapOf(
                            "androidRelease" to android.os.Build.VERSION.RELEASE,
                            "sdkInt" to android.os.Build.VERSION.SDK_INT.toString(),
                            "model" to android.os.Build.MODEL,
                            "manufacturer" to android.os.Build.MANUFACTURER
                        )
                        result.success(map)
                    }
                    "supportsAtomicIsland" -> result.success(LuneAtomicIsland.isSupported())
                    "hasOverlayPermission" -> result.success(DesktopLyricHolder.hasPermission(applicationContext))
                    "openOverlayPermission" -> {
                        DesktopLyricHolder.openPermissionSettings(applicationContext)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SHARE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "share" -> {
                        val ok = try {
                            @Suppress("UNCHECKED_CAST")
                            val args = (call.arguments as? Map<String, Any?>) ?: emptyMap()
                            LuneShareHandler.share(
                                applicationContext,
                                args["text"] as? String,
                                args["subject"] as? String,
                                args["filePath"] as? String,
                                args["mimeType"] as? String
                            )
                        } catch (_: Throwable) {
                            false
                        }
                        result.success(ok)
                    }
                    "cleanup" -> {
                        LuneShareHandler.cleanup(applicationContext)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DESKTOP_LYRIC_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasPermission" -> result.success(DesktopLyricHolder.hasPermission(applicationContext))
                    "openPermissionSettings" -> {
                        DesktopLyricHolder.openPermissionSettings(applicationContext)
                        result.success(null)
                    }
                    "update" -> {
                        @Suppress("UNCHECKED_CAST")
                        val args = (call.arguments as? Map<String, Any?>) ?: emptyMap()
                        DesktopLyricHolder.show(applicationContext, args)
                        result.success(null)
                    }
                    "hide" -> {
                        DesktopLyricHolder.hide(applicationContext)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        consumeCommand(intent)
    }

    override fun onResume() {
        super.onResume()
        // The share chooser has returned: remove any temporary shared files.
        LuneShareHandler.cleanup(applicationContext)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        consumeCommand(intent)
    }

    /** Handles a transport command attached to the launch intent when the app
     *  is opened from a widget button while the engine was not running. */
    private fun consumeCommand(intent: Intent?) {
        val command = intent?.getStringExtra(LuneMediaSession.EXTRA_COMMAND) ?: return
        intent.removeExtra(LuneMediaSession.EXTRA_COMMAND)
        LuneMediaSession.deliver(command)
    }

    companion object {
        private const val CHANNEL = "com.lune.music/media_session"
        private const val LIFECYCLE_CHANNEL = "com.lune.music/lifecycle"
        private const val SHARE_CHANNEL = "com.lune.music/share"
        private const val DESKTOP_LYRIC_CHANNEL = "com.lune.music/desktop_lyric"
    }
}
