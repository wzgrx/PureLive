package com.mystyle.purelive.astra

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.util.concurrent.Executors

/** Pull decoded audio from a completed local recording. Only one batch is in
 * flight. Pausing subtitle work never pauses, releases or borrows a player. */
internal class RecordingPcm(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "astra/recording-pcm")
    private val main = Handler(Looper.getMainLooper())
    private val work = Executors.newSingleThreadExecutor()
    @Volatile private var disposed = false
    @Volatile private var cancelled = 0L
    private var session: Reader? = null

    init {
        channel.setMethodCallHandler { call, reply ->
            val id = call.argument<Number>("id")?.toLong()
            if (id == null || id <= 0 || disposed) {
                reply.error("closed", "Recording reader closed", null)
                return@setMethodCallHandler
            }
            if (call.method == "close") cancelled = id
            work.execute {
                try {
                    val value: Any? = when (call.method) {
                        "open" -> {
                            check(session == null && cancelled != id)
                            val next = Reader(id)
                            session = next
                            next.open(requireNotNull(call.argument<String>("path")),
                                call.argument<Number>("offset")?.toLong() ?: 0L)
                            null
                        }
                        "read" -> {
                            val reader = checkNotNull(session)
                            check(reader.id == id)
                            reader.read { disposed || cancelled == id }
                        }
                        "close" -> {
                            release(id)
                            null
                        }
                        else -> error("Unknown recording operation")
                    }
                    main.post { if (!disposed) reply.success(value) }
                } catch (_: Exception) {
                    release(id)
                    main.post { if (!disposed) reply.error("decode", "Recording audio unavailable", null) }
                }
            }
        }
    }

    private fun release(id: Long) {
        val previous = session ?: return
        if (previous.id != id) return
        session = null
        previous.close()
    }

    fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
        work.execute { session?.close(); session = null }
        work.shutdown()
    }

    private class Reader(val id: Long) {
        private val extractor = MediaExtractor()
        private var decoder: MediaCodec? = null
        private var inputDone = false
        private var outputDone = false
        private var origin = 0L
        private val info = MediaCodec.BufferInfo()

        fun open(path: String, offset: Long) {
            val file = File(path)
            require(file.isAbsolute && file.isFile && offset >= 0L)
            FileInputStream(file).use { extractor.setDataSource(it.fd) }
            val index = (0 until extractor.trackCount).first {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
            }
            val input = extractor.getTrackFormat(index)
            extractor.selectTrack(index)
            // Retain an initial audio delay relative to the first video frame.
            // For transport streams this also subtracts a large nonzero origin.
            val video = (0 until extractor.trackCount).firstOrNull {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("video/") == true
            }
            if (video != null) extractor.selectTrack(video)
            origin = extractor.sampleTime.coerceAtLeast(0L)
            if (video != null) extractor.unselectTrack(video)
            if (offset > 0) extractor.seekTo(origin + offset, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            val codec = MediaCodec.createDecoderByType(requireNotNull(input.getString(MediaFormat.KEY_MIME)))
            decoder = codec
            codec.configure(input, null, null, 0)
            codec.start()
        }

        fun read(cancel: () -> Boolean): List<Any>? {
            val codec = checkNotNull(decoder)
            val bytes = ByteArrayOutputStream()
            var pts = 0L
            var rate = 0
            var channels = 0
            val deadline = SystemClock.elapsedRealtime() + 5000
            while (!outputDone && bytes.size() < 32768) {
                check(!cancel() && SystemClock.elapsedRealtime() < deadline)
                if (!inputDone) {
                    val index = codec.dequeueInputBuffer(2000L)
                    if (index >= 0) {
                        val data = checkNotNull(codec.getInputBuffer(index))
                        data.clear()
                        val length = extractor.readSampleData(data, 0)
                        if (length < 0) {
                            inputDone = true
                            codec.queueInputBuffer(index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        } else {
                            codec.queueInputBuffer(index, 0, length, extractor.sampleTime, 0)
                            extractor.advance()
                        }
                    }
                }
                val index = codec.dequeueOutputBuffer(info, 5000L)
                if (index < 0) continue
                try {
                    if (info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                        val format = codec.getOutputFormat(index)
                        val hz = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        val count = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        check(hz in 8000..192000 && count in 1..8 && info.size <= 524288)
                        if (format.containsKey(MediaFormat.KEY_PCM_ENCODING)) {
                            check(format.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_16BIT)
                        }
                        val time = info.presentationTimeUs - origin
                        if (bytes.size() == 0) {
                            pts = time
                            rate = hz
                            channels = count
                        } else {
                            check(rate == hz && channels == count)
                            val expected = pts + bytes.size() * 1000000L / (rate * channels * 2)
                            check(kotlin.math.abs(expected - time) < 80000L)
                        }
                        val block = checkNotNull(codec.getOutputBuffer(index))
                        block.position(info.offset)
                        block.limit(info.offset + info.size)
                        val data = ByteArray(info.size)
                        block.get(data)
                        bytes.write(data)
                    }
                    outputDone = info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
                } finally {
                    codec.releaseOutputBuffer(index, false)
                }
            }
            if (bytes.size() == 0) return null
            return listOf(pts, rate, channels, bytes.toByteArray())
        }

        fun close() {
            val codec = decoder
            decoder = null
            runCatching { codec?.stop() }
            runCatching { codec?.release() }
            runCatching { extractor.release() }
        }
    }
}
