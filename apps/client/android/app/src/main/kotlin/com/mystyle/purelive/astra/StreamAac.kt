package com.mystyle.purelive.astra

import android.media.MediaCodec
import android.media.MediaFormat
import android.os.Handler
import android.os.Looper
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Executors

/** Decodes only the AAC units already received by the active FLV player.
 * No surface, AudioTrack or upstream connection. All codec work is serialized
 * outside the playback and UI threads. */
@UnstableApi
internal class StreamAac {
    private val work = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var session: Session? = null
    @Volatile private var closed = false

    fun handle(id: Long, call: MethodCall, result: MethodChannel.Result) {
        val token = call.argument<Number>("token")?.toLong()
        if (token == null || token <= 0 || closed) {
            result.error("closed", "Audio input closed", null)
            return
        }
        work.execute {
            val previous = session
            val owns = previous?.id == id && previous.token == token
            try {
                val reply: Any? = when {
                    closed -> null
                    call.method == "pcmStart" -> {
                        val rate = requireNotNull(call.argument<Int>("rate"))
                        require(rate == 16000 || rate == 24000)
                        previous?.release()
                        session = Session(id, token, rate)
                        null
                    }
                    !owns -> null
                    call.method == "pcmStop" -> {
                        previous?.release()
                        session = null
                        null
                    }
                    else -> checkNotNull(previous).read(call)
                }
                main.post { if (!closed) result.success(reply) }
            } catch (_: Exception) {
                if (owns) { previous?.release(); session = null }
                main.post { if (!closed) result.error("audio", "AAC input unavailable", null) }
            }
        }
    }

    fun close() {
        closed = true
        work.execute { session?.release(); session = null }
        work.shutdown()
    }

    private class Session(val id: Long, val token: Long, rate: Int) {
        private val sink = PlaybackPcmTap.Capture(token, rate)
        private var decoder: MediaCodec? = null
        private var header: ByteArray? = null
        private var output: Format? = null
        private val info = MediaCodec.BufferInfo()

        fun release() {
            try { decoder?.release() } catch (_: RuntimeException) {}
            decoder = null
            output = null
        }

        fun read(call: MethodCall): List<List<Any>> {
            val units = requireNotNull(call.argument<List<List<Any>>>("units"))
            require(units.size <= 8)
            if (units.isNotEmpty()) {
                val asc = requireNotNull(call.argument<ByteArray>("asc"))
                require(asc.size in 2..64)
                if (!asc.contentEquals(header)) {
                    val hz = requireNotNull(call.argument<Int>("hz"))
                    val channels = requireNotNull(call.argument<Int>("channels"))
                    require(hz in 8000..96000 && channels in 1..8)
                    release()
                    sink.reset()
                    val input = MediaFormat.createAudioFormat(MimeTypes.AUDIO_AAC, hz, channels)
                    input.setByteBuffer("csd-0", ByteBuffer.wrap(asc))
                    val codec = MediaCodec.createDecoderByType(MimeTypes.AUDIO_AAC)
                    decoder = codec
                    codec.configure(input, null, null, 0)
                    codec.start()
                    header = asc
                }
            }
            val codec = decoder ?: return emptyList()
            for (unit in units) {
                drain(codec)
                val index = codec.dequeueInputBuffer(5000)
                if (index < 0) break
                val bytes = unit[1] as ByteArray
                val pts = (unit[0] as Number).toLong()
                require(bytes.size in 1..16384 && pts >= 0)
                checkNotNull(codec.getInputBuffer(index)).put(bytes)
                codec.queueInputBuffer(index, 0, bytes.size, pts, 0)
            }
            drain(codec)
            return ArrayList<List<Any>>(6).also { sink.ready.drainTo(it, 6) }
        }

        private fun drain(codec: MediaCodec) {
            repeat(16) {
                val index = codec.dequeueOutputBuffer(info, 0)
                if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val format = codec.outputFormat
                    val encoding = if (format.containsKey(MediaFormat.KEY_PCM_ENCODING))
                        format.getInteger(MediaFormat.KEY_PCM_ENCODING) else C.ENCODING_PCM_16BIT
                    output = Format.Builder().setSampleMimeType(MimeTypes.AUDIO_RAW)
                        .setSampleRate(format.getInteger(MediaFormat.KEY_SAMPLE_RATE))
                        .setChannelCount(format.getInteger(MediaFormat.KEY_CHANNEL_COUNT))
                        .setPcmEncoding(encoding).build()
                } else if (index < 0) return
                else try {
                    if (info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                        val data = checkNotNull(codec.getOutputBuffer(index)).order(ByteOrder.LITTLE_ENDIAN)
                        sink.accept(data, checkNotNull(output), info.presentationTimeUs, 0)
                    }
                } finally {
                    codec.releaseOutputBuffer(index, false)
                }
            }
        }
    }
}
