package com.mystyle.purelive.astra

import android.content.Context
import android.graphics.Matrix
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.system.Os
import android.system.OsConstants
import android.view.Surface
import com.cloudwebrtc.webrtc.FlutterWebRTCPlugin
import com.cloudwebrtc.webrtc.utils.EglUtils
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors
import org.webrtc.EglBase
import org.webrtc.EglRenderer
import org.webrtc.GlRectDrawer
import org.webrtc.RendererCommon
import org.webrtc.VideoFrame
import org.webrtc.VideoFrameDrawer
import org.webrtc.VideoTrack
import kotlin.math.roundToInt

// EglRenderer clears the entire surface before each draw. Keep one encoder
// and one timeline even when the sender rotates or changes resolution.
private class FitFrame : VideoFrameDrawer() {
    @Volatile var receivedFrame = false
        private set

    override fun drawFrame(frame: VideoFrame, drawer: RendererCommon.GlDrawer, matrix: Matrix?,
                           x: Int, y: Int, width: Int, height: Int) {
        val w = frame.rotatedWidth
        val h = frame.rotatedHeight
        if (w <= 0 || h <= 0 || width <= 0 || height <= 0) return
        receivedFrame = true
        val scale = minOf(width.toDouble() / w, height.toDouble() / h)
        val fitW = (w * scale).roundToInt().coerceIn(1, width)
        val fitH = (h * scale).roundToInt().coerceIn(1, height)
        super.drawFrame(frame, drawer, matrix, x + (width - fitW) / 2, y + (height - fitH) / 2, fitW, fitH)
    }
}

