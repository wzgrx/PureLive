package com.mystyle.purelive.astra

import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.ForwardingAudioSink
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.ArrayBlockingQueue
import kotlin.math.abs
import kotlin.math.roundToInt

/** One per reusable Media3 core. No microphone, new decoder, or network reader.
 * Flutter owns start/stop, the playback thread alone owns sample conversion.
 * Neither thread waits for a consumer to take samples. */
@UnstableApi
internal class PlaybackPcmTap {
    @Volatile private var active: Capture? = null

    fun start(token: Long, rate: Int) {
        require(token > 0 && (rate == 16000 || rate == 24000))
        active = Capture(token, rate)
    }

    fun stop(token: Long? = null) {
        if (token == null || active?.token == token) active = null
    }

    fun read(token: Long): List<List<Any>> {
        val source = checkNotNull(active)
        check(source.token == token && !source.failed)
        val batch = ArrayList<List<Any>>(6)
        source.ready.drainTo(batch, 6)
        return batch
    }

    fun wrap(output: AudioSink): AudioSink = object : ForwardingAudioSink(output) {
        private var input: Format? = null
        private var offsetUs = 0L
        private var partialBytes = 0

        override fun configure(config: AudioSink.AudioSinkConfig) {
            super.configure(config)
            input = config.format
            boundary()
        }

        override fun setOutputStreamOffsetUs(outputStreamOffsetUs: Long) {
            super.setOutputStreamOffsetUs(outputStreamOffsetUs)
            if (offsetUs != outputStreamOffsetUs) boundary()
            offsetUs = outputStreamOffsetUs
        }

        private fun boundary() {
            partialBytes = 0
            active?.reset()
        }

        override fun flush() {
            boundary()
            super.flush()
        }

        override fun reset() {
            boundary()
            input = null
            super.reset()
        }

        override fun handleDiscontinuity() {
            boundary()
            super.handleDiscontinuity()
        }

        override fun handleBuffer(buffer: ByteBuffer, presentationTimeUs: Long, encodedAccessUnitCount: Int): Boolean {
            val source = active
            val start = buffer.position()
            // The sink may accept only a prefix and receive the same buffer again.
            // Never advance Media3's cursor ourselves or emit rejected samples.
            val done = super.handleBuffer(buffer, presentationTimeUs, encodedAccessUnitCount)
            val end = buffer.position()
            val consumedBefore = partialBytes
            partialBytes = if (done) 0 else consumedBefore + end - start
            if (source != null && active === source && !source.failed && end > start) {
                try {
                    val format = checkNotNull(input)
                    check(presentationTimeUs != C.TIME_UNSET && offsetUs != C.TIME_UNSET)
                    val data = buffer.duplicate().order(ByteOrder.LITTLE_ENDIAN)
                    data.limit(end)
                    data.position(start)
                    source.accept(data, format, presentationTimeUs - offsetUs, consumedBefore)
                } catch (_: Exception) {
                    // Translation failure must never take down a working player.
                    source.failed = true
                    source.ready.clear()
                }
            }
            return done
        }
    }

    internal class Capture(val token: Long, val rate: Int) {
        // 24 x 40 ms, at most 46,080 bytes at 24 kHz. Never retain a codec buffer.
        val ready = ArrayBlockingQueue<List<Any>>(24)
        @Volatile var failed = false
        private var block = ByteArray(rate / 25 * 2)
        private var cursor = 0
        private var ptsUs = 0L
        private var expectedUs: Long? = null
        private var gap = false
        private var weight = 0
        private var sum = 0.0
        private var previousRate = 0

        fun reset() {
            ready.clear()
            cursor = 0
            expectedUs = null
            gap = true
            weight = 0
            sum = 0.0
        }

        fun accept(data: ByteBuffer, format: Format, timestampUs: Long, alreadyRead: Int) {
            val channels = format.channelCount
            val hz = format.sampleRate
            val floating = format.pcmEncoding == C.ENCODING_PCM_FLOAT
            check(format.sampleMimeType == MimeTypes.AUDIO_RAW &&
                (floating || format.pcmEncoding == C.ENCODING_PCM_16BIT) &&
                channels in 1..8 && hz in 8000..192000)
            val stride = channels * if (floating) 4 else 2
            check(data.remaining() % stride == 0 && alreadyRead % stride == 0)
            val frames = data.remaining() / stride
            val startUs = timestampUs + alreadyRead / stride * 1000000L / hz
            val expected = expectedUs
            if (expected != null && (previousRate != hz || abs(startUs - expected) > 80000L)) reset()
            if (expectedUs == null) ptsUs = startUs.coerceAtLeast(0)
            previousRate = hz
            expectedUs = startUs + frames * 1000000L / hz
            repeat(frames) {
                var value = 0.0
                repeat(channels) {
                    value += if (floating) data.float.coerceIn(-1f, 1f) * 32767.0 else data.short.toDouble()
                }
                // Weighted integration preserves fractional phases across codec
                // boundaries, e.g. 44.1 kHz stereo to 16 kHz mono.
                value /= channels
                var left = rate
                while (left > 0) {
                    val n = minOf(left, hz - weight)
                    sum += n * value
                    weight += n
                    left -= n
                    if (weight == hz) {
                        val sample = (sum / hz).roundToInt().coerceIn(-32768, 32767)
                        block[cursor++] = sample.toByte()
                        block[cursor++] = (sample shr 8).toByte()
                        sum = 0.0
                        weight = 0
                        if (cursor == block.size) publish()
                    }
                }
            }
        }

        private fun publish() {
            if (!ready.offer(listOf(ptsUs, block, gap))) {
                ready.clear()
                ready.offer(listOf(ptsUs, block, true))
            }
            gap = false
            block = ByteArray(block.size)
            cursor = 0
            ptsUs += 40000L
        }
    }
}
