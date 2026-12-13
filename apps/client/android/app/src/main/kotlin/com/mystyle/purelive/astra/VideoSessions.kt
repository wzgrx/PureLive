package com.mystyle.purelive.astra

import android.content.Context
import android.media.audiofx.LoudnessEnhancer
import android.os.Handler
import android.os.Looper
import kotlin.math.log10
import kotlin.math.roundToInt
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import android.net.Uri
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.okhttp.OkHttpDataSource
import okhttp3.OkHttpClient
import java.util.concurrent.TimeUnit
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry

@UnstableApi
internal class VideoSessions(private val context: Context, private val engine: FlutterEngine) {
    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "astra/media")
    private val sessions = mutableMapOf<Long, Output>()
    // Share connections but keep request headers scoped to a single output.
    private val mediaHttp = OkHttpClient.Builder()
        .connectTimeout(9500, TimeUnit.MILLISECONDS)
        .readTimeout(15, TimeUnit.SECONDS)
        .followSslRedirects(false)
        .build()

    init { channel.setMethodCallHandler(::handle) }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<Number>("id")?.toLong()
        try {
            if (call.method == "create") {
                val producer = engine.renderer.createSurfaceProducer()
                try {
                    val output = Output(producer, call.argument<Boolean>("hardware") != false)
                    sessions[producer.id()] = output
                    result.success(producer.id())
                } catch (err: Exception) {
                    producer.release()
                    throw err
                }
                return
            }
            val target = sessions[id]
            if (target == null) {
                if (call.method == "close") result.success(null)
                else result.error("disposed", "Session ended", null)
                return
            }
            when (call.method) {
                "open" -> target.open(call)
                "position" -> {
                    result.success(listOf(target.player.currentPosition.coerceAtLeast(0L), target.player.duration.coerceAtLeast(0L)))
                    return
                }
                "seek" -> {
                    check(target.player.isCurrentMediaItemSeekable)
                    val ms = call.argument<Number>("ms")!!.toLong()
                    target.player.seekTo(ms.coerceIn(0L, target.player.duration.coerceAtLeast(0L)))
                }
                "rate" -> target.player.setPlaybackSpeed(call.argument<Number>("speed")!!.toFloat().coerceIn(.25f, 4f))
                "pause" -> target.player.playWhenReady = call.argument<Boolean>("paused") != true
                "volume" -> target.setVolume(call.argument<Number>("value")!!.toDouble())
                "close" -> sessions.remove(id)?.close()
                else -> { result.notImplemented(); return }
            }
            result.success(null)
        } catch (e: Exception) {
            result.error("media", e.javaClass.simpleName, null)
        }
    }

    private inner class Output(
        private val texture: TextureRegistry.SurfaceProducer,
        hardware: Boolean
    ) : Player.Listener, TextureRegistry.SurfaceProducer.Callback {
        private val http = OkHttpDataSource.Factory(mediaHttp)
        val player: ExoPlayer
        private var ended = false
        private var first = false
        private var audioOnly = false
        private val waitAudio = object: Runnable {
            override fun run() {
                if (ended || !audioOnly || first || !player.isPlaying) return
                if (player.currentPosition > 0 && player.audioFormat != null) {
                    first = true
                    emit("rendered")
                } else timer.postDelayed(this, 100)
            }
        }

        override fun onIsPlayingChanged(isPlaying: Boolean) {
            timer.removeCallbacks(waitAudio)
            if (audioOnly && isPlaying && !first) timer.post(waitAudio)
        }
        private var resyncCount = 0
        private var boost: LoudnessEnhancer? = null
        private var volume = 100.0
        private val timer = Handler(Looper.getMainLooper())
        private val stall = Runnable {
            if (!ended && first && player.playWhenReady && player.playbackState == Player.STATE_BUFFERING)
                emit("failure", PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT)
        }

        override fun onEvents(player: Player, events: Player.Events) {
            if (!events.containsAny(Player.EVENT_PLAYBACK_STATE_CHANGED, Player.EVENT_PLAY_WHEN_READY_CHANGED)) return
            timer.removeCallbacks(stall)
            if (!ended && first && player.playWhenReady && player.playbackState == Player.STATE_BUFFERING)
                timer.postDelayed(stall, 15000L)
        }

        fun setVolume(percent: Double) {
            volume = percent.coerceIn(0.0, 150.0)
            player.volume = (volume / 100.0).coerceAtMost(1.0).toFloat()
            if (volume <= 100) {
                boost?.enabled = false
                return
            }
            val output = player.audioSessionId
            if (output <= 0) throw IllegalStateException("Audio output not ready")
            val effect = boost ?: LoudnessEnhancer(output).also { boost = it }
            effect.setTargetGain((2000.0 * log10(volume / 100.0)).roundToInt())
            effect.enabled = true
        }

        override fun onAudioSessionIdChanged(audioSessionId: Int) {
            boost?.release()
            boost = null
            if (volume > 100 && audioSessionId > 0) {
                try { setVolume(volume) } catch (_: RuntimeException) { volume = 100.0 }
            }
        }
        private var width = 0
        private var height = 0

        init {
            val renderer = DefaultRenderersFactory(context).setEnableDecoderFallback(true)
            if (!hardware) renderer.setMediaCodecSelector { mime, secure, tunnel ->
                MediaCodecSelector.DEFAULT.getDecoderInfos(mime, secure, tunnel)
                    .filter { it.softwareOnly || !mime.startsWith("video/") }
            }
            val source = DefaultMediaSourceFactory(DefaultDataSource.Factory(context, http))
            player = ExoPlayer.Builder(context, renderer).setMediaSourceFactory(source).build()
            texture.setCallback(this)
            texture.setSize(16, 16)
            player.addListener(this)
            player.setVideoSurface(texture.surface)
        }

        fun open(call: MethodCall) {
            audioOnly = call.argument<Boolean>("audioOnly") == true
            val uri = Uri.parse(call.argument<String>("uri")!!)
            require(uri.scheme in setOf("https", "http", "file", "rtsp", "udp", "rtp"))
            http.setDefaultRequestProperties(call.argument<Map<String,String>>("headers") ?: emptyMap())
            val media = MediaItem.Builder().setUri(uri)
            if (call.argument<Boolean>("hls") == true) media.setMimeType(MimeTypes.APPLICATION_M3U8)
            if (uri.scheme == "rtp" || uri.scheme == "udp") {
                media.setMimeType(MimeTypes.VIDEO_MP2T)
                val source = ProgressiveMediaSource.Factory { DatagramStream(context) }
                    .createMediaSource(media.build())
                player.setMediaSource(source)
            } else {
                player.setMediaItem(media.build())
            }
            player.prepare()
            player.playWhenReady = true
        }

        private fun emit(method: String, code: Int = 0) {
            if (ended) return
            channel.invokeMethod(method, mapOf("id" to texture.id(), "width" to width, "height" to height, "code" to code))
        }

        override fun onVideoSizeChanged(size: VideoSize) {
            if (ended || size.width <= 1 || size.height <= 1) return
            width = size.width
            height = size.height
            texture.setSize(width, height)
            emit("resize")
            if (first) emit("rendered")
        }
        override fun onPlaybackStateChanged(playbackState: Int) {
            if (first && !ended && playbackState == Player.STATE_ENDED) emit("completed")
        }

        override fun onRenderedFirstFrame() {
            first = true
            if (width > 1 && height > 1) emit("rendered")
        }
        override fun onPlayerError(error: PlaybackException) {
            if (ended) return
            // A sliding live playlist may lose a segment while the network stalls.
            // Stay in this session, return to the live edge, and cap recovery.
            if (error.errorCode == PlaybackException.ERROR_CODE_BEHIND_LIVE_WINDOW && resyncCount < 2) {
                resyncCount++
                player.seekToDefaultPosition()
                player.prepare()
            } else {
                emit("failure", error.errorCode)
            }
        }
        override fun onSurfaceAvailable() { if (!ended) player.setVideoSurface(texture.surface) }
        override fun onSurfaceCleanup() { if (!ended) player.clearVideoSurface() }
        fun close() {
            if (ended) return
            ended = true
            timer.removeCallbacks(stall)
            boost?.release()
            boost = null
            timer.removeCallbacks(waitAudio)
            player.removeListener(this)
            texture.setCallback(null)
            try { player.release() } finally { texture.release() }
        }
    }

    fun aspect(): android.util.Rational? {
        val size = sessions.values.firstOrNull()?.player?.videoSize ?: return null
        if (size.width <= 0 || size.height <= 0) return null
        val ratio = (size.width.toDouble() * size.pixelWidthHeightRatio / size.height).coerceIn(0.43, 2.32)
        return android.util.Rational((ratio * 1000).roundToInt(), 1000)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        sessions.values.forEach { it.close() }
        sessions.clear()
        mediaHttp.connectionPool.evictAll()
    }
}