// WebRTC track access belongs to the engine thread. Only prepare and drain
// the Surface encoder on the worker, never queue a copy of each video frame.
internal class MirrorRecorder(private val context: Context, private val engine: FlutterEngine) {
    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "astra/mirror_movie")
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var active: Take? = null
    private var detached = false

    init {
        channel.setMethodCallHandler { call, result ->
            try {
                val owner = requireNotNull(call.argument<String>("owner"))
                require(owner.matches(Regex("[0-9]{1,24}")))
                when (call.method) {
                    "start" -> start(call, owner, result)
                    "stop" -> {
                        val take = requireNotNull(active)
                        require(take.owner == owner)
                        finish(take) { saved ->
                            if (saved) result.success(null)
                            else result.error("stop", "Mirror recorder did not finish", null)
                        }
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                result.error("invalid", "Invalid mirror recording request", null)
            }
        }
    }

    private fun start(call: MethodCall, owner: String, result: MethodChannel.Result) {
        check(active == null && !detached)
        val peer = requireNotNull(call.argument<String>("peer"))
        val id = requireNotNull(call.argument<String>("track"))
        val file = File(requireNotNull(call.argument<String>("path")))
        val library = call.argument<String>("library")
        val width = requireNotNull(call.argument<Int>("width"))
        val height = requireNotNull(call.argument<Int>("height"))
        require(peer.isNotEmpty() && id.isNotEmpty() && file.name == "$owner.mp4.part")
        require(width in 2..8192 && height in 2..8192 && width % 2 == 0 && height % 2 == 0)
        val take = Take(owner)
        active = take
        worker.execute {
            val prepared = runCatching {
                require(file.absoluteFile == file.canonicalFile)
                recordingLocation(context, file, library)
                take.prepare(file, width, height)
            }.isSuccess
            main.post {
                if (detached) return@post
                if (take.closing) {
                    // A stop can overtake prepare. Resolve the pending start
                    // without attaching the sink or starting another drain.
                    result.error("cancelled", "Mirror recording stopped during setup", null)
                    return@post
                }
                val attached = prepared && runCatching {
                    val plugin = requireNotNull(engine.plugins.get(FlutterWebRTCPlugin::class.java) as? FlutterWebRTCPlugin)
                    require(plugin.getLocalTrack(id) == null)
                    val video = plugin.getTrackForId(id, peer) as VideoTrack
                    video.addSink(take.renderer)
                    take.track = video
                }.isSuccess
                if (attached) {
                    result.success(null)
                } else {
                    finish(take) { result.error("start", "No available mirror encoder or video track", null) }
                }
            }
        }
    }

    private fun finish(take: Take, after: (Boolean) -> Unit = {}) {
        // If preparation failed, its cleanup may still be draining when
        // the sender disconnects. Both replies must wait for the same close.
        take.onClosed.add(after)
        if (take.closing) return
        take.closing = true
        runCatching { take.track?.removeSink(take.renderer) }
        take.track = null
        worker.execute {
            val saved = take.close()
            main.post {
                active = null
                if (!detached) take.onClosed.forEach { it(saved) }
            }
        }
    }

    fun detach() {
        detached = true
        channel.setMethodCallHandler(null)
        active?.let { if (!it.closing) finish(it) }
        worker.shutdown()
    }

    private inner class Take(val owner: String) {
        private val frames = FitFrame()
        val renderer = EglRenderer("PureLive-Mirror", frames)
        private var discardHeader: (() -> Unit)? = null
        var track: VideoTrack? = null
        val onClosed = mutableListOf<(Boolean) -> Unit>()
        var closing = false
        private var writer: MediaRecorder? = null
        private var surface: Surface? = null
        private var started = false
        @Volatile private var failed = false

        // Preserve the original resolution where supported. A constrained
        // hardware codec can reject portrait or non-aligned dimensions.
        @Suppress("DEPRECATION")
        private fun encoder(fd: java.io.FileDescriptor, width: Int, height: Int): MediaRecorder {
            val recorder = if (Build.VERSION.SDK_INT >= 31) MediaRecorder(context) else MediaRecorder()
            try {
                recorder.setVideoSource(MediaRecorder.VideoSource.SURFACE)
                recorder.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                recorder.setVideoEncoder(MediaRecorder.VideoEncoder.H264)
                recorder.setVideoSize(width, height)
                recorder.setVideoFrameRate(30)
                recorder.setVideoEncodingBitRate((width * height * 5).coerceIn(1_000_000, 6_000_000))
                recorder.setOutputFile(fd)
                recorder.prepare()
                return recorder
            } catch (error: Exception) {
                recorder.release()
                throw error
            }
        }

        fun prepare(file: File, width: Int, height: Int) {
            val fd = Os.open(file.path, OsConstants.O_CREAT or OsConstants.O_EXCL or OsConstants.O_RDWR, 0x180)
            val recorder = try {
                // MediaRecorder can write a nonempty MP4 header before any
                // frame arrives. Only remove our own exclusively created file.
                val created = Os.fstat(fd)
                discardHeader = {
                    val current = Os.lstat(file.path)
                    if (created.st_dev == current.st_dev && created.st_ino == current.st_ino) {
                        file.delete()
                    }
                }
                val sizes = linkedSetOf(width to height)
                for (edge in listOf(1920, 1280, 640)) {
                    val scale = minOf(1.0, edge.toDouble() / maxOf(width, height))
                    fun aligned(side: Int) = ((side * scale / 16).roundToInt().coerceAtLeast(1)) * 16
                    sizes.add(aligned(width) to aligned(height))
                }
                sizes.firstNotNullOf { (w, h) ->
                    Os.ftruncate(fd, 0)
                    Os.lseek(fd, 0, OsConstants.SEEK_SET)
                    runCatching { encoder(fd, w, h) }.getOrNull()
                }.also { writer = it }
            } finally {
                Os.close(fd)
            }
            recorder.setOnErrorListener { _, _, _ -> main.post {
                if (active === this && !closing && !detached) {
                    failed = true
                    channel.invokeMethod("failed", owner)
                }
            } }
            surface = recorder.surface
            renderer.init(EglUtils.getRootEglBaseContext(), EglBase.CONFIG_RECORDABLE, GlRectDrawer())
            renderer.setFpsReduction(30f)
            renderer.createEglSurface(requireNotNull(surface))
            recorder.start()
            started = true
        }

        fun close(): Boolean {
            runCatching { renderer.release() }
            val saved = started && runCatching { requireNotNull(writer).stop() }.isSuccess
            runCatching { writer?.release() }
            runCatching { surface?.release() }
            if (!saved && !frames.receivedFrame) runCatching { discardHeader?.invoke() }
            return saved && !failed
        }
    }
}
