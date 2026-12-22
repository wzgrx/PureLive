package com.mystyle.purelive.astra

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.alexmercerind.mediakitandroidhelper.MediaKitAndroidHelper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

/** Compatibility outputs share the same audio focus request as Media3
 * cells. No decoder or native library is allocated by engine attachment. */
internal class StreamPlaybackHost(
    context: Context,
    engine: FlutterEngine,
    private val focus: WallAudioFocus
) {
    private val application = context.applicationContext
    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "astra/stream-output")
    private val main = Handler(Looper.getMainLooper())
    private val audio = StreamAac()
    private val cells = mutableMapOf<Long, Output>()
    private val waiting = mutableListOf<MethodChannel.Result>()
    private var loaded = false
    private var closed = false

    init { channel.setMethodCallHandler(::handle) }

    private inner class Output(val id: Long) : WallAudioFocus.Cell {
        override fun applyWallGain() {
            if (!closed && cells[id] === this) {
                channel.invokeMethod("gain", mapOf("id" to id, "value" to focus.gain))
            }
        }

        override fun interruptWall() {
            if (closed || cells[id] !== this) return
            cells.remove(id)
            channel.invokeMethod("loss", id)
        }
    }

    private fun prepare(result: MethodChannel.Result) {
        if (loaded) { result.success(true); return }
        waiting.add(result)
        if (waiting.size > 1) return
        thread(name = "astra-stream-load", isDaemon = true) {
            val ok = try {
                MediaKitAndroidHelper.prepare(application)
                true
            } catch (_: LinkageError) {
                false
            } catch (_: RuntimeException) {
                false
            }
            main.post {
                if (!closed) {
                    loaded = ok
                    val replies = waiting.toList()
                    waiting.clear()
                    replies.forEach { it.success(ok) }
                }
            }
        }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (closed) { result.success(null); return }
        if (call.method == "legacyAvc") {
            result.success(android.os.Build.VERSION.SDK_INT <= android.os.Build.VERSION_CODES.P)
            return
        }
        if (call.method == "prepare") { prepare(result); return }
        val id = call.argument<Number>("id")?.toLong()
        if (!loaded || id == null || id <= 0) { result.success(null); return }
        when (call.method) {
            "pcmStart", "pcmRead", "pcmStop" -> audio.handle(id, call, result)
            "join" -> {
                val output = cells.getOrPut(id) { Output(id) }
                if (focus.join(output)) result.success(focus.gain)
                else { cells.remove(id); result.success(null) }
            }
            "leave" -> {
                cells.remove(id)?.let { focus.leave(it, call.argument<Boolean>("switching") == true) }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    fun close() {
        if (closed) return
        closed = true
        channel.setMethodCallHandler(null)
        audio.close()
        cells.values.toList().forEach { focus.leave(it) }
        cells.clear()
        waiting.forEach { it.success(false) }
        waiting.clear()
    }
}
