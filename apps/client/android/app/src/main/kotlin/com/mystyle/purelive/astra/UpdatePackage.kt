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

/** Only expose a single verified file for one installation request. */
@Suppress("DEPRECATION")
internal fun Activity.installUpdate(input: String, reply: MethodChannel.Result) {
    val root = File(filesDir, "astra-v1/updates").canonicalFile
    val file = File(input).canonicalFile
    if (file.parentFile?.parentFile != root || !file.isFile || file.extension != "apk") {
        reply.success("incompatible")
        return
    }
    Thread {
        val matches = try {
            val flags = PackageManager.GET_SIGNATURES
            val local = packageManager.getPackageInfo(packageName, flags)
            val candidate = packageManager.getPackageArchiveInfo(file.path, flags)
            val keys = local.signatures?.toSet()
            candidate != null && candidate.packageName == packageName &&
                !keys.isNullOrEmpty() && candidate.signatures?.toSet() == keys &&
                if (Build.VERSION.SDK_INT >= 28) candidate.longVersionCode > local.longVersionCode
                else candidate.versionCode > local.versionCode
        } catch (_: Exception) { false }
        runOnUiThread {
            if (!matches || isFinishing || isDestroyed) {
                reply.success("incompatible")
                return@runOnUiThread
            }
            try {
                if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                    startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                    reply.success("settings")
                } else {
                    val link = FileProvider.getUriForFile(this, "$packageName.updates", file)
                    startActivity(Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(link, "application/vnd.android.package-archive")
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    })
                    reply.success("opened")
                }
            } catch (_: Exception) { reply.success("unavailable") }
        }
    }.start()
}
