package com.lune.music

import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.core.content.FileProvider
import java.io.File

/** Shares text and/or a cached file through Android's ACTION_SEND chooser so
 *  the user can send directly to WeChat, QQ or any other installed app without
 *  hunting for the file path. Temporary files live under cacheDir/share and are
 *  removed on the next share and whenever the app returns to the foreground.
 *
 *  All failures are swallowed and reported as `false` so a share attempt can
 *  never crash the Flutter activity.
 */
object LuneShareHandler {
    const val SHARE_SUBDIR = "share"

    fun shareDir(ctx: Context): File = File(ctx.cacheDir, SHARE_SUBDIR).apply { if (!exists()) mkdirs() }

    fun cleanup(ctx: Context) {
        cleanupExcept(ctx, null)
    }

    /** Deletes stale temp files while preserving [keep] (the file being shared). */
    private fun cleanupExcept(ctx: Context, keep: String?) {
        try {
            val dir = File(ctx.cacheDir, SHARE_SUBDIR)
            if (!dir.exists()) return
            dir.listFiles()?.forEach { file ->
                if (file.absolutePath != keep) runCatching { file.delete() }
            }
        } catch (_: Throwable) {
        }
    }

    fun share(
        ctx: Context,
        text: String?,
        subject: String?,
        filePath: String?,
        mimeType: String?
    ): Boolean {
        return try {
            cleanupExcept(ctx, filePath)
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = if (!mimeType.isNullOrBlank()) mimeType
                       else if (!filePath.isNullOrBlank()) "application/octet-stream"
                       else "text/plain"
                if (!text.isNullOrBlank()) putExtra(Intent.EXTRA_TEXT, text)
                if (!subject.isNullOrBlank()) putExtra(Intent.EXTRA_SUBJECT, subject)
                if (!filePath.isNullOrBlank()) {
                    val file = File(filePath)
                    if (!file.exists()) return false
                    val uri: Uri = FileProvider.getUriForFile(ctx, "${ctx.packageName}.fileprovider", file)
                    putExtra(Intent.EXTRA_STREAM, uri)
                    clipData = ClipData.newRawUri(subject ?: file.name, uri)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
            }
            val chooser = Intent.createChooser(intent, subject ?: "分享到")
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            ctx.startActivity(chooser)
            true
        } catch (_: Throwable) {
            false
        }
    }
}
