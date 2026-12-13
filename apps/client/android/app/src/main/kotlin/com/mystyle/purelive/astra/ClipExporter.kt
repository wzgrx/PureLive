package com.mystyle.purelive.astra

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.media3.common.MediaItem
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

@UnstableApi
internal class ClipExporter(private val context: Context) {
    private class Pending(val job: Transformer, val result: MethodChannel.Result) {
        lateinit var deadline: Runnable
    }
    private val tasks = mutableMapOf<String, Pending>()
    private val main = Handler(Looper.getMainLooper())

    private fun finish(path: String, task: Transformer, error: Int? = null) {
        val pending = tasks[path] ?: return
        if (pending.job !== task) return
        tasks.remove(path)
        main.removeCallbacks(pending.deadline)
        if (error == null) pending.result.success(null)
        else pending.result.error("mux", "Export failed", error)
    }

    fun convert(call: MethodCall, result: MethodChannel.Result) {
        try {
            val from = File(requireNotNull(call.argument<String>("input"))).canonicalFile
            val to = File(requireNotNull(call.argument<String>("output"))).canonicalFile
            val root = File(context.filesDir, "astra-v1/recordings").canonicalFile
            require(from.path.startsWith(root.path + File.separator) && to.parentFile == from.parentFile)
            require(from.isFile && !to.exists() && to.extension == "mp4")
            require(!tasks.containsKey(from.path))
            lateinit var task: Transformer
            val listener = object : Transformer.Listener {
                override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                    finish(from.path, task)
                }
                override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                    finish(from.path, task, exportException.errorCode)
                }
            }
            task = Transformer.Builder(context).addListener(listener).build()
            val item = EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(from))).build()
            val pending = Pending(task, result)
            pending.deadline = Runnable {
                if (tasks[from.path] === pending) {
                    runCatching { task.cancel() }
                    finish(from.path, task, -1)
                }
            }
            tasks[from.path] = pending
            main.postDelayed(pending.deadline, 15 * 60 * 1000L)
            try { task.start(item, to.path) } catch (_: Exception) {
                finish(from.path, task, -2)
            }
        } catch (e: Exception) {
            result.error("mux", e.javaClass.simpleName, null)
        }
    }

    fun dispose() {
        val active = tasks.values.toList()
        tasks.clear()
        for (item in active) {
            main.removeCallbacks(item.deadline)
            runCatching { item.job.cancel() }
            item.result.error("mux", "Export interrupted", null)
        }
    }
}
