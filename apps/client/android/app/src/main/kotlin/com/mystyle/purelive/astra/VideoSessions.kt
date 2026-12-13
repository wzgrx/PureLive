package com.mystyle.purelive.astra

import android.content.Context
import android.media.audiofx.LoudnessEnhancer
import android.os.Handler
import android.os.Looper
import kotlin.math.pow
import kotlin.math.roundToInt
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import android.net.Uri
import androidx.media3.common.C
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
        .proxy(java.net.Proxy.NO_PROXY)
        .build()

    private val television = context.packageManager.hasSystemFeature(
        android.content.pm.PackageManager.FEATURE_LEANBACK) ||
        (context.resources.configuration.uiMode and android.content.res.Configuration.UI_MODE_TYPE_MASK) ==
        android.content.res.Configuration.UI_MODE_TYPE_TELEVISION
    init {
        channel.setMethodCallHandler(::handle)
        engine.platformViewsController.registry.registerViewFactory("astra/tv-video",
            TvVideoFactory { id, plane -> sessions[id]?.attach(plane) })
    }

    fun pauseOutput(id: Long) {
        sessions[id]?.player?.pause()
    }

    fun borrowVideo(id: Long, view: android.view.TextureView, lost: ()->Unit): (() -> Unit)? =
        if (television) null else sessions[id]?.borrow(view,lost)

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<Number>("id")?.toLong()
        try {
            if (call.method == "discardStandby") {
                discardStandby()
                result.success(null)
                return
            }
            if (call.method == "create") {
                val producer = engine.renderer.createSurfaceProducer()
                try {
                    val hardware = call.argument<Boolean>("hardware") != false
                    val enabled = television || call.argument<Boolean>("compatible") == true
                    val direct = hardware && enabled && call.argument<Boolean>("direct") == true
                    val host = call.argument<String>("proxyHost")
                    val client = if (host == null) mediaHttp else {
                        val port = call.argument<Number>("proxyPort")?.toInt() ?: 0
                        require(port in 1..65535 && host.length in 1..253)
                        val proxy = java.net.Proxy(java.net.Proxy.Type.HTTP,
                            java.net.InetSocketAddress.createUnresolved(host,port))
                        mediaHttp.newBuilder().proxy(proxy).build()
                    }
                    val reuse = call.argument<Boolean>("standby") == true
                    val core = acquire(hardware,direct,reuse)
                    val output = try {
                        Output(producer, hardware, direct, client, core, if (reuse) generation else null)
                    } catch (e: Exception) {
                        core.player.release()
                        throw e
                    }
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
                "texture" -> target.useTexture()
                "frame" -> { target.capture(result); return }
                "input" -> { result.success(target.inputRate());return }
                "metrics" -> { result.success(target.metrics());return }
                "fit" -> target.fit(call.argument<String>("fit") ?: "contain")
                "liveWindow" -> {
                    result.success(target.liveWindow())
                    return
                }
                "behind" -> {
                    val lag = call.argument<Number>("ms")?.toLong() ?: -1L
                    val range = target.liveWindow()
                    if (range == null || lag !in 0L..range[2]) {
                        result.success(false)
                    } else {
                        if (lag == 0L) target.player.seekToDefaultPosition()
                        else target.player.seekTo(range[2] - lag)
                        result.success(true)
                    }
                    return
                }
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
                "listenOnly" -> {
                    result.success(target.listenOnly(call.argument<Boolean>("enabled") == true))
                    return
                }
                "volume" -> {
                    val level = call.argument<Number>("value")!!.toDouble()
                    result.success(target.setVolume(level, call.argument<Number>("trim")?.toInt() ?: 0))
                    return
                }
                "close" -> sessions.remove(id)?.close(call.argument<Boolean>("standby")==true)
                else -> { result.notImplemented(); return }
            }
            result.success(null)
        } catch (e: Exception) {
            result.error("media", e.javaClass.simpleName, null)
        }
    }

    private val idleTimer=Handler(Looper.getMainLooper())
    private var idle: Core? = null
    private val expire=Runnable { discardStandby() }
    private var generation=0L

    fun discardStandby() {
        generation++
        idleTimer.removeCallbacks(expire)
        val previous=idle
        idle=null
        previous?.player?.release()
    }

    private inner class Core(val hardware: Boolean, val direct: Boolean) {
        val videoCodecs = java.util.concurrent.ConcurrentHashMap<String,String>()
        val player: ExoPlayer = run {
            val renderer = DefaultRenderersFactory(context).setEnableDecoderFallback(true)
            renderer.setMediaCodecSelector { mime, secure, tunnel ->
                val choices = MediaCodecSelector.DEFAULT.getDecoderInfos(mime, secure, tunnel)
                if (!mime.startsWith("video/")) return@setMediaCodecSelector choices
                // On earlier releases Media3 derives this classification from
                // component names. Do not present that heuristic as a fact.
                if (android.os.Build.VERSION.SDK_INT >= 29) {
                    for (codec in choices) {
                        if (codec.softwareOnly) videoCodecs[codec.name] = "no"
                        else if (codec.hardwareAccelerated) videoCodecs[codec.name] = "MediaCodec"
                    }
                }
                if (hardware) choices else choices.filter { it.softwareOnly }
            }
            ExoPlayer.Builder(context, renderer).build()
        }
        val defaults = player.trackSelectionParameters
        fun stopForReuse() {
            player.pause()
            player.clearVideoSurface()
            player.stop()
            player.clearMediaItems()
            player.setHandleAudioBecomingNoisy(false)
            player.setAudioAttributes(androidx.media3.common.AudioAttributes.DEFAULT,false)
            player.trackSelectionParameters=defaults
            player.setPlaybackSpeed(1f)
            player.volume=1f
        }
    }

    private fun acquire(hardware: Boolean, direct: Boolean, reusable: Boolean): Core {
        if (!reusable) return Core(hardware,direct)
        generation++
        idleTimer.removeCallbacks(expire)
        val previous=idle
        idle=null
        if (previous != null) {
            if (previous.hardware==hardware && previous.direct==direct) return previous
            previous.player.release()
        }
        return Core(hardware,direct)
    }

    private inner class Output(
        private val texture: TextureRegistry.SurfaceProducer,
        hardware: Boolean,
        private var direct: Boolean,
        client: OkHttpClient,
        private val core: Core,
        private val ticket: Long?
    ) : Player.Listener, TextureRegistry.SurfaceProducer.Callback {
        private val http = OkHttpDataSource.Factory(client)
        private val readBytes=java.util.concurrent.atomic.AtomicLong()
        private var lastStats=0L
        private var statsBytes=0L
        private var codecName: String?=null
        private val videoCodecs = core.videoCodecs
        private val decoderListener=object : androidx.media3.exoplayer.analytics.AnalyticsListener {
            override fun onVideoDecoderInitialized(
                eventTime: androidx.media3.exoplayer.analytics.AnalyticsListener.EventTime,
                decoderName: String, initializedTimestampMs: Long, initializationDurationMs: Long
            ) {
                codecName=decoderName
            }
            override fun onVideoDecoderReleased(
                eventTime: androidx.media3.exoplayer.analytics.AnalyticsListener.EventTime,
                decoderName: String
            ) {
                if (codecName==decoderName) codecName=null
            }
        }

        fun metrics(): Map<String,Any?> {
            val format=player.videoFormat
            val audio=player.audioFormat
            val counts=player.videoDecoderCounters
            counts?.ensureUpdated()
            val now=android.os.SystemClock.elapsedRealtime()
            val elapsed=now-lastStats
            val total=readBytes.get()
            val rate=if(lastStats>0L && elapsed in 200L..5000L && total>0)
                (total-statsBytes)*1000.0/elapsed else null
            lastStats=now
            statsBytes=total
            return mapOf(
                "width" to player.videoSize.width, "height" to player.videoSize.height,
                "codec" to format?.sampleMimeType?.substringAfter('/'),
                "decoder" to codecName,
                "hardware" to codecName?.let { videoCodecs[it] },
                "output" to if (direct) "SurfaceView" else "Texture",
                "fps" to format?.frameRate?.takeIf { it.isFinite() && it>0 }?.toDouble(),
                "audio" to audio?.sampleMimeType?.substringAfter('/'),
                "hz" to audio?.sampleRate, "channels" to audio?.channelCount,
                "dropped" to counts?.droppedBufferCount,
                "decoded" to counts?.let { it.renderedOutputBufferCount.toLong() + it.droppedBufferCount },
                "buffer" to player.totalBufferedDuration / 1000.0, "input" to rate
            )
        }

        private var lastSample=0L
        private var lastBytes=0L
        fun liveWindow(): List<Long>? {
            val current = player.currentPosition
            val timeline = player.currentTimeline
            val index = player.currentMediaItemIndex
            if (index < 0 || index >= timeline.windowCount || player.isPlayingAd) return null
            val window = timeline.getWindow(index, androidx.media3.common.Timeline.Window())
            if (!window.isLive || !window.isSeekable || !window.isDynamic) return null
            val end = window.durationMs
            if (end !in 3000L..604800000L || current !in 0L..end) return null
            return listOf(0L, current, end)
        }

        fun inputRate(): Double? {
            val now=android.os.SystemClock.elapsedRealtime()
            val bytes=readBytes.get()
            val interval=now-lastSample
            val delta=bytes-lastBytes
            lastSample=now
            lastBytes=bytes
            return if (bytes==0L || interval !in 250L..5000L) null else delta*1000.0/interval
        }
        private val meter=object : androidx.media3.datasource.TransferListener {
            override fun onTransferInitializing(source:androidx.media3.datasource.DataSource,
                dataSpec:androidx.media3.datasource.DataSpec, isNetwork:Boolean) {}
            override fun onTransferStart(source:androidx.media3.datasource.DataSource,
                dataSpec:androidx.media3.datasource.DataSpec, isNetwork:Boolean) {}
            override fun onTransferEnd(source:androidx.media3.datasource.DataSource,
                dataSpec:androidx.media3.datasource.DataSpec, isNetwork:Boolean) {}
            override fun onBytesTransferred(source:androidx.media3.datasource.DataSource,
                dataSpec:androidx.media3.datasource.DataSpec, isNetwork:Boolean,bytesTransferred:Int) {
                if(isNetwork && bytesTransferred>0) readBytes.addAndGet(bytesTransferred.toLong())
            }
        }
        // Construct one source factory per room. No previous request headers,
        // proxy, transfer meter or input survive in the reusable player.
        private val sourceFactory = DefaultMediaSourceFactory(
            DefaultDataSource.Factory(context, http).setTransferListener(meter))
        val player = core.player
        private var ended = false
        private var first = false
        private var outputReady = false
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

        override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
            if (!ended && !playWhenReady && (reason == Player.PLAY_WHEN_READY_CHANGE_REASON_AUDIO_FOCUS_LOSS ||
                    reason == Player.PLAY_WHEN_READY_CHANGE_REASON_AUDIO_BECOMING_NOISY)) emit("interrupted")
        }

        override fun onIsPlayingChanged(isPlaying: Boolean) {
            timer.removeCallbacks(waitAudio)
            if (audioOnly && isPlaying && !first) timer.post(waitAudio)
            timer.removeCallbacks(progressCheck)
            previousFrame = -1
            stableSamples = 0
            if (!ended && isPlaying && watchVideo) timer.postDelayed(progressCheck,1500L)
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

        private var trimDb = 0
        private fun releaseBoost() {
            val old = boost
            boost = null
            runCatching { old?.release() }
        }

        fun setVolume(percent: Double, decibels: Int): Boolean {
            volume = percent.coerceIn(0.0, 100.0)
            trimDb = decibels.coerceIn(-12, 12)
            // Reduce in software first. Only the remaining positive trim
            // needs an Android effect. Media3 often has no audio ID at open.
            val amplitude = volume / 100.0 * 10.0.pow(trimDb / 20.0)
            if (amplitude <= 1.0) {
                if (volume == 0.0) player.volume = 0f
                releaseBoost()
                player.volume = amplitude.toFloat()
                return true
            }
            val output = player.audioSessionId
            if (output <= 0) {
                player.volume = (volume / 100.0).toFloat()
                return false
            }
            return try {
                val effect = boost ?: LoudnessEnhancer(output).also { boost = it }
                effect.setTargetGain((2000.0 * kotlin.math.log10(amplitude)).roundToInt())
                effect.enabled = true
                check(effect.enabled)
                player.volume = 1f
                true
            } catch (_: RuntimeException) {
                releaseBoost()
                player.volume = (volume / 100.0).toFloat()
                false
            }
        }

        override fun onAudioSessionIdChanged(audioSessionId: Int) {
            releaseBoost()
            if (!ended && trimDb != 0) setVolume(volume, trimDb)
        }
        private var width = 0
        private var height = 0
        private var aspect = 0.0
        private var fitMode = "contain"
        private var plane: TvVideoPlane? = null
        private val watchVideo = direct && hardware
        private var previousFrame = -1
        private var previousPosition = -1L
        private var stableSamples = 0
        private val progressCheck = object : Runnable {
            override fun run() {
                if (ended || !watchVideo || !player.isPlaying) return
                val counters = player.videoDecoderCounters
                val position = player.currentPosition
                val rate = player.videoFormat?.frameRate ?: -1f
                if (counters != null && first && !audioOnly && player.playbackState == Player.STATE_READY &&
                    (!direct || plane?.surface?.holder?.surface?.isValid == true) &&
                    (rate >= 45f || (rate < 0f && width >= 1920))) {
                    counters.ensureUpdated()
                    val count = counters.renderedOutputBufferCount
                    val delta = position - previousPosition
                    stableSamples = if (count == previousFrame && delta in 500L..3500L) stableSamples+1 else 0
                    previousFrame = count
                    previousPosition = position
                    if (stableSamples >= 4) {
                        stableSamples = 0
                        if (direct) {
                            useTexture()
                        } else {
                            emit("failure", PlaybackException.ERROR_CODE_DECODING_FAILED)
                            return
                        }
                    }
                } else {
                    stableSamples = 0
                    previousFrame = -1
                }
                timer.postDelayed(this,1500L)
            }
        }
        private val surfaceTimeout = Runnable {
            if (direct && !ended && (!first || plane == null)) useTexture()
        }

        private var borrowed: android.view.TextureView? = null
        private var onRetired: (() -> Unit)? = null
        private var hasTexture = true

        fun borrow(view: android.view.TextureView,lost: () -> Unit): (() -> Unit)? {
            if (ended || audioOnly || !first || borrowed != null || !player.playWhenReady) return null
            // After a transfer, use the producer for inline playback too.
            // The old PlatformView may have been detached in the background.
            if (direct) useTexture()
            player.setVideoTextureView(view)
            borrowed=view
            onRetired=lost
            return {
                if (!ended && borrowed===view) {
                    borrowed=null
                    onRetired=null
                    stableSamples=0
                    previousFrame=-1
                    player.clearVideoTextureView(view)
                    if (hasTexture) {
                        if (width>1 && height>1) texture.setSize(width,height)
                        player.setVideoSurface(texture.surface)
                    } else {
                        outputReady=false
                        emit("surfaceLost")
                    }
                }
            }
        }

        fun attach(next: TvVideoPlane): (() -> Unit)? {
            if (ended || !direct) return null
            plane?.let { player.clearVideoSurfaceView(it.surface) }
            plane = next
            next.display(aspect,fitMode,height)
            player.setVideoSurfaceView(next.surface)
            timer.removeCallbacks(surfaceTimeout)
            if (!first) timer.postDelayed(surfaceTimeout,4500L)
            return {
                if (!ended && plane === next) {
                    player.clearVideoSurfaceView(next.surface)
                    plane = null
                    timer.removeCallbacks(surfaceTimeout)
                    timer.postDelayed(surfaceTimeout,1800L)
                }
            }
        }

        private var capturing = false

        fun capture(result: MethodChannel.Result) {
            if (android.os.Build.VERSION.SDK_INT < 24 || capturing || ended || !first ||
                width < 2 || height < 2 || width.toLong() * height > 8847360L || audioOnly) {
                result.success(null)
                return
            }
            val source = if (direct) plane?.surface?.holder?.surface else texture.surface
            if (source == null || !source.isValid) {
                result.success(null)
                return
            }
            val buffer = try {
                android.graphics.Bitmap.createBitmap(width,height,android.graphics.Bitmap.Config.ARGB_8888)
            } catch (_: OutOfMemoryError) {
                result.success(null)
                return
            }
            capturing = true
            try {
                android.view.PixelCopy.request(source,buffer,{ outcome ->
                    if (outcome != android.view.PixelCopy.SUCCESS || ended) {
                        buffer.recycle()
                        capturing = false
                        result.success(null)
                    } else {
                        Thread {
                            val data = try {
                                java.io.ByteArrayOutputStream().use { out ->
                                    if (buffer.compress(android.graphics.Bitmap.CompressFormat.PNG,100,out))
                                        out.toByteArray() else null
                                }
                            } catch (_: Exception) { null }
                              catch (_: OutOfMemoryError) { null }
                              finally { buffer.recycle() }
                            timer.post {
                                capturing = false
                                result.success(if (ended) null else data)
                            }
                        }.start()
                    }
                },timer)
            } catch (_: RuntimeException) {
                buffer.recycle()
                capturing = false
                result.success(null)
            }
        }

        fun fit(mode: String) {
            if (mode !in setOf("cover","fill","contain","scaleDown","fitWidth","fitHeight")) return
            fitMode = mode
            plane?.display(aspect,mode,height)
        }

        fun useTexture() {
            if (!direct || ended) return
            direct = false
            outputReady = false
            previousFrame = -1
            stableSamples = 0
            timer.removeCallbacks(surfaceTimeout)
            plane?.let { player.clearVideoSurfaceView(it.surface) }
            plane = null
            if (width > 1 && height > 1) texture.setSize(width,height)
            player.setVideoSurface(texture.surface)
            emit("textureFallback")
        }

        init {
            texture.setCallback(this)
            texture.setSize(16, 16)
            player.addAnalyticsListener(decoderListener)
            player.addListener(this)
            if (!direct) player.setVideoSurface(texture.surface)
        }

        fun listenOnly(enabled: Boolean): Boolean {
            if (ended || !first || (enabled && player.audioFormat == null)) return false
            if (audioOnly == enabled) return true
            // Retire the external plane before hiding it. A texture can be
            // reattached without keeping a stale SurfaceView above the audio UI.
            if (enabled && direct) useTexture()
            player.trackSelectionParameters = player.trackSelectionParameters
                .buildUpon().setTrackTypeDisabled(C.TRACK_TYPE_VIDEO, enabled).build()
            audioOnly = enabled
            stableSamples = 0
            previousFrame = -1
            return true
        }

        fun open(call: MethodCall) {
            if (call.argument<Boolean>("single") == true) {
                player.setAudioAttributes(androidx.media3.common.AudioAttributes.DEFAULT,
                    call.argument<Boolean>("focus") == true)
                player.setHandleAudioBecomingNoisy(true)
            }
            audioOnly = call.argument<Boolean>("audioOnly") == true
            if (call.argument<Boolean>("direct") == true && !direct) emit("textureFallback")
            if (direct && audioOnly) useTexture()
            if (audioOnly) player.trackSelectionParameters = player.trackSelectionParameters
                .buildUpon().setTrackTypeDisabled(C.TRACK_TYPE_VIDEO, true).build()
            if (direct) {
                timer.removeCallbacks(surfaceTimeout)
                timer.postDelayed(surfaceTimeout,4500L)
            }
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
                player.setMediaSource(sourceFactory.createMediaSource(media.build()))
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
            aspect = (width.toDouble() * size.pixelWidthHeightRatio / height).let {
                if (it.isFinite() && it > 0) it else width.toDouble()/height
            }
            if (direct) plane?.display(aspect,fitMode,height)
            else if (borrowed==null && hasTexture) texture.setSize(width,height)
            if (outputReady) emit("rendered")
        }
        override fun onPlaybackStateChanged(playbackState: Int) {
            if (first && !ended && playbackState == Player.STATE_ENDED) emit("completed")
        }

        override fun onRenderedFirstFrame() {
            if (ended || audioOnly || (direct && plane == null)) return
            timer.removeCallbacks(surfaceTimeout)
            first = true
            outputReady = true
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
        override fun onSurfaceAvailable() {
            hasTexture=true
            if (!ended && !direct && borrowed==null) player.setVideoSurface(texture.surface)
        }
        override fun onSurfaceCleanup() {
            hasTexture=false
            if (ended || direct || borrowed!=null) return
            outputReady = false
            emit("surfaceLost")
            player.clearVideoSurface()
        }
        fun close(keep: Boolean=false) {
            if (ended) return
            val eligible=keep && ticket==generation && first && borrowed==null &&
                player.playerError==null && !audioOnly && direct==core.direct
            ended = true
            val retired=onRetired
            onRetired=null
            borrowed?.let { runCatching { player.clearVideoTextureView(it) } }
            borrowed=null
            retired?.invoke()
            timer.removeCallbacks(progressCheck)
            timer.removeCallbacks(surfaceTimeout)
            plane?.let { player.clearVideoSurfaceView(it.surface) }
            plane = null
            timer.removeCallbacks(stall)
            releaseBoost()
            timer.removeCallbacks(waitAudio)
            player.removeAnalyticsListener(decoderListener)
            player.removeListener(this)
            texture.setCallback(null)
            try {
                if (eligible && runCatching { core.stopForReuse() }.isSuccess &&
                    ticket==generation && idle==null) {
                    idle=core
                    idleTimer.postDelayed(expire,45_000L)
                } else {
                    player.release()
                }
            } finally {
                texture.release()
            }
        }
    }

    fun dispose() {
        discardStandby()
        channel.setMethodCallHandler(null)
        sessions.values.forEach { it.close() }
        sessions.clear()
        mediaHttp.connectionPool.evictAll()
    }
}
