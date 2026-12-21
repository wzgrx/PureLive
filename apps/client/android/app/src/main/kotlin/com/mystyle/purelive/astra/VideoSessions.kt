package com.mystyle.purelive.astra

import android.content.Context
import android.media.audiofx.LoudnessEnhancer
import android.os.Handler
import android.os.Looper
import kotlin.math.pow
import kotlin.math.roundToInt
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import androidx.media3.exoplayer.source.MergingMediaSource
import android.net.Uri
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.Tracks
import androidx.media3.common.text.CueGroup
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.okhttp.OkHttpDataSource
import okhttp3.OkHttpClient
import java.util.concurrent.TimeUnit
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry

@UnstableApi
internal class VideoSessions(private val context: Context, private val engine: FlutterEngine) {
    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "astra/media")
    private val recordingPcm = RecordingPcm(engine.dartExecutor.binaryMessenger)
    private val sessions = mutableMapOf<Long, Output>()
    private val wallAudio = WallAudioFocus(context)
    private val otherStreams = StreamPlaybackHost(context, engine, wallAudio)
    // Share connections but keep request headers scoped to a single output.
    private val mediaHttp = OkHttpClient.Builder()
        .connectTimeout(9500, TimeUnit.MILLISECONDS)
        .readTimeout(15, TimeUnit.SECONDS)
        .followSslRedirects(false)
        .proxy(java.net.Proxy.NO_PROXY)
        .build()

    @Suppress("DEPRECATION")
    private val television = context.packageManager.hasSystemFeature(
        android.content.pm.PackageManager.FEATURE_LEANBACK) ||
        context.packageManager.hasSystemFeature(android.content.pm.PackageManager.FEATURE_TELEVISION) ||
        (context.getSystemService(Context.UI_MODE_SERVICE) as? android.app.UiModeManager)?.currentModeType ==
            android.content.res.Configuration.UI_MODE_TYPE_TELEVISION ||
        (context.resources.configuration.uiMode and android.content.res.Configuration.UI_MODE_TYPE_MASK) ==
        android.content.res.Configuration.UI_MODE_TYPE_TELEVISION
    init {
        channel.setMethodCallHandler(::handle)
        engine.platformViewsController.registry.registerViewFactory("astra/tv-video",
            TvVideoFactory { id, plane -> sessions[id]?.attach(plane) })
    }

    // onPause can leave a picture visible (PiP or split screen). Stop
    // expecting frames only when the activity window actually disappears.
    private var windowVisible = false
    fun windowVisibility(visible: Boolean) {
        windowVisible = visible
        sessions.values.forEach { it.refreshFrameChecks() }
    }

    fun pauseOutput(id: Long) {
        sessions[id]?.player?.pause()
    }

    fun borrowVideo(id: Long, view: android.view.TextureView, geometry: (Double)->Unit,
                    lost: ()->Unit): (() -> Unit)? =
        if (television) null else sessions[id]?.borrow(view,geometry,lost)

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<Number>("id")?.toLong()
        try {
            if (call.method == "discardStandby") {
                discardStandby()
                result.success(null)
                return
            }
            if (call.method == "create") {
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
                val cells = (call.argument<Number>("cells")?.toInt() ?: 0).coerceIn(0, 9)
                val bytes = call.argument<Number>("forwardBytes")?.toInt() ?: (24 shl 20)
                val reuse = cells == 0 && call.argument<Boolean>("standby") == true
                val core = acquire(hardware,direct,reuse,cells,bytes)
                var producer: TextureRegistry.SurfaceProducer? = null
                val session = try {
                    val texture = engine.renderer.createSurfaceProducer()
                    producer = texture
                    texture.setSize(16, 16)
                    // Flutter's GL producer lazily creates its Surface, but release()
                    // assumes it exists even when TV output never used the texture.
                    if (texture is TextureRegistry.GLTextureConsumer) texture.surface
                    val output = Output(texture, hardware, direct, client, core, if (reuse) generation else null)
                    texture.id().also { sessions[it] = output }
                } catch (error: Exception) {
                    try { core.player.release() } catch (cleanup: Exception) { error.addSuppressed(cleanup) }
                    try { producer?.release() } catch (cleanup: Exception) { error.addSuppressed(cleanup) }
                    throw error
                }
                result.success(session)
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
                "subtitleSnapshot" -> {
                    result.success(target.subtitleSnapshot())
                    return
                }
                "subtitleWatch" -> target.watchSubtitles(
                    requireNotNull(call.argument<Number>("token")).toLong(),
                    call.argument<Boolean>("enabled") == true
                )
                "pcmStart", "pcmRead", "pcmStop" -> {
                    val token = requireNotNull(call.argument<Number>("token")).toLong()
                    when (call.method) {
                        "pcmStart" -> target.pcm.start(token, call.argument<Number>("rate")?.toInt() ?: 0)
                        "pcmStop" -> target.pcm.stop(token)
                        else -> {
                            if (target.player.playbackState == Player.STATE_ENDED) {
                                result.success(null)
                            } else if (!target.player.isPlaying) {
                                result.success(emptyList<Any>())
                            } else {
                                result.success(target.pcm.read(token))
                            }
                            return
                        }
                    }
                }
                "bufferLimit" -> target.bufferLimit(
                    call.argument<Number>("cells")?.toInt() ?: 0,
                    call.argument<Number>("forwardBytes")?.toInt() ?: (24 shl 20)
                )
                "texture" -> target.useTexture()
                "frame" -> {
                    target.capture(result, call.argument<Number>("maxEdge")?.toInt())
                    return
                }
                "input" -> { result.success(target.inputRate());return }
                "metrics" -> { result.success(target.metrics());return }
                "fit" -> target.fit(call.argument<String>("fit") ?: "contain")
                "liveWindow" -> {
                    result.success(target.liveWindow(call.argument<Number>("epoch")?.toInt()))
                    return
                }
                "behind" -> {
                    val lag = call.argument<Number>("ms")?.toLong() ?: -1L
                    val range = target.liveWindow(call.argument<Number>("epoch")?.toInt())
                    val clock = call.argument<Number>("mediaMs")?.toLong()
                    if (range == null || lag !in 0L..range[2]) {
                        result.success(false)
                    } else if (clock != null) {
                        // Use the latest origin in the same main-loop turn as seekTo.
                        // A rolling manifest can advance during a slider gesture.
                        val origin = range.getOrNull(3)?.minus(range[1])
                        if (origin == null || clock < origin || clock >= origin + range[2]) {
                            result.success(false)
                        } else {
                            target.player.seekTo(clock - origin)
                            result.success(true)
                        }
                    } else {
                        if (lag == 0L) target.player.seekToDefaultPosition()
                        else target.player.seekTo(range[2] - lag)
                        result.success(true)
                    }
                    return
                }
                "position" -> {
                    result.success(listOf(target.player.currentPosition.coerceAtLeast(0L), target.clockDuration()))
                    return
                }
                "archiveWindow" -> target.enterArchive(
                    Uri.parse(call.argument<String>("uri")!!), call.argument<Number>("ms")!!.toLong())
                "seek" -> {
                    val duration = target.player.duration
                    check(target.player.isCurrentMediaItemSeekable && duration > 0)
                    val ms = call.argument<Number>("ms")!!.toLong()
                    target.seekWithin(ms.coerceIn(0L, duration))
                }
                "rate" -> target.player.setPlaybackSpeed(call.argument<Number>("speed")!!.toFloat().coerceIn(.25f, 4f))
                "pause" -> target.setPlaying(call.argument<Boolean>("paused") != true)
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

    private inner class Core(val hardware: Boolean, val direct: Boolean, cells: Int, bytes: Int) {
        val load = PlaybackLoadControl.create(context, cells, bytes)
        val videoCodecs = java.util.concurrent.ConcurrentHashMap<String,String>()
        val pcm = PlaybackPcmTap()
        val player: ExoPlayer = run {
            val renderer = object : DefaultRenderersFactory(context) {
                override fun buildAudioSink(
                    context: Context, enableFloatOutput: Boolean, enableAudioOutputPlaybackParams: Boolean
                ): AudioSink? = super.buildAudioSink(context, enableFloatOutput, enableAudioOutputPlaybackParams)
                    ?.let(pcm::wrap)
            }.setEnableDecoderFallback(true)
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
            ExoPlayer.Builder(context, renderer).setLoadControl(load).build()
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

    private fun acquire(hardware: Boolean, direct: Boolean, reusable: Boolean, cells: Int, bytes: Int): Core {
        if (!reusable) return Core(hardware,direct,cells,bytes)
        generation++
        idleTimer.removeCallbacks(expire)
        val previous=idle
        idle=null
        if (previous != null) {
            if (previous.hardware==hardware && previous.direct==direct) {
                previous.load.adjust(cells, bytes)
                return previous
            }
            previous.player.release()
        }
        return Core(hardware,direct,cells,bytes)
    }

    private inner class Output(
        private val texture: TextureRegistry.SurfaceProducer,
        hardware: Boolean,
        private var direct: Boolean,
        client: OkHttpClient,
        private val core: Core,
        private val ticket: Long?
    ) : Player.Listener, TextureRegistry.SurfaceProducer.Callback, WallAudioFocus.Cell {
        val pcm get() = core.pcm
        fun bufferLimit(cells: Int, bytes: Int) = core.load.adjust(cells, bytes)

        private val http = OkHttpDataSource.Factory(client)
        private val readBytes=java.util.concurrent.atomic.AtomicLong()
        private var lastStats=0L
        private var statsBytes=0L
        private var codecName: String?=null
        private val videoCodecs = core.videoCodecs
        private val decoderListener=object : androidx.media3.exoplayer.analytics.AnalyticsListener {
            // Player.Listener's parameterless first-frame callback cannot
            // distinguish a late buffer from the Surface that was replaced.
            override fun onRenderedFirstFrame(
                eventTime: androidx.media3.exoplayer.analytics.AnalyticsListener.EventTime,
                output: Any, renderTimeMs: Long
            ) {
                confirmFrame(output, renderTimeMs)
            }

            override fun onVideoDecoderInitialized(
                eventTime: androidx.media3.exoplayer.analytics.AnalyticsListener.EventTime,
                decoderName: String, initializedTimestampMs: Long, initializationDurationMs: Long
            ) {
                resetProgress()
                codecName=decoderName
            }
            override fun onVideoDecoderReleased(
                eventTime: androidx.media3.exoplayer.analytics.AnalyticsListener.EventTime,
                decoderName: String
            ) {
                if (codecName==decoderName) codecName=null
            }
        }

        private var announcedRate = 0
        private fun validRate(value: Float?) = value?.takeIf { it.isFinite() && it in 10f..240f }

        // Reuse callbacks already received from Media3. Report only changes
        // to the format, never measured output fps or display refreshes.
        private fun publishFrameRate() {
            if (ended || failed || audioOnly || !windowVisible || !player.isPlaying) return
            val rate = validRate(player.videoFormat?.frameRate)?.let { (it * 1000).roundToInt() } ?: 0
            if (announcedRate == rate) return
            announcedRate = rate
            emit("frameRate", rate)
        }

        fun metrics(): Map<String,Any?> {
            val format=player.videoFormat
            val audio=player.audioFormat
            val counts=player.videoDecoderCounters
            counts?.ensureUpdated()
            val now=android.os.SystemClock.elapsedRealtime()
            // Absolute counters. Other readers (e.g. display matching) must
            // not shorten the interval observed by the playback info panel.
            val sampling = counts != null && !audioOnly && !ended && !failed &&
                windowVisible && outputReady && player.isPlaying && power?.isInteractive != false && hasOutput()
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
                "fps" to validRate(format?.frameRate)?.toDouble(),
                "audio" to audio?.sampleMimeType?.substringAfter('/'),
                "hz" to audio?.sampleRate, "channels" to audio?.channelCount,
                "renderClock" to if (sampling) now else null,
                "renderEpoch" to renderEpoch,
                "mediaPositionMs" to if (sampling) player.currentPosition else null,
                "rendered" to counts?.renderedOutputBufferCount,
                "playbackRate" to player.playbackParameters.speed.toDouble(),
                "dropped" to counts?.droppedBufferCount,
                "decoded" to counts?.let { it.renderedOutputBufferCount.toLong() + it.droppedBufferCount },
                "buffer" to player.totalBufferedDuration / 1000.0, "input" to rate
            )
        }

        private var lastSample=0L
        private var lastBytes=0L
        fun liveWindow(epoch: Int?): List<Long>? {
            // A drag begun before an in-place recovery must not seek inside
            // a replacement window, even if it reuses the same time range.
            if (ended || failed || awaitingLiveReset || epoch != resyncCount) return null
            val current = player.currentPosition
            val timeline = player.currentTimeline
            val index = player.currentMediaItemIndex
            if (index < 0 || index >= timeline.windowCount || player.isPlayingAd) return null
            val window = timeline.getWindow(index, androidx.media3.common.Timeline.Window())
            if (!window.isLive || !window.isSeekable || !window.isDynamic) return null
            val end = window.durationMs
            if (end !in 3000L..604800000L || current !in 0L..end) return null
            // Only expose a stable timeline when the stream supplies an origin.
            // The seek API continues to use relative positions in this window.
            val origin = window.windowStartTimeMs
            val offset = window.positionInFirstPeriodMs
            return when {
                origin in 1L..253402300799999L -> listOf(0L, current, end, origin + current)
                window.firstPeriodIndex == window.lastPeriodIndex && offset >= 0L ->
                    listOf(0L, current, end, offset + current)
                else -> listOf(0L, current, end)
            }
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
        private var wall = false
        private var wallFocus = false
        private var noisy = false
        private var first = false
        private var outputReady = false
        private var audioOnly = false
        private var pairedAudio = false
        private var audioSelected = false
        private var detectVoice = false
        private var sourceVoice = false
        private var voiceStart = C.TIME_UNSET
        private val waitAudio = object: Runnable {
            override fun run() {
                if (ended || failed || first || !player.isPlaying || (!audioOnly && !detectVoice)) return
                val position = player.currentPosition
                if (position > 0 && player.audioFormat != null) {
                    if (detectVoice && !audioOnly) {
                        // A video track remains a video input even if its decoder
                        // is slow, unsupported or not currently selected.
                        val tracks = player.currentTracks
                        if (tracks.groups.any { it.type == C.TRACK_TYPE_VIDEO }) return
                        if (!tracks.isTypeSelected(C.TRACK_TYPE_AUDIO)) {
                            voiceStart = C.TIME_UNSET
                            timer.postDelayed(this, 100)
                            return
                        }
                        if (voiceStart == C.TIME_UNSET || position < voiceStart) voiceStart = position
                        if (position - voiceStart < 300L) {
                            timer.postDelayed(this, 100)
                            return
                        }
                        sourceVoice = true
                        audioOnly = true
                        cancelSurfaceTimeout()
                    }
                    first = true
                    emit("rendered")
                } else {
                    voiceStart = C.TIME_UNSET
                    timer.postDelayed(this, 100)
                }
            }
        }

        override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
            armSurfaceTimeout()
            if (!ended && wall && !playWhenReady) leaveWallAudio()
            if (!ended && !playWhenReady && (reason == Player.PLAY_WHEN_READY_CHANGE_REASON_AUDIO_FOCUS_LOSS ||
                    reason == Player.PLAY_WHEN_READY_CHANGE_REASON_AUDIO_BECOMING_NOISY)) emit("interrupted")
        }

        override fun onIsPlayingChanged(isPlaying: Boolean) {
            timer.removeCallbacks(waitAudio)
            voiceStart = C.TIME_UNSET
            if ((audioOnly || detectVoice) && isPlaying && !first) timer.post(waitAudio)
            refreshFrameChecks()
        }

        fun refreshFrameChecks() {
            timer.removeCallbacks(progressCheck)
            resetProgress()
            armSurfaceTimeout()
            if (!ended && !failed && windowVisible && player.isPlaying && watchVideo) {
                timer.postDelayed(progressCheck, 1500L)
            }
        }
        private var resyncCount = 0
        private var awaitingLiveReset = false
        private var boost: LoudnessEnhancer? = null
        private var volume = 100.0
        private val timer = Handler(Looper.getMainLooper())
        private var stallArmed = false
        private fun waitingForMedia() = !ended && !failed && first && player.playWhenReady &&
            player.playbackState == Player.STATE_BUFFERING
        private val stall = Runnable {
            stallArmed = false
            if (waitingForMedia()) emit("failure", PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT,"bufferingStall")
        }

        private fun updateStallDeadline(restart: Boolean = false) {
            val waiting = waitingForMedia()
            if (stallArmed && (!waiting || restart)) {
                timer.removeCallbacks(stall)
                stallArmed = false
            }
            if (waiting && !stallArmed) stallArmed = timer.postDelayed(stall, 15000L)
        }

        override fun onEvents(player: Player, events: Player.Events) {
            publishFrameRate()
            if (!events.containsAny(Player.EVENT_PLAYBACK_STATE_CHANGED, Player.EVENT_PLAY_WHEN_READY_CHANGED)) return
            updateStallDeadline()
        }

        private var trimDb = 0
        private fun releaseBoost() {
            val old = boost
            boost = null
            runCatching { old?.release() }
        }

        private fun noisyWhenAudible(enabled: Boolean) {
            if (noisy == enabled) return
            player.setHandleAudioBecomingNoisy(enabled)
            noisy = enabled
        }

        private fun leaveWallAudio(switching: Boolean = false) {
            wallAudio.leave(this, switching)
            // A receiver teardown error must not suppress the interruption
            // or failure event that retires this output in Dart.
            runCatching { noisyWhenAudible(false) }
        }

        // Join before enabling play or raising the gain. Silent previews
        // never take focus or pause just because headphones were unplugged.
        private fun routeWallAudio(playing: Boolean): Boolean {
            if (!playing || volume <= 0.0 || ended || failed || player.playbackState == Player.STATE_ENDED) {
                leaveWallAudio(switching = playing && volume == 0.0)
                return true
            }
            if (wallFocus && !wallAudio.join(this)) {
                interruptWall()
                return false
            }
            noisyWhenAudible(true)
            return true
        }

        fun setPlaying(playing: Boolean) {
            if (wall && playing) {
                if (!routeWallAudio(true)) return
                applyVolume()
            }
            player.playWhenReady = playing
            if (wall && !playing) leaveWallAudio()
        }

        override fun interruptWall() {
            if (!wall || ended || failed) return
            runCatching { player.volume = 0f }
            runCatching { player.pause() }
            leaveWallAudio()
            emit("interrupted")
        }

        override fun applyWallGain() {
            if (wallFocus && !ended && !failed && player.playWhenReady) applyVolume()
        }

        fun setVolume(percent: Double, decibels: Int): Boolean {
            volume = percent.coerceIn(0.0, 100.0)
            trimDb = decibels.coerceIn(-12, 12)
            if (wall && !routeWallAudio(player.playWhenReady)) return false
            return applyVolume()
        }

        private fun applyVolume(): Boolean {
            // Reduce in software first. Only the remaining positive trim
            // needs an Android effect. Media3 often has no audio ID at open.
            val factor = when {
                wall && (failed || ended) -> 0.0
                wallFocus -> wallAudio.gain
                else -> 1.0
            }
            val level = volume / 100.0 * factor
            val amplitude = level * 10.0.pow(trimDb / 20.0)
            if (amplitude <= 1.0) {
                if (level == 0.0) player.volume = 0f
                releaseBoost()
                player.volume = amplitude.toFloat()
                return true
            }
            val output = player.audioSessionId
            if (output <= 0) {
                player.volume = level.toFloat()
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
                player.volume = level.toFloat()
                false
            }
        }

        override fun onAudioSessionIdChanged(audioSessionId: Int) {
            releaseBoost()
            if (!ended && trimDb != 0) applyVolume()
        }
        private var width = 0
        private var height = 0
        private var aspect = 0.0
        private var fitMode = "contain"
        private var plane: TvVideoPlane? = null
        private val attachedPlanes = linkedSetOf<TvVideoPlane>()
        private var planeAvailable = false
        private var textureTarget: android.view.Surface? = null
        private var resizingTexture = false
        private var outputSince = android.os.SystemClock.elapsedRealtime()
        // TV normally uses Flutter's texture. A SurfaceView is optional and
        // can be replaced even while the same player continues to advance.
        private var watchVideo = television || (direct && hardware)
        private val power = context.getSystemService(Context.POWER_SERVICE) as? android.os.PowerManager
        private var failed = false
        private var previousFrame = -1
        private var previousPosition = -1L
        private var stableSamples = 0
        private var frozenSamples = 0
        private var sampledAt = 0L

        private var renderEpoch = 0L
        override fun onPlaybackParametersChanged(playbackParameters: androidx.media3.common.PlaybackParameters) {
            resetProgress()
        }

        private fun resetProgress() {
            renderEpoch++
            previousFrame = -1
            previousPosition = -1L
            stableSamples = 0
            frozenSamples = 0
            sampledAt = 0L
        }

        override fun onPositionDiscontinuity(
            oldPosition: Player.PositionInfo, newPosition: Player.PositionInfo, reason: Int
        ) {
            resetProgress()
            // A seek made while still buffering may not change playbackState.
            // Its replacement input must not inherit an almost-expired timer.
            if (reason == Player.DISCONTINUITY_REASON_SEEK) updateStallDeadline(restart = true)
        }

        private fun currentSurface(): android.view.Surface? = when {
            borrowed != null -> null
            direct -> if (planeAvailable) plane?.surface?.holder?.surface else null
            hasTexture -> textureTarget
            else -> null
        }

        private fun hasOutput() = currentSurface()?.isValid == true

        private val progressCheck = object : Runnable {
            override fun run() {
                if (ended || failed || !windowVisible || !watchVideo || !player.isPlaying) return
                publishFrameRate()
                val counters = player.videoDecoderCounters
                val format = player.videoFormat
                val rate = validRate(format?.frameRate)
                if (!audioOnly && power?.isInteractive != false && hasOutput() &&
                    format != null && counters != null &&
                    player.playbackState == Player.STATE_READY &&
                    !(format.frameRate > 0f && format.frameRate < 12f)) {
                    counters.ensureUpdated()
                    val count = counters.renderedOutputBufferCount
                    val position = player.currentPosition
                    val delta = position - previousPosition
                    // The media clock can advance with audio alone. Ignore seeks,
                    // decoder resets and long gaps between main-thread callbacks.
                    val now = android.os.SystemClock.elapsedRealtime()
                    val elapsed = now - sampledAt
                    val regular = sampledAt > 0L && elapsed in 1200L..3000L
                    sampledAt = now
                    val expected = elapsed * player.playbackParameters.speed
                    val advancing = regular && previousFrame >= 0 && count >= previousFrame &&
                        delta >= expected * 0.3f && delta <= expected * 2.5f
                    stableSamples = if (advancing && (count == previousFrame || !outputReady)) {
                        stableSamples + 1
                    } else 0
                    // A stuck output can also stop the audio clock. Only act
                    // after eight consecutive ready samples with media queued.
                    // A seek, background, speed change or late tick breaks it.
                    frozenSamples = if (regular && first && outputReady &&
                        delta == 0L && count == previousFrame && player.totalBufferedDuration >= 2000L) {
                        frozenSamples + 1
                    } else 0
                    previousFrame = count
                    previousPosition = position
                    val limit = if (rate != null && rate >= 45f) 4 else 6
                    if (frozenSamples >= 8) {
                        emit("failure", PlaybackException.ERROR_CODE_TIMEOUT,"playbackStall")
                    } else if (stableSamples >= limit) {
                        // The application owns the bounded decoder and line retries.
                        if (direct) useTexture() else emit("failure", PlaybackException.ERROR_CODE_DECODING_FAILED,"videoStall")
                    }
                } else resetProgress()
                if (!failed && !ended && player.isPlaying) timer.postDelayed(this, 1500L)
            }
        }

        private var surfaceTimeout: Runnable? = null

        private fun cancelSurfaceTimeout() {
            surfaceTimeout?.let { timer.removeCallbacks(it) }
            surfaceTimeout = null
        }

        private fun expectingFrame(): Boolean {
            if (ended || failed || !windowVisible || outputReady || audioOnly ||
                borrowed != null || !player.playWhenReady) return false
            // Dart handles initial buffering. A direct plane can fail to
            // attach before the first frame. For later texture handoffs,
            // count only time spent playing, never network buffering.
            return if (direct) !hasOutput() || player.isPlaying
                   else first && player.isPlaying
        }

        private fun armSurfaceTimeout(delay: Long = if (direct) 4500L else 8000L) {
            cancelSurfaceTimeout()
            if (!expectingFrame()) return
            val expectedOutput = outputRevision
            val check = Runnable {
                if (outputRevision != expectedOutput || !expectingFrame() || power?.isInteractive == false)
                    return@Runnable
                // A still-mounted SurfaceView may have lost its Surface.
                // Give its replacement texture a fresh deadline, including
                // on phones that don't run the continuous TV watchdog.
                if (direct) useTexture()
                else emit("failure", PlaybackException.ERROR_CODE_DECODING_FAILED,"videoOutput")
            }
            surfaceTimeout = check
            timer.postDelayed(check, delay)
        }

        // PixelCopy and PNG compression finish asynchronously. Invalidate
        // both stages when an output is replaced, even if its id is reused.
        private var outputRevision = 0L
        private fun invalidateOutput(fallback: Boolean = false) {
            outputRevision++
            outputSince = android.os.SystemClock.elapsedRealtime()
            resetProgress()
            val visible = outputReady
            outputReady = false
            if (fallback) emit("textureFallback") else if (visible) emit("surfaceLost")
            armSurfaceTimeout()
        }

        private val surfaceChanges = object : android.view.SurfaceHolder.Callback {
            override fun surfaceCreated(holder: android.view.SurfaceHolder) {
                if (plane?.surface?.holder !== holder) return
                outputSince = android.os.SystemClock.elapsedRealtime()
                planeAvailable = true
                armSurfaceTimeout()
            }
            override fun surfaceChanged(holder: android.view.SurfaceHolder, format: Int, width: Int, height: Int) {}
            override fun surfaceDestroyed(holder: android.view.SurfaceHolder) {
                if (plane?.surface?.holder !== holder) return
                planeAvailable = false
                invalidateOutput()
            }
        }

        private fun detachPlane() {
            val old = plane ?: return
            plane = null
            planeAvailable = false
            try {
                old.surface.holder.removeCallback(surfaceChanges)
            } finally {
                player.clearVideoSurfaceView(old.surface)
            }
        }

        private fun bindTexture(creating: Boolean = false) {
            if (ended || failed || direct || borrowed != null || !hasTexture || resizingTexture) return
            resizingTexture = true
            try {
                if (width > 1 && height > 1 && (texture.width != width || texture.height != height)) {
                    texture.setSize(width, height)
                }
                if (!hasTexture) return
                // SurfaceProducer may change the backing Surface on resize
                // without sending a separate cleanup/available callback.
                val target = texture.surface
                if (target == null || !target.isValid) {
                    if (textureTarget != null) {
                        textureTarget = null
                        invalidateOutput()
                        player.clearVideoSurface()
                    }
                    return
                }
                if (textureTarget === target) return
                if (textureTarget != null) invalidateOutput()
                textureTarget = target
                outputSince = android.os.SystemClock.elapsedRealtime()
                player.setVideoSurface(target)
                armSurfaceTimeout()
            } catch (error: RuntimeException) {
                // Before create returns there is no Dart session to receive
                // a failure event. Let the creator release this core instead.
                if (creating) throw error
                emit("failure", PlaybackException.ERROR_CODE_DECODING_FAILED,"videoOutput")
            } finally {
                resizingTexture = false
            }
        }

        private var borrowed: android.view.TextureView? = null
        private var overlayGeometry: ((Double)->Unit)? = null
        private var onRetired: (() -> Unit)? = null
        private var hasTexture = true

        fun borrow(view: android.view.TextureView, geometry: (Double)->Unit, lost: () -> Unit): (() -> Unit)? {
            if (ended || failed || audioOnly || !first || !outputReady || !hasOutput() ||
                borrowed != null || !player.playWhenReady) return null
            // After a transfer, use the producer for inline playback too.
            // The old PlatformView may have been detached in the background.
            if (direct) useTexture()
            if (failed) return null
            textureTarget = null
            borrowed=view
            invalidateOutput()
            try {
                geometry(aspect)
                player.setVideoTextureView(view)
            } catch (_: RuntimeException) {
                // setVideoTextureView can fail after detaching the producer.
                // Always rebind even if its Surface object was reused.
                returnVideo(view)
                return null
            }
            overlayGeometry=geometry
            onRetired=lost
            return { returnVideo(view) }
        }

        private fun returnVideo(view: android.view.TextureView) {
            if (ended || borrowed !== view) return
            borrowed=null
            overlayGeometry=null
            onRetired=null
            invalidateOutput()
            try {
                player.clearVideoTextureView(view)
                bindTexture()
            } catch (_: RuntimeException) {
                emit("failure", PlaybackException.ERROR_CODE_DECODING_FAILED,"videoOutput")
            }
        }

        private fun showPlane(next: TvVideoPlane) {
            try {
                invalidateOutput()
                detachPlane()
                plane = next
                next.display(aspect, fitMode, height)
                next.surface.holder.addCallback(surfaceChanges)
                planeAvailable = next.surface.holder.surface?.isValid == true
                player.setVideoSurfaceView(next.surface)
                armSurfaceTimeout()
            } catch (_: RuntimeException) {
                useTexture()
            }
        }

        fun attach(next: TvVideoPlane): (() -> Unit)? {
            if (ended || failed || !direct) return null
            attachedPlanes.add(next)
            showPlane(next)
            return {
                attachedPlanes.remove(next)
                if (!ended && direct && plane === next) {
                    // Fullscreen may temporarily cover a retained inline view.
                    // Only the latest surviving view can reclaim this output.
                    val previous = attachedPlanes.lastOrNull()
                    if (!failed && previous != null) showPlane(previous)
                    else {
                        invalidateOutput()
                        try {
                            detachPlane()
                            armSurfaceTimeout(1800L)
                        } catch (_: RuntimeException) {
                            useTexture()
                        }
                    }
                }
            }
        }

        private var capturing = false

        fun capture(result: MethodChannel.Result, maxEdge: Int?) {
            if (android.os.Build.VERSION.SDK_INT < 24 || capturing || ended || failed || !outputReady || !hasOutput() ||
                width < 2 || height < 2 || width.toLong() * height > 8847360L || audioOnly) {
                result.success(null)
                return
            }
            val revision = outputRevision
            fun current() = revision == outputRevision && !ended && !failed && outputReady && hasOutput()
            val source = currentSurface()
            if (source == null || !source.isValid) {
                result.success(null)
                return
            }
            // PixelCopy scales to the destination. A backdrop needs neither
            // a second full-size bitmap nor a full-resolution PNG.
            val longest = maxOf(width, height)
            val scale = if (maxEdge != null && maxEdge in 1 until longest)
                maxEdge.toDouble() / longest else 1.0
            val buffer = try {
                android.graphics.Bitmap.createBitmap(
                    (width * scale).roundToInt().coerceAtLeast(1),
                    (height * scale).roundToInt().coerceAtLeast(1),
                    android.graphics.Bitmap.Config.ARGB_8888
                )
            } catch (_: OutOfMemoryError) {
                result.success(null)
                return
            }
            capturing = true
            try {
                android.view.PixelCopy.request(source,buffer,{ outcome ->
                    if (outcome != android.view.PixelCopy.SUCCESS || !current()) {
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
                                result.success(if (current()) data else null)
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
            if (!direct || ended || failed) return
            direct = false
            attachedPlanes.clear()
            invalidateOutput(fallback = true)
            try {
                detachPlane()
                bindTexture()
            } catch (_: RuntimeException) {
                emit("failure", PlaybackException.ERROR_CODE_DECODING_FAILED,"videoOutput")
            }
        }

        init {
            texture.setCallback(this)
            player.addAnalyticsListener(decoderListener)
            player.addListener(this)
            if (!direct) bindTexture(creating = true)
        }

        fun listenOnly(enabled: Boolean): Boolean {
            if (ended || failed || !first || (enabled && player.audioFormat == null)) return false
            if (audioOnly == enabled) return true
            // Retire the external plane before hiding it. A texture can be
            // reattached without keeping a stale SurfaceView above the audio UI.
            if (enabled && direct) useTexture()
            if (failed) return false
            player.trackSelectionParameters = player.trackSelectionParameters
                .buildUpon().setTrackTypeDisabled(C.TRACK_TYPE_VIDEO, enabled).build()
            audioOnly = enabled
            invalidateOutput()
            return true
        }

        // Media3 can immediately echo seekTo's target while the replacement
        // stream is still buffering. Keep the last confirmed clock in Dart.
        // Normal startup and rebuffering without a seek retain their duration.
        private var waitingForSeekClock = false

        fun clockDuration(): Long {
            if (waitingForSeekClock) {
                val state = player.playbackState
                if (state != Player.STATE_READY && state != Player.STATE_ENDED) return 0L
                waitingForSeekClock = false
            }
            return player.duration.coerceAtLeast(0L)
        }

        fun seekWithin(position: Long) {
            player.seekTo(position)
            waitingForSeekClock = true
        }

        private var archiveBase: Uri? = null
        fun enterArchive(uri: Uri, position: Long) {
            val root = checkNotNull(archiveBase)
            require(!ended && first && position >= 0L && uri.scheme == root.scheme &&
                uri.authority == root.authority && uri.query == null && uri.fragment == null &&
                uri.pathSegments.firstOrNull() == root.pathSegments.firstOrNull() &&
                (uri == root || (uri.pathSegments.size == 3 && uri.pathSegments[1] == "archive" &&
                    uri.lastPathSegment?.matches(Regex("[0-9]{1,5}[.]m3u8")) == true)))
            // Keep the same surface, audio focus, volume, speed and playWhenReady.
            val item = MediaItem.Builder().setUri(uri).setMimeType(MimeTypes.APPLICATION_M3U8).build()
            invalidateOutput()
            resetProgress()
            player.setMediaSource(sourceFactory.createMediaSource(item), position)
            waitingForSeekClock = true
            player.prepare()
            updateStallDeadline(restart = true)
        }

        fun open(call: MethodCall) {
            wall = call.argument<Boolean>("wall") == true
            wallFocus = wall && call.argument<Boolean>("focus") == true
            if (call.argument<Boolean>("single") == true) {
                wallAudio.releaseIfIdle()
                player.setAudioAttributes(androidx.media3.common.AudioAttributes.DEFAULT,
                    call.argument<Boolean>("focus") == true)
                player.setHandleAudioBecomingNoisy(true)
            }
            audioOnly = call.argument<Boolean>("audioOnly") == true
            detectVoice = !audioOnly && call.argument<Boolean>("detectVoice") == true
            sourceVoice = false
            voiceStart = C.TIME_UNSET
            // A long archive can advance its audio clock without rendering
            // another frame on a phone texture, including in software mode.
            if (!audioOnly && call.argument<Boolean>("watchReplayFrames") == true) watchVideo = true
            if (call.argument<Boolean>("direct") == true && !direct) emit("textureFallback")
            if (direct && audioOnly) useTexture()
            if (audioOnly) player.trackSelectionParameters = player.trackSelectionParameters
                .buildUpon().setTrackTypeDisabled(C.TRACK_TYPE_VIDEO, true).build()
            if (direct) armSurfaceTimeout()
            val uri = Uri.parse(call.argument<String>("uri")!!)
            require(uri.scheme in setOf("https", "http", "file", "rtsp", "udp", "rtp", "srt"))
            http.setDefaultRequestProperties(call.argument<Map<String,String>>("headers") ?: emptyMap())
            if (uri.scheme == "http" && uri.host == "127.0.0.1" && uri.port > 0 &&
                uri.pathSegments.size == 2 && uri.lastPathSegment == "master.m3u8") archiveBase = uri
            val media = MediaItem.Builder().setUri(uri)
            if (call.argument<Boolean>("hls") == true) media.setMimeType(MimeTypes.APPLICATION_M3U8)
            val sound = call.argument<String>("audioFile")?.let { Uri.parse(it) }
            if (sound != null) {
                require(!audioOnly && !detectVoice && sound != uri && listOf(uri, sound).all {
                    it.scheme == "https" && !it.host.isNullOrEmpty() && it.userInfo == null &&
                        it.fragment == null && it.port == -1
                })
                // Both URLs are complete fMP4 resources for this same part.
                // Merge their timelines in one player. Keep the video duration
                // even when the AAC track is shorter by a fraction of a second.
                pairedAudio = true
                val video = media.setMimeType(MimeTypes.VIDEO_MP4).build()
                val audio = MediaItem.Builder().setUri(sound).setMimeType(MimeTypes.AUDIO_MP4).build()
                player.setMediaSource(MergingMediaSource(true, false,
                    sourceFactory.createMediaSource(video), sourceFactory.createMediaSource(audio)))
            } else if (uri.scheme in setOf("rtp", "udp", "srt")) {
                media.setMimeType(MimeTypes.VIDEO_MP2T)
                val source = ProgressiveMediaSource.Factory {
                    val transport: androidx.media3.datasource.DataSource =
                        if (uri.scheme == "srt") LiveSrtSource() else DatagramStream(context)
                    transport.also { it.addTransferListener(meter) }
                }.createMediaSource(media.build())
                player.setMediaSource(source)
            } else {
                val source = sourceFactory.createMediaSource(media.build())
                val position = call.argument<Number>("broadcastStartMs")?.toLong()
                if (position != null) {
                    require(position in 0L..604800000L && uri.scheme in setOf("http", "https"))
                    player.setMediaSource(source, position)
                } else {
                    player.setMediaSource(source)
                }
            }
            player.prepare()
            setPlaying(true)
        }

        private fun emit(method: String, code: Int = 0, fault: String? = null) {
            if (ended || failed) return
            if (method == "failure") {
                failed = true
                if (wall) {
                    runCatching { player.volume = 0f }
                    leaveWallAudio()
                }
            }
            val data=mutableMapOf<String,Any>("id" to texture.id(), "width" to width, "height" to height,
                "code" to code, "voice" to sourceVoice, "aspect" to aspect)
            if (method=="failure") {
                // Send fixed categories only. Media3 exceptions can include
                // URLs, device details or parts of the original request.
                data["fault"]=fault ?: "native"
                data["audioOnly"]=audioOnly || sourceVoice
                data["overlay"]=borrowed!=null
                data["direct"]=direct
            }
            channel.invokeMethod(method,data)
        }

        // The surface-only player has no native subtitle view. Keep selection
        // in Media3 and observe only the text the user is already playing.
        private var subtitleToken = 0L
        private var captionTrack: Map<String, String>? = null

        fun subtitleSnapshot(): Map<String, String>? {
            for ((groupIndex, group) in player.currentTracks.groups.withIndex()) {
                if (group.type != C.TRACK_TYPE_TEXT) continue
                for (index in 0 until group.length) {
                    if (!group.isTrackSelected(index) || !group.isTrackSupported(index)) continue
                    val format = group.getTrackFormat(index)
                    val mime = format.sampleMimeType ?: continue
                    if (mime != MimeTypes.TEXT_VTT && mime != MimeTypes.TEXT_SSA &&
                        mime != MimeTypes.APPLICATION_MP4VTT && mime != MimeTypes.APPLICATION_TX3G &&
                        mime != MimeTypes.APPLICATION_CEA608 && mime != MimeTypes.APPLICATION_CEA708 &&
                        mime != MimeTypes.APPLICATION_TTML && mime != MimeTypes.APPLICATION_SUBRIP) continue
                    val language = format.language.orEmpty().take(48)
                    return mapOf("track" to "media3.$groupIndex.$index.$language",
                        "language" to language, "codec" to mime)
                }
            }
            return null
        }

        fun watchSubtitles(token: Long, enabled: Boolean) {
            if (ended || failed || token <= 0L) return
            if (!enabled) {
                if (subtitleToken == token) {
                    subtitleToken = 0L
                    captionTrack = null
                }
                return
            }
            subtitleToken = token
            captionTrack = subtitleSnapshot()
            sendCaption(player.currentCues)
        }

        override fun onTracksChanged(tracks: Tracks) {
            if (subtitleToken == 0L || ended || failed) return
            val current = subtitleSnapshot()
            if (current == captionTrack) return
            captionTrack = current
            // An old CueGroup may still belong to the previous selection.
            sendCaption(null)
        }

        override fun onCues(cueGroup: CueGroup) {
            if (subtitleToken == 0L || ended || failed) return
            sendCaption(cueGroup)
        }

        private fun sendCaption(group: CueGroup?) {
            val text = if (captionTrack == null || group == null) "" else
                group.cues.asSequence().mapNotNull { it.text?.toString()?.trim()?.take(2048) }
                    .filter { it.isNotEmpty() }.take(4).joinToString("\n").take(4096)
            val pts = group?.presentationTimeUs?.takeIf { it >= 0 }
                ?: player.currentPosition.coerceAtLeast(0L) * 1000L
            channel.invokeMethod("subtitleFrame", mapOf("id" to texture.id(),
                "token" to subtitleToken, "selection" to captionTrack, "text" to text, "pts" to pts))
        }

        override fun onVideoSizeChanged(size: VideoSize) {
            if (ended || failed || size.width <= 1 || size.height <= 1) return
            val pixelRatio = size.pixelWidthHeightRatio.takeIf { it.isFinite() && it in 0.01f..100f } ?: 1f
            val nextAspect = size.width.toDouble() * pixelRatio / size.height
            val changed = width != size.width || height != size.height || aspect != nextAspect
            width = size.width
            height = size.height
            aspect = nextAspect
            if (changed) {
                outputRevision++
                resetProgress()
                armSurfaceTimeout()
            }
            if (borrowed != null) {
                if (changed && !audioOnly) {
                    overlayGeometry?.invoke(aspect)
                    emit("overlayGeometry")
                }
                return
            }
            if (direct) {
                try {
                    plane?.display(aspect,fitMode,height)
                } catch (_: RuntimeException) {
                    // A format change can race a disappearing platform view.
                    // Rebind the current output, never a previous room's view.
                    useTexture()
                    return
                }
            } else bindTexture()
            publishVideoFrame()
        }
        override fun onPlaybackStateChanged(playbackState: Int) {
            if (pairedAudio && playbackState == Player.STATE_READY && !ended && !failed && !audioSelected) {
                if (!player.currentTracks.isTypeSelected(C.TRACK_TYPE_AUDIO)) {
                    emit("failure", PlaybackException.ERROR_CODE_DECODING_FAILED, "decoderRuntime")
                    return
                }
                audioSelected = true
                publishVideoFrame()
            }
            if (wall && !ended && playbackState == Player.STATE_ENDED) leaveWallAudio()
            if (awaitingLiveReset && playbackState == Player.STATE_READY && !ended && !failed) {
                awaitingLiveReset = false
                emit("liveWindowReset", resyncCount)
            }
            if (first && !ended && playbackState == Player.STATE_ENDED) emit("completed")
        }

        private fun confirmFrame(output: Any, renderTimeMs: Long) {
            if (ended || failed || audioOnly || output !== currentSurface() || !hasOutput() ||
                renderTimeMs > 0 && renderTimeMs < outputSince) return
            resetProgress()
            cancelSurfaceTimeout()
            outputReady = true
            publishVideoFrame()
        }

        private fun publishVideoFrame() {
            if (pairedAudio && !audioSelected) return
            if (!outputReady || ended || failed || audioOnly || !hasOutput() || width <= 1 || height <= 1) return
            first = true
            // Media3 can render the first image while still buffering. Dart's
            // startup deadline ends here, even if no state event follows.
            updateStallDeadline()
            emit("rendered")
        }
        override fun onPlayerError(error: PlaybackException) {
            if (ended || failed) return
            // A sliding live playlist may lose a segment while the network stalls.
            // Stay in this session, return to the live edge, and cap recovery.
            if (error.errorCode == PlaybackException.ERROR_CODE_BEHIND_LIVE_WINDOW) {
                if (resyncCount < 2) {
                    resyncCount++
                    awaitingLiveReset = true
                    resetProgress()
                    try {
                        player.seekToDefaultPosition()
                        if (!ended && !failed) {
                            player.prepare()
                            updateStallDeadline(restart = true)
                        }
                        return
                    } catch (_: RuntimeException) {
                        // A retiring timeline can reject the seek or prepare.
                        // Surface one failure to the owner, not another retry.
                    }
                }
                awaitingLiveReset = false
                emit("failure", error.errorCode, "liveWindow")
                return
            }
            val fault=when (error.errorCode) {
                in 2000..2999 -> "transport"
                PlaybackException.ERROR_CODE_DECODER_INIT_FAILED -> "decoderInit"
                PlaybackException.ERROR_CODE_DECODING_FAILED -> "decoderRuntime"
                PlaybackException.ERROR_CODE_AUDIO_TRACK_INIT_FAILED,
                PlaybackException.ERROR_CODE_AUDIO_TRACK_WRITE_FAILED -> "audioOutput"
                else -> "native"
            }
            emit("failure", error.errorCode, fault)
        }
        override fun onSurfaceAvailable() {
            hasTexture = true
            bindTexture()
        }
        override fun onSurfaceCleanup() {
            hasTexture=false
            textureTarget=null
            if (ended || failed || direct || borrowed!=null) return
            invalidateOutput()
            try {
                player.clearVideoSurface()
            } catch (_: RuntimeException) {
                // A failed detach belongs to this decoder. Do not let the
                // SurfaceProducer callback terminate the activity.
                emit("failure", PlaybackException.ERROR_CODE_DECODING_FAILED,"videoOutput")
            }
        }
        fun close(keep: Boolean=false) {
            if (ended) return
            ended = true
            pcm.stop()
            subtitleToken = 0L
            captionTrack = null
            var pooled = false
            var cleanupError: Exception? = null
            fun cleanup(action: () -> Unit) {
                try { action() } catch (error: Exception) {
                    // Continue detaching the remaining listeners and surfaces.
                    // A partially detached player must never enter standby.
                    if (cleanupError == null) cleanupError = error
                }
            }
            try {
                if (wall) cleanup { leaveWallAudio() }
                val eligible = keep && !failed && ticket == generation && first &&
                    borrowed == null && !audioOnly && direct == core.direct
                val retired = onRetired
                val view = borrowed
                onRetired = null
                overlayGeometry = null
                borrowed = null
                timer.removeCallbacks(progressCheck)
                cancelSurfaceTimeout()
                timer.removeCallbacks(stall)
                timer.removeCallbacks(waitAudio)
                cleanup { player.removeAnalyticsListener(decoderListener) }
                cleanup { player.removeListener(this) }
                cleanup { texture.setCallback(null) }
                textureTarget = null
                attachedPlanes.clear()
                if (view != null) cleanup { player.clearVideoTextureView(view) }
                cleanup { detachPlane() }
                cleanup { retired?.invoke() }
                releaseBoost()
                if (eligible && cleanupError == null && player.playerError == null &&
                    ticket == generation && idle == null && windowVisible &&
                    runCatching { core.stopForReuse() }.isSuccess &&
                    ticket == generation && idle == null && idleTimer.postDelayed(expire,45_000L)) {
                    idle = core
                    pooled = true
                }
            } finally {
                try {
                    if (!pooled) player.release()
                } finally {
                    texture.release()
                }
            }
            cleanupError?.let { throw it }
        }
    }

    fun dispose() {
        windowVisible = false
        runCatching { otherStreams.close() }
        wallAudio.close()
        channel.setMethodCallHandler(null)
        recordingPcm.dispose()
        val pending = sessions.values.toList()
        sessions.clear()
        // One failed codec teardown must not strand the other wall tiles.
        runCatching { discardStandby() }
        pending.forEach { output ->
            runCatching { output.close() }.onFailure {
                android.util.Log.w("PureLive", "Video teardown: " + it.javaClass.simpleName)
            }
        }
        mediaHttp.connectionPool.evictAll()
    }
}
