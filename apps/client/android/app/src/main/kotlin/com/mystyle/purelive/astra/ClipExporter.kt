package com.mystyle.purelive.astra

import android.content.Context
import android.net.Uri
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
    private val tasks = mutableMapOf<String, Transformer>()

    fun convert(call: MethodCall, result: MethodChannel.Result) {
        try {
            val from = File(requireNotNull(call.argument<String>("input"))).canonicalFile
            val to = File(requireNotNull(call.argument<String>("output"))).canonicalFile
            val root = File(context.filesDir, "astra-v1/recordings").canonicalFile
            require(from.parentFile == root && to.parentFile == root)
            require(from.isFile && !to.exists() && to.extension == "mp4")
            require(!tasks.containsKey(from.path))
            val listener = object : Transformer.Listener {
                override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                    if (tasks.remove(from.path) != null) result.success(null)
                }
                override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                    if (tasks.remove(from.path) != null) {
                        result.error("mux", "Export failed", exportException.errorCode)
                    }
                }
            }
            val task = Transformer.Builder(context).addListener(listener).build()
            val item = EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(from))).build()
            tasks[from.path] = task
            try { task.start(item, to.path) } catch (e: Exception) {
                tasks.remove(from.path)
                throw e
            }
        } catch (e: Exception) {
            result.error("mux", e.javaClass.simpleName, null)
        }
    }

    fun dispose() {
        val active = tasks.values.toList()
        tasks.clear()
        active.forEach { it.cancel() }
    }
}
