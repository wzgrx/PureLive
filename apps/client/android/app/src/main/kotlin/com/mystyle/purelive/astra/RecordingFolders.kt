package com.mystyle.purelive.astra

import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.storage.StorageManager
import android.provider.DocumentsContract
import android.provider.Settings
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.widget.ArrayAdapter
import android.widget.TextView
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * A recording can span many segments, restarts and later MP4 packaging. The
 * writer requires persistent filesystem paths, not the string of a content URI.
 * The app's own volumes work without granting access to shared storage.
 */
internal class RecordingFolders(
    private val activity: Activity,
    private val observeBack: (KeyEvent, Any, Boolean) -> Boolean
) {
    private var reply: MethodChannel.Result? = null
    private var prompt: AlertDialog? = null
    val showing: Boolean get() = prompt?.isShowing == true
    private var selected: File? = null
    private var waiting = 0
    private var reading = false

    fun older(result: MethodChannel.Result) {
        if (reply != null || activity.isFinishing || activity.isDestroyed) {
            result.error("busy", SystemLabels["目录选择器暂不可用"], null)
            return
        }
        if (Build.VERSION.SDK_INT < 30) {
            result.error("folder", SystemLabels["此系统请使用旧版默认录制目录"], null)
            return
        }
        reply = result
        reading = true
        chooseShared()
    }
    private val tree = 6380
    private val access = 6381

    fun choose(result: MethodChannel.Result) {
        if (reply != null || activity.isFinishing || activity.isDestroyed) {
            result.error("busy", SystemLabels["目录选择器暂不可用"], null)
            return
        }
        reply = result
        try {
            val folders = activity.getExternalFilesDirs(Environment.DIRECTORY_MOVIES)
                .filterNotNull().filter { Environment.getExternalStorageState(it) == Environment.MEDIA_MOUNTED }
            val names = folders.mapIndexed { i, file ->
                val device = if (Environment.isExternalStorageRemovable(file)) SystemLabels["可移动存储"] else SystemLabels["设备存储"]
                SystemLabels["{device} · 应用专属目录 {index}"]
                    .replace("{device}",device).replace("{index}",(i+1).toString()) +
                    "\n" + SystemLabels["卸载应用时会删除"]
            }.toMutableList()
            if (Build.VERSION.SDK_INT >= 30) names.add(SystemLabels["选择共享存储中的文件夹…"])
            if (names.isEmpty()) { error(SystemLabels["没有可写的存储卷，请使用默认目录"]); return }
            // System list rows may be single-line. The uninstall warning is
            // part of the choice, including at large accessibility font sizes.
            val builder=AlertDialog.Builder(activity)
            val options=object : ArrayAdapter<String>(builder.context,android.R.layout.simple_list_item_1,names) {
                override fun getView(position: Int, convertView: View?, parent: ViewGroup): View {
                    val row=super.getView(position,convertView,parent) as TextView
                    row.setSingleLine(false)
                    row.ellipsize=null
                    row.layoutParams?.height=ViewGroup.LayoutParams.WRAP_CONTENT
                    val pad=(12*row.resources.displayMetrics.density).toInt()
                    row.setPaddingRelative(row.paddingStart,pad,row.paddingEnd,pad)
                    return row
                }
            }
            val backWindow = Any()
            prompt = builder
                .setOnKeyListener { _, _, event -> observeBack(event, backWindow, false) }
                .setTitle(SystemLabels["选择录制位置"])
                .setAdapter(options) { _, index ->
                    prompt = null
                    if (index < folders.size) finish(folders[index].absolutePath) else chooseShared()
                }
                .setNegativeButton(SystemLabels["取消"]) { _, _ -> finish(null) }
                .setOnCancelListener { finish(null) }
                .show()
        } catch (_: Exception) {
            error(SystemLabels["存储卷暂不可用，请使用应用默认目录"])
        }
    }

    @Suppress("DEPRECATION")
    private fun start(intent: Intent, request: Int): Boolean {
        waiting = request
        return try {
            activity.startActivityForResult(intent, request)
            true
        } catch (_: RuntimeException) {
            waiting = 0
            false
        }
    }

    private fun chooseShared() {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).putExtra(Intent.EXTRA_LOCAL_ONLY, true)
        if (!start(intent, tree)) error(SystemLabels["此设备缺少目录选择器，请使用应用专属目录"])
    }

    private fun localFolder(uri: Uri): File? {
        if (Build.VERSION.SDK_INT < 30 || uri.scheme != "content" ||
            uri.authority != "com.android.externalstorage.documents" || !DocumentsContract.isTreeUri(uri)) return null
        val parts = DocumentsContract.getTreeDocumentId(uri).split(':', limit=2)
        if (parts.size != 2 || parts[0].isEmpty()) return null
        val relative = parts[1].trimEnd('/')
        if (relative.isEmpty() || relative.split('/').any { it.isEmpty() || it=="." || it==".." } ||
            relative.contains('\\') || relative.contains('\u0000') ||
            relative.substringBefore('/').equals("Android", ignoreCase=true)) return null
        val storage = activity.getSystemService(StorageManager::class.java)
        val volume = storage.storageVolumes.firstOrNull {
            it.state == Environment.MEDIA_MOUNTED &&
                (if (parts[0].equals("primary",true)) it.isPrimary else it.uuid?.equals(parts[0],true)==true)
        } ?: return null
        val root = volume.directory?.canonicalFile ?: return null
        val folder = File(root, relative)
        if (folder.canonicalFile != folder || !folder.path.startsWith(root.path + File.separator)) return null
        return folder
    }

    private fun canWrite(folder: File): Boolean =
        folder.isDirectory && folder.canWrite() && folder.canonicalFile == folder

    private fun offerSettings(folder: File) {
        if (Build.VERSION.SDK_INT < 30 || Environment.isExternalStorageManager()) {
            error(SystemLabels["所选位置不可写，请另选存储卷或使用默认目录"])
            return
        }
        selected = folder
        val backWindow = Any()
        prompt = AlertDialog.Builder(activity)
            .setOnKeyListener { _, _, event -> observeBack(event, backWindow, false) }
            .setTitle(SystemLabels["访问自定义录制目录"])
            .setMessage(SystemLabels["分段录制和转封装需要直接读写文件。“所有文件访问权限”覆盖整个共享存储。PureLive 只在所选位置的录制库里管理录制。"] + "\n\n" +
                    SystemLabels["也可取消并使用应用专属目录，无需此权限。"])
            .setNegativeButton(SystemLabels["取消"]) { _, _ -> finish(null) }
            .setPositiveButton(SystemLabels["去设置"]) { _, _ ->
                prompt = null
                val intent=Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                    Uri.fromParts("package",activity.packageName,null))
                if (!start(intent, access) &&
                    !start(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION), access)) {
                    error(SystemLabels["访问设置不可用，请使用应用专属目录"])
                }
            }
            .setOnCancelListener { finish(null) }
            .show()
    }

    fun receive(code: Int, status: Int, data: Intent?): Boolean {
        if (reply == null || waiting == 0 || code != waiting) return false
        waiting = 0
        try {
            if (code == tree) {
                if (status != Activity.RESULT_OK) { finish(null); return true }
                val folder = data?.data?.let(::localFolder)
                when {
                    folder == null -> error(SystemLabels["请选择设备或存储卡上的普通子目录，暂不支持云端目录"])
                    reading && folder.isDirectory && folder.canRead() -> finish(folder.path)
                    reading -> error(SystemLabels["请选择可读取的本地录制文件夹"])
                    canWrite(folder) -> finish(folder.path)
                    else -> offerSettings(folder)
                }
            } else {
                val folder = selected
                if (folder != null && canWrite(folder)) finish(folder.path)
                else error(SystemLabels["没有取得写入权限，已保留原录制目录"])
            }
        } catch (_: Exception) {
            error(SystemLabels["所选文件夹暂不可用，请重新选择"])
        }
        return true
    }

    fun detach() = finish(null)
    private fun error(message: String) = finish(null, message)
    private fun finish(value: String?, message: String? = null) {
        val result=reply ?: return
        reading=false
        reply=null
        waiting=0
        selected=null
        prompt?.dismiss()
        prompt=null
        if (message != null) result.error("folder",message,null) else result.success(value)
    }
}

