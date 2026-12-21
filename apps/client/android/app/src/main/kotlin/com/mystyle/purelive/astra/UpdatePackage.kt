package com.mystyle.purelive.astra

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodChannel
import java.io.File

class ReleaseProvider : FileProvider()

// Only the UI thread advances the request or consumes an approved file.
// Reading signatures off-thread must not itself open an installer: the
// originating Flutter route and recording state may have changed meanwhile.
internal class UpdateInstaller(private val activity: Activity) {
    private data class Approved(val file: File, val size: Long, val modified: Long)
    private var request: String? = null
    private var approved: Approved? = null

    fun cancel() {
        request = null
        approved = null
    }

    private fun active() = !activity.isFinishing && !activity.isDestroyed && activity.hasWindowFocus()

    fun prepare(input: String, reply: MethodChannel.Result) {
        cancel()
        if (!active()) {
            reply.success(null)
            return
        }
        val id = java.util.UUID.randomUUID().toString()
        request = id
        Thread {
            val checked = try {
                checkPackage(input)
            } catch (_: Exception) { null }
            activity.runOnUiThread {
                if (id != request || !active()) {
                    reply.success(null)
                } else if (checked == null) {
                    cancel()
                    reply.success("incompatible")
                } else {
                    approved = checked
                    reply.success(id)
                }
            }
        }.start()
    }

    @Suppress("DEPRECATION")
    private fun checkPackage(input: String): Approved? = with(activity) {
        val root = File(filesDir, "astra-v1/updates").canonicalFile
        val file = File(input).canonicalFile
        if (file.parentFile?.parentFile != root || !file.isFile || file.extension != "apk") return null
        val stamp = Approved(file, file.length(), file.lastModified())
        val flags = PackageManager.GET_SIGNATURES
        val local = packageManager.getPackageInfo(packageName, flags)
        val candidate = packageManager.getPackageArchiveInfo(file.path, flags) ?: return null
        val keys = local.signatures?.toSet()
        val newer = if (Build.VERSION.SDK_INT >= 28) candidate.longVersionCode > local.longVersionCode
                    else candidate.versionCode > local.versionCode
        stamp.takeIf { newer && candidate.packageName == packageName &&
            !keys.isNullOrEmpty() && candidate.signatures?.toSet() == keys }
    }

    fun launch(id: String?): String = with(activity) {
        if (id == null || id != request) return "incompatible"
        val checked = approved ?: return "incompatible"
        cancel()
        val file = checked.file
        try {
            if (!active() || !file.isFile || file.length() != checked.size ||
                file.lastModified() != checked.modified || file.canonicalFile != file) {
                return "incompatible"
            }
            if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                "settings"
            } else {
                val link = FileProvider.getUriForFile(this, "$packageName.updates", file)
                startActivity(Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(link, "application/vnd.android.package-archive")
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                })
                "opened"
            }
        } catch (_: Exception) { "unavailable" }
    }
}
