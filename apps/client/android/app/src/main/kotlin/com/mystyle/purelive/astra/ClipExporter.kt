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

    // All callbacks run on the application looper. Disown the job before
    // cancel(), which may itself deliver a completion or error callback.
    private fun finish(path: String, task: Transformer, error: Int? = null, cancel: Boolean = false) {
        val pending = tasks[path] ?: return
        if (pending.job !== task) return
        tasks.remove(path)
        main.removeCallbacks(pending.deadline)
        if (cancel) runCatching { task.cancel() }
        // The engine can be detached while the output is finalized. Never
        // reply twice or let a stale messenger interrupt other cleanup.
        runCatching {
            if (error == null) pending.result.success(null)
            else pending.result.error("mux", "Export failed", error)
        }
    }

    fun convert(call: MethodCall, result: MethodChannel.Result) {
        try {
            val from = recordingInput(context, requireNotNull(call.argument<String>("input")),
                call.argument<String>("library"), allowText = false)
            val to = File(requireNotNull(call.argument<String>("output"))).canonicalFile
            val stage = requireNotNull(to.parentFile)
            require(stage.parentFile == from.parentFile && stage.isDirectory &&
                stage.name.matches(Regex("[.]mux-[a-zA-Z0-9_-]+")) &&
                to.name.startsWith(from.name.substringBefore('.') + ".repack-") &&
                to.name.substringAfter(".repack-").matches(Regex("[0-9]+[.]mp4")))
            if (from.name.contains(".recover-")) {
                val stamp = to.name.substringAfter(".repack-").substringBefore('.')
                require(from.name == from.name.substringBefore('.') + ".recover-" + stamp + "." + from.extension)
            }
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
                finish(from.path, task, -1, cancel = true)
            }
            tasks[from.path] = pending
            if (!main.postDelayed(pending.deadline, 15 * 60 * 1000L)) {
                finish(from.path, task, -1)
                return
            }
            try { task.start(item, to.path) } catch (_: Exception) {
                finish(from.path, task, -2, cancel = true)
            }
        } catch (e: Exception) {
            runCatching { result.error("mux", e.javaClass.simpleName, null) }
        }
    }

    fun dispose() {
        val active = tasks.values.toList()
        tasks.clear()
        for (item in active) {
            main.removeCallbacks(item.deadline)
            runCatching { item.job.cancel() }
            runCatching { item.result.error("mux", "Export interrupted", null) }
        }
    }
}