/// The Flutter archive resolves a chosen library from its saved roots. Both
/// document export and MP4 conversion must resolve that same recording.
internal fun recordingInput(context: android.content.Context, path: String,
                            selected: String?, allowText: Boolean): File {
    val source = File(path)
    val file = source.canonicalFile
    require(file.isFile && file.name == source.name)
    val message = file.extension == "xml" || file.extension == "jsonl"
    if (message) {
        require(allowText && file.name.matches(Regex("[0-9]+\\.(xml|jsonl)")))
    } else {
        // A transient capture prefix is only an internal mux input.
        val prefix = !allowText && file.name.matches(Regex("[0-9]+[.]recover-[0-9]+[.](flv|ts|aac)"))
        require(prefix || file.name.matches(Regex("[0-9]+\\.(flv|ts|mp4|mkv|aac|webm|m4a|mp3)(\\.part)?")))
    }
    recordingLocation(context, file, selected)
    return file
}

// Shared by readers and the exclusive mirror writer. The archive has registered
// the take before opening its pending file, even on a picked volume.
internal fun recordingLocation(context: android.content.Context, file: File, selected: String?) {
    val local = File(context.filesDir, "astra-v1/recordings").canonicalFile
    if (file.path.startsWith(local.path + File.separator)) return
    val take = file.name.substringBefore('.')
    val root = File(requireNotNull(selected)).absoluteFile
    require(root.canonicalFile == root && file.path.startsWith(root.path + File.separator))
    val marker = File(root, ".purelive-recordings-v1")
    require(marker.isFile && marker.canonicalFile == marker)
    val pieces = file.relativeTo(root).invariantSeparatorsPath.split('/')
    require(pieces.size == 5 && pieces[0].matches(Regex("[a-z0-9_.-]+")) &&
        pieces[2].matches(Regex("\\d{4}-\\d\\d-\\d\\d")) &&
        pieces[3].matches(Regex("\\d\\d-\\d\\d-\\d\\d-\\d{6}")))
    val metadata = File(requireNotNull(file.parentFile), take + ".json")
    require(metadata.isFile && metadata.canonicalFile == metadata && metadata.length() in 1L..32768L)
    val entry = org.json.JSONObject(metadata.readText(Charsets.UTF_8))
    require(entry.optString("archive") == "astra-1" && entry.optString("id") == take)
    if (file.extension == "xml" || file.extension == "jsonl") {
        require((entry.optString("transcript") in setOf("xml-1", "legacy-xml")) == (file.extension == "xml"))
    }
}
