package com.mystyle.purelive

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.os.Build
import io.flutter.plugin.common.MethodCall
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Streaming AAC (raw AU with explicit ASC, or ADTS) -> 16 kHz Mono Float32 PCM decoder
 * (`pure_live/aac_pcm_decoder`) backed by Android's [MediaCodec].
 *
 * Guarantees:
 * - Strictly monotonic `sessionId` ownership: stale sessions can never hijack `open`, `decode`,
 *   `recover`, `reset`, `flush`, or `close`, and taking ownership always flushes/recreates codec state.
 * - Atomic `recover` under a single lock prevents any async race between close and re-open.
 * - Supports raw AAC access units with full AudioSpecificConfig (`csd-0`) including HE-AAC/HE-AACv2
 *   (AOT 5 / 29) without ADTS 2-bit profile truncation, plus ADTS fallback.
 * - Every dequeued input/output buffer index is deterministically returned or released.
 * - Exact sample-counter PTS calculation avoids cumulative integer division drift over multi-hour streams,
 *   and checks actual MediaCodec output PCM encoding (`PCM_16BIT` and `PCM_FLOAT`).
 */
internal class AacPcmDecoderChannel {
    private val lock = Any()

    @Volatile
    private var disposed = false

    private var codec: MediaCodec? = null
    private var highestSessionId: Int = 0
    private var activeSessionId: Int = 0
    private var configuredRate = 0
    private var configuredChannels = 0
    private var configuredProfile = 0
    private var configuredAsc: ByteArray? = null
    private var outputRate = 48000
    private var outputChannels = 2
    private var outputPcmEncoding = AudioFormat.ENCODING_PCM_16BIT
    private var ptsBaseUs = 0L
    private var samplesAtCurrentRate = 0L
    private var samplesPerAacFrame = 1024L
    private var ptsSampleRate = 0

    // Streaming speech front-end & resampler state carried across MediaCodec output buffers:
    // - 1-pole 80 Hz DC/wind-rumble high-pass filter
    // - 31-tap Blackman-windowed sinc anti-aliasing FIR low-pass filter (fc = 6.8 kHz)
    // - Noise-gated gentle speech AGC + soft peak limiter on 16 kHz output
    private var resamplePos = 0.0
    private var prevSample = 0.0f
    private var prevPrevSample = 0.0f
    private var hasPrevSample = false
    private var resamplerSrcRate = 0
    private var hpPrevIn = 0.0f
    private var hpPrevOut = 0.0f
    private var hpAlpha = 0.9895f
    private val firHistory = FloatArray(30)
    private val firCoeffs = FloatArray(31)
    private var firReady = false
    private var agcRms = 0.08f
    private var agcGain = 1.0f

    private data class DecodeOutcome(
        val pcm: ByteArray,
        val firstOutputPtsUs: Long,
        val droppedFrames: Int,
        val outputSampleRate: Int,
        val outputChannels: Int,
        val discontinuity: Boolean,
        val owned: Boolean,
    ) {
        fun toMap(): Map<String, Any> = mapOf(
            "pcm" to pcm,
            "firstOutputPtsUs" to firstOutputPtsUs,
            "droppedFrames" to droppedFrames,
            "outputSampleRate" to outputSampleRate,
            "outputChannels" to outputChannels,
            "discontinuity" to discontinuity,
            "owned" to owned,
        )
    }

    companion object {
        private const val TARGET_RATE = 16000
        private val ADTS_SAMPLE_RATES = intArrayOf(
            96000, 88200, 64000, 48000, 44100, 32000,
            24000, 22050, 16000, 12000, 11025, 8000, 7350,
        )
    }

    fun beginDispose() {
        disposed = true
    }

    fun handle(call: MethodCall): Any? {
        if (disposed) {
            return when (call.method) {
                "decodeWithMeta", "flush" -> DecodeOutcome(
                    pcm = ByteArray(0),
                    firstOutputPtsUs = -1L,
                    droppedFrames = 0,
                    outputSampleRate = outputRate,
                    outputChannels = outputChannels,
                    discontinuity = false,
                    owned = false,
                ).toMap()
                "decode" -> ByteArray(0)
                "open", "recover", "reset", "close" -> false
                else -> NotImplemented
            }
        }
        return when (call.method) {
            "open" -> {
                val sessionId = call.argument<Number>("sessionId")?.toInt() ?: 0
                val sr = call.argument<Number>("sampleRate")?.toInt() ?: 48000
                val ch = call.argument<Number>("channels")?.toInt() ?: 2
                val aot = call.argument<Number>("audioObjectType")?.toInt() ?: 0
                val asc = call.argument<ByteArray>("asc")
                synchronized(lock) {
                    // Strictly monotonic: closed or older session IDs can never re-open or hijack ownership.
                    if (disposed || sessionId <= 0 || sessionId <= highestSessionId) {
                        return@synchronized false
                    }
                    releaseLocked()
                    highestSessionId = sessionId
                    activeSessionId = sessionId
                    resetPtsTimelineLocked()
                    outputPcmEncoding = AudioFormat.ENCODING_PCM_16BIT
                    val effectiveAot = resolveAot(aot, asc)
                    ensureCodecLocked(sr, ch, effectiveAot, asc, forceReconfigure = true)
                    true
                }
            }

            "recover" -> {
                val sessionId = call.argument<Number>("sessionId")?.toInt() ?: 0
                val sr = call.argument<Number>("sampleRate")?.toInt() ?: 48000
                val ch = call.argument<Number>("channels")?.toInt() ?: 2
                val aot = call.argument<Number>("audioObjectType")?.toInt() ?: 0
                val asc = call.argument<ByteArray>("asc")
                synchronized(lock) {
                    if (disposed || sessionId <= 0 || sessionId != activeSessionId) {
                        return@synchronized false
                    }
                    releaseLocked()
                    resetPtsTimelineLocked()
                    outputPcmEncoding = AudioFormat.ENCODING_PCM_16BIT
                    val effectiveAot = resolveAot(aot, asc)
                    ensureCodecLocked(sr, ch, effectiveAot, asc, forceReconfigure = true)
                    true
                }
            }

            "decode" -> {
                val sessionId = call.argument<Number>("sessionId")?.toInt() ?: 0
                val bytes = call.argument<ByteArray>("bytes") ?: ByteArray(0)
                val asc = call.argument<ByteArray>("asc")
                val rawFrame = call.argument<Boolean>("rawFrame") ?: false
                val sr = call.argument<Number>("sampleRate")?.toInt() ?: 0
                val ch = call.argument<Number>("channels")?.toInt() ?: 0
                val aot = call.argument<Number>("audioObjectType")?.toInt() ?: 0
                synchronized(lock) {
                    if (disposed || sessionId <= 0 || sessionId != activeSessionId) {
                        return@synchronized ByteArray(0)
                    }
                    decodeWithRecoveryLocked(bytes, asc, rawFrame, sr, ch, aot).pcm
                }
            }

            "decodeWithMeta" -> {
                val inputPtsUs = call.argument<Number>("ptsUs")?.toLong()
                val sessionId = call.argument<Number>("sessionId")?.toInt() ?: 0
                val bytes = call.argument<ByteArray>("bytes") ?: ByteArray(0)
                val asc = call.argument<ByteArray>("asc")
                val rawFrame = call.argument<Boolean>("rawFrame") ?: false
                val sr = call.argument<Number>("sampleRate")?.toInt() ?: 0
                val ch = call.argument<Number>("channels")?.toInt() ?: 0
                val aot = call.argument<Number>("audioObjectType")?.toInt() ?: 0
                synchronized(lock) {
                    if (disposed || sessionId <= 0 || sessionId != activeSessionId) {
                        return@synchronized DecodeOutcome(
                            pcm = ByteArray(0),
                            firstOutputPtsUs = -1L,
                            droppedFrames = 0,
                            outputSampleRate = outputRate,
                            outputChannels = outputChannels,
                            discontinuity = false,
                            owned = false,
                        ).toMap()
                    }
                    decodeWithRecoveryLocked(bytes, asc, rawFrame, sr, ch, aot, inputPtsUs).toMap()
                }
            }

            "flush" -> {
                val sessionId = call.argument<Number>("sessionId")?.toInt() ?: 0
                synchronized(lock) {
                    if (disposed || sessionId <= 0 || sessionId != activeSessionId) {
                        return@synchronized DecodeOutcome(
                            pcm = ByteArray(0),
                            firstOutputPtsUs = -1L,
                            droppedFrames = 0,
                            outputSampleRate = outputRate,
                            outputChannels = outputChannels,
                            discontinuity = false,
                            owned = false,
                        ).toMap()
                    }
                    flushEosLocked().toMap()
                }
            }

            "reset" -> {
                val sessionId = call.argument<Number>("sessionId")?.toInt() ?: 0
                synchronized(lock) {
                    if (disposed || sessionId <= 0 || sessionId != activeSessionId) {
                        return@synchronized false
                    }
                    resetResamplerLocked()
                    resetPtsTimelineLocked()
                    try {
                        codec?.flush()
                    } catch (_: Throwable) {
                        releaseLocked()
                    }
                    true
                }
            }

            "close" -> {
                val sessionId = call.argument<Number>("sessionId")?.toInt() ?: 0
                synchronized(lock) {
                    if (sessionId <= 0 || sessionId != activeSessionId) {
                        return@synchronized false
                    }
                    releaseLocked()
                    activeSessionId = 0
                    true
                }
            }

            else -> NotImplemented
        }
    }

    private fun resolveAot(explicitAot: Int, asc: ByteArray?): Int {
        if (asc != null && asc.size >= 2) {
            val b0 = asc[0].toInt() and 0xFF
            val b1 = asc[1].toInt() and 0xFF
            val aot5 = (b0 shr 3) and 0x1F
            val parsedAot = if (aot5 == 31 && asc.size >= 3) {
                32 + (((b0 and 0x07) shl 3) or ((b1 shr 5) and 0x07))
            } else {
                aot5
            }
            if (parsedAot > 0) return parsedAot
        }
        return if (explicitAot > 0) explicitAot else 2
    }

    private fun frameSamplesFromAsc(asc: ByteArray): Long {
        // GASpecificConfig starts at bit 2 of byte 1 for ordinary AAC-LC. Skip
        // explicit frequencies and the extension header for explicit SBR/PS.
        var bit = 0
        fun read(width: Int): Int {
            var value = 0
            repeat(width) {
                val byte = asc.getOrNull(bit / 8)?.toInt() ?: return -1
                value = (value shl 1) or ((byte shr (7 - bit % 8)) and 1)
                bit++
            }
            return value
        }
        fun skipFrequency() {
            if (read(4) == 15) bit += 24
        }
        var aot = read(5)
        skipFrequency()
        bit += 4 // channelConfiguration
        if (aot == 5 || aot == 29) {
            skipFrequency()
            aot = read(5)
            if (aot == 22) bit += 4
        }
        return when (aot) {
            1, 2, 3, 4, 6, 7, 17, 19, 20, 21, 22 -> if (read(1) == 1) 960L else 1024L
            else -> 1024L
        }
    }

    private fun resetPtsTimelineLocked() {
        ptsBaseUs = 0L
        samplesAtCurrentRate = 0L
        ptsSampleRate = 0
    }

    private fun foldPtsForSampleRateLocked(nextRate: Int) {
        val safeNext = nextRate.coerceAtLeast(7350)
        if (ptsSampleRate == 0) {
            ptsSampleRate = safeNext
            return
        }
        if (ptsSampleRate != safeNext) {
            // Preserve exact elapsed microseconds across dynamic sample-rate switches without jump.
            ptsBaseUs += (samplesAtCurrentRate * 1_000_000L) / ptsSampleRate.toLong()
            samplesAtCurrentRate = 0L
            ptsSampleRate = safeNext
        }
    }

    private fun currentPtsUsLocked(sampleRate: Int): Long {
        foldPtsForSampleRateLocked(sampleRate)
        return ptsBaseUs + (samplesAtCurrentRate * 1_000_000L) / ptsSampleRate.toLong()
    }

    private fun resetResamplerLocked() {
        resamplePos = 0.0
        prevSample = 0.0f
        prevPrevSample = 0.0f
        hasPrevSample = false
        resamplerSrcRate = 0
        hpPrevIn = 0.0f
        hpPrevOut = 0.0f
        firHistory.fill(0.0f)
        firReady = false
        agcRms = 0.08f
        agcGain = 1.0f
    }

    private fun configureFrontEndFiltersLocked(srcRate: Int) {
        val sr = srcRate.coerceAtLeast(7350).toDouble()
        // 80 Hz 1-pole high-pass removes DC offset, mic thumps & Tarkov/Rust low wind rumble.
        hpAlpha = kotlin.math.exp(-2.0 * kotlin.math.PI * 80.0 / sr).toFloat().coerceIn(0.90f, 0.999f)
        // 31-tap Blackman-windowed sinc low-pass at fc = 6.8 kHz.
        val taps = firCoeffs.size
        val half = taps / 2
        val fc = 6800.0 / sr
        val coeffs = firCoeffs
        var sum = 0.0
        for (k in 0 until taps) {
            val n = k - half
            val sinc = if (n == 0) 2.0 * fc else kotlin.math.sin(2.0 * kotlin.math.PI * fc * n) / (kotlin.math.PI * n)
            val phase = 2.0 * kotlin.math.PI * k / (taps - 1)
            val window = 0.42 - 0.5 * kotlin.math.cos(phase) + 0.08 * kotlin.math.cos(2.0 * phase)
            val v = sinc * window
            coeffs[k] = v.toFloat()
            sum += v
        }
        val norm = if (sum > 1e-9) (1.0 / sum).toFloat() else 1.0f
        for (k in 0 until taps) coeffs[k] *= norm
        firHistory.fill(0.0f)
        firReady = true
    }

    private fun applySpeechAgcAndLimitLocked(samples: FloatArray, count: Int) {
        if (count <= 0) return
        // Compute frame RMS at 16 kHz.
        var sumSq = 0.0
        for (i in 0 until count) {
            val s = samples[i].toDouble()
            sumSq += s * s
        }
        val frameRms = kotlin.math.sqrt(sumSq / count.toDouble()).toFloat()
        fun alpha(tau: Double) = (1.0 - kotlin.math.exp(-count / (TARGET_RATE * tau))).toFloat()
        // Ignore the noise floor and leave normal broadcast levels at unity.
        val active = frameRms > 0.0055f
        if (active) {
            agcRms += alpha(if (frameRms > agcRms) 0.25 else 1.50) * (frameRms - agcRms)
        }
        val desiredGain = if (active && agcRms < 0.045f) (0.09f / agcRms).coerceIn(1.0f, 2.2f) else 1.0f
        val startGain = agcGain
        val endGain = startGain + alpha(0.40) * (desiredGain - startGain)
        val gainStep = (endGain - startGain) / count.toFloat()
        var g = startGain
        for (i in 0 until count) {
            val v = samples[i] * g
            // Smooth soft peak limiter above 0.90 to avoid harsh digital clipping on sudden gunfire/shouts.
            samples[i] = when {
                v > 0.90f -> 0.90f + 0.09f * kotlin.math.tanh(((v - 0.90f) / 0.15f).toDouble()).toFloat()
                v < -0.90f -> -0.90f + 0.09f * kotlin.math.tanh(((v + 0.90f) / 0.15f).toDouble()).toFloat()
                else -> v
            }
            g += gainStep
        }
        agcGain = endGain
    }

    private fun mapAacProfile(aot: Int): Int = when (aot) {
        1 -> MediaCodecInfo.CodecProfileLevel.AACObjectMain
        5 -> MediaCodecInfo.CodecProfileLevel.AACObjectHE
        29 -> MediaCodecInfo.CodecProfileLevel.AACObjectHE_PS
        else -> MediaCodecInfo.CodecProfileLevel.AACObjectLC
    }

    private fun ensureCodecLocked(
        sampleRate: Int,
        channels: Int,
        audioObjectType: Int,
        explicitAsc: ByteArray?,
        forceReconfigure: Boolean = false,
    ): Boolean {
        val sr = if (sampleRate > 0) sampleRate else (if (configuredRate > 0) configuredRate else 48000)
        val ch = channels.coerceIn(1, 2)
        val aot = resolveAot(audioObjectType, explicitAsc)
        val effectiveAsc = if (explicitAsc != null && explicitAsc.size >= 2) {
            explicitAsc
        } else {
            val freqIdx = ADTS_SAMPLE_RATES.indexOf(sr).let { if (it >= 0) it else 3 }
            val aotClamped = aot.coerceIn(1, 31)
            val asc = ((aotClamped shl 11) or (freqIdx shl 7) or (ch shl 3)) and 0xFFFF
            byteArrayOf(((asc shr 8) and 0xFF).toByte(), (asc and 0xFF).toByte())
        }

        if (
            !forceReconfigure &&
            codec != null &&
            configuredRate == sr &&
            configuredChannels == ch &&
            configuredProfile == aot &&
            configuredAsc != null &&
            configuredAsc!!.contentEquals(effectiveAsc)
        ) {
            return false
        }

        val hadPriorCodec = codec != null
        foldPtsForSampleRateLocked(sr)
        releaseLocked()
        val format = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, sr, ch).apply {
            setInteger(MediaFormat.KEY_IS_ADTS, 0)
            setInteger(MediaFormat.KEY_AAC_PROFILE, mapAacProfile(aot))
            setByteBuffer("csd-0", ByteBuffer.wrap(effectiveAsc))
        }
        var created: MediaCodec? = null
        try {
            created = MediaCodec.createDecoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
            created.configure(format, null, null, 0)
            created.start()
            codec = created
            configuredRate = sr
            configuredChannels = ch
            configuredProfile = aot
            configuredAsc = effectiveAsc.copyOf()
            samplesPerAacFrame = frameSamplesFromAsc(effectiveAsc)
            outputRate = sr
            outputChannels = ch
            outputPcmEncoding = AudioFormat.ENCODING_PCM_16BIT
            resetResamplerLocked()
            return hadPriorCodec
        } catch (err: Throwable) {
            try {
                created?.release()
            } catch (_: Throwable) {
            }
            throw err
        }
    }

    private fun decodeWithRecoveryLocked(
        data: ByteArray,
        explicitAsc: ByteArray?,
        rawFrame: Boolean,
        hintSampleRate: Int,
        hintChannels: Int,
        hintAot: Int,
        inputPtsUs: Long? = null,
    ): DecodeOutcome {
        return try {
            if (rawFrame) {
                decodeRawAccessUnitLocked(data, explicitAsc, hintSampleRate, hintChannels, hintAot, inputPtsUs)
            } else {
                decodeAdtsChunkLocked(data, explicitAsc, hintAot, inputPtsUs)
            }
        } catch (_: IllegalStateException) {
            releaseLocked()
            val retryOutcome = if (rawFrame) {
                decodeRawAccessUnitLocked(data, explicitAsc, hintSampleRate, hintChannels, hintAot, inputPtsUs)
            } else {
                decodeAdtsChunkLocked(data, explicitAsc, hintAot, inputPtsUs)
            }
            retryOutcome.copy(discontinuity = true)
        }
    }

    private fun queueSingleAccessUnitLocked(
        dec: MediaCodec,
        bufInfo: MediaCodec.BufferInfo,
        outFloats: ByteArrayOutputStream,
        data: ByteArray,
        payloadStart: Int,
        payloadLen: Int,
        sampleRate: Int,
        firstOutputPtsRef: LongArray,
        inputPtsUs: Long? = null,
    ): Boolean {
        if (payloadLen <= 0 || payloadStart < 0 || payloadStart + payloadLen > data.size) {
            return false
        }
        var inIdx = -1
        for (attempt in 0 until 4) {
            inIdx = dec.dequeueInputBuffer(if (attempt == 0) 5000L else 3000L)
            if (inIdx >= 0) break
            drainOutputLocked(dec, bufInfo, outFloats, 2000L, firstOutputPtsRef)
        }
        if (inIdx < 0) {
            return false
        }
        val inBuf = dec.getInputBuffer(inIdx)
        if (inBuf == null || inBuf.capacity() < payloadLen) {
            // Deterministically return acquired input buffer index; rebuild codec if return fails.
            try {
                dec.queueInputBuffer(inIdx, 0, 0, 0L, 0)
            } catch (_: Throwable) {
                releaseLocked()
            }
            return false
        }
        inBuf.clear()
        inBuf.put(data, payloadStart, payloadLen)
        val explicitPts = inputPtsUs?.takeIf { it >= 0L }
        val ptsUs = if (explicitPts != null) {
            ptsBaseUs = explicitPts
            ptsSampleRate = sampleRate.coerceAtLeast(7350)
            samplesAtCurrentRate = 0L
            explicitPts
        } else {
            currentPtsUsLocked(sampleRate)
        }
        dec.queueInputBuffer(inIdx, 0, payloadLen, ptsUs, 0)
        samplesAtCurrentRate += samplesPerAacFrame
        return true
    }

    private fun decodeRawAccessUnitLocked(
        data: ByteArray,
        explicitAsc: ByteArray?,
        hintSampleRate: Int,
        hintChannels: Int,
        hintAot: Int,
        inputPtsUs: Long? = null,
    ): DecodeOutcome {
        if (data.isEmpty()) {
            return DecodeOutcome(ByteArray(0), -1L, 0, outputRate, outputChannels, false, true)
        }
        val sr = if (hintSampleRate > 0) hintSampleRate else (if (configuredRate > 0) configuredRate else 48000)
        val ch = if (hintChannels in 1..2) hintChannels else (if (configuredChannels in 1..2) configuredChannels else 2)
        val aot = resolveAot(hintAot, explicitAsc)
        val reconfigured = ensureCodecLocked(sr, ch, aot, explicitAsc)
        val dec = codec ?: return DecodeOutcome(ByteArray(0), -1L, 1, outputRate, outputChannels, true, true)

        val outFloats = ByteArrayOutputStream(data.size * 4)
        val bufInfo = MediaCodec.BufferInfo()
        val firstPts = longArrayOf(-1L)
        val queued = queueSingleAccessUnitLocked(dec, bufInfo, outFloats, data, 0, data.size, sr, firstPts, inputPtsUs)
        if (queued) {
            drainOutputLocked(dec, bufInfo, outFloats, 3000L, firstPts)
        }
        return DecodeOutcome(
            pcm = outFloats.toByteArray(),
            firstOutputPtsUs = firstPts[0],
            droppedFrames = if (queued) 0 else 1,
            outputSampleRate = outputRate,
            outputChannels = outputChannels,
            discontinuity = reconfigured || !queued,
            owned = true,
        )
    }

    private fun decodeAdtsChunkLocked(
        data: ByteArray,
        explicitAsc: ByteArray?,
        hintAot: Int,
        inputPtsUs: Long? = null,
    ): DecodeOutcome {
        if (data.size < 7) {
            return DecodeOutcome(ByteArray(0), -1L, 0, outputRate, outputChannels, false, true)
        }
        val outFloats = ByteArrayOutputStream(data.size * 2)
        val bufInfo = MediaCodec.BufferInfo()
        val firstPts = longArrayOf(-1L)
        var offset = 0
        var framesFed = 0
        var droppedFrames = 0
        var reconfigured = false

        while (offset + 7 <= data.size) {
            val b0 = data[offset].toInt() and 0xFF
            val b1 = data[offset + 1].toInt() and 0xFF
            if (b0 != 0xFF || (b1 and 0xF0) != 0xF0) {
                offset++
                continue
            }
            val protectionAbsent = (b1 and 0x01) == 1
            val headerSize = if (protectionAbsent) 7 else 9
            if (offset + headerSize > data.size) break
            val b2 = data[offset + 2].toInt() and 0xFF
            val b3 = data[offset + 3].toInt() and 0xFF
            val b4 = data[offset + 4].toInt() and 0xFF
            val b5 = data[offset + 5].toInt() and 0xFF

            val adtsProfile = ((b2 shr 6) and 0x03) + 1
            val freqIdx = (b2 shr 2) and 0x0F
            val chCfg = ((b2 and 0x01) shl 2) or ((b3 shr 6) and 0x03)
            val frameLen = ((b3 and 0x03) shl 11) or (b4 shl 3) or ((b5 shr 5) and 0x07)
            if (frameLen <= headerSize || offset + frameLen > data.size) break

            val sr = if (freqIdx in ADTS_SAMPLE_RATES.indices) {
                ADTS_SAMPLE_RATES[freqIdx]
            } else {
                if (configuredRate > 0) configuredRate else 48000
            }
            val ch = when (chCfg) {
                in 1..2 -> chCfg
                0 -> if (configuredChannels in 1..2) configuredChannels else 2
                else -> 2
            }
            val effectiveAot = if (explicitAsc != null && explicitAsc.size >= 2) {
                resolveAot(hintAot, explicitAsc)
            } else if (hintAot > 0) {
                hintAot
            } else {
                adtsProfile
            }
            if (ensureCodecLocked(sr, ch, effectiveAot, explicitAsc)) {
                reconfigured = true
            }

            val dec = codec ?: break
            val payloadStart = offset + headerSize
            val payloadLen = frameLen - headerSize
            val framePtsUs = inputPtsUs?.takeIf { it >= 0L }?.let {
                it + (framesFed * samplesPerAacFrame * 1_000_000L) / sr.toLong()
            }
            val queued = queueSingleAccessUnitLocked(
                dec, bufInfo, outFloats, data, payloadStart, payloadLen, sr, firstPts, framePtsUs,
            )
            if (queued) {
                framesFed++
            } else {
                droppedFrames++
            }
            drainOutputLocked(dec, bufInfo, outFloats, 0L, firstPts)
            offset += frameLen
        }

        if (framesFed > 0) {
            codec?.let { dec ->
                drainOutputLocked(dec, bufInfo, outFloats, 3000L, firstPts)
            }
        }
        return DecodeOutcome(
            pcm = outFloats.toByteArray(),
            firstOutputPtsUs = firstPts[0],
            droppedFrames = droppedFrames,
            outputSampleRate = outputRate,
            outputChannels = outputChannels,
            discontinuity = reconfigured || droppedFrames > 0,
            owned = true,
        )
    }

    private fun flushEosLocked(): DecodeOutcome {
        val dec = codec ?: return DecodeOutcome(ByteArray(0), -1L, 0, outputRate, outputChannels, false, true)
        val outFloats = ByteArrayOutputStream(4096)
        val bufInfo = MediaCodec.BufferInfo()
        val firstPts = longArrayOf(-1L)
        var eosQueued = false
        var sawEos = false
        try {
            var inIdx = -1
            for (attempt in 0 until 4) {
                inIdx = dec.dequeueInputBuffer(3000L)
                if (inIdx >= 0) break
                drainOutputLocked(dec, bufInfo, outFloats, 2000L, firstPts)
            }
            if (inIdx >= 0) {
                val ptsUs = currentPtsUsLocked(configuredRate.coerceAtLeast(7350))
                dec.queueInputBuffer(inIdx, 0, 0, ptsUs, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                eosQueued = true
                var loops = 0
                while (loops++ < 24) {
                    if (drainOutputLocked(dec, bufInfo, outFloats, 4000L, firstPts)) {
                        sawEos = true
                        break
                    }
                }
            }
            if (eosQueued && sawEos) {
                dec.flush()
                resetResamplerLocked()
                resetPtsTimelineLocked()
            } else {
                releaseLocked()
                resetPtsTimelineLocked()
            }
        } catch (_: Throwable) {
            releaseLocked()
            resetPtsTimelineLocked()
        }
        val incomplete = !eosQueued || !sawEos
        return DecodeOutcome(
            pcm = outFloats.toByteArray(),
            firstOutputPtsUs = firstPts[0],
            droppedFrames = if (incomplete) 1 else 0,
            outputSampleRate = outputRate,
            outputChannels = outputChannels,
            discontinuity = incomplete,
            owned = true,
        )
    }

    private fun drainOutputLocked(
        dec: MediaCodec,
        bufInfo: MediaCodec.BufferInfo,
        outFloats: ByteArrayOutputStream,
        initialTimeoutUs: Long,
        firstOutputPtsRef: LongArray,
    ): Boolean {
        var timeoutUs = initialTimeoutUs
        var loops = 0
        var sawEos = false
        while (loops++ < 32) {
            val outIdx = dec.dequeueOutputBuffer(bufInfo, timeoutUs)
            timeoutUs = 0L
            if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                val fmt = dec.outputFormat
                if (fmt.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                    val newRate = fmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    if (newRate > 0 && newRate != outputRate) {
                        outputRate = newRate
                        resetResamplerLocked()
                    }
                }
                if (fmt.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                    outputChannels = fmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT).coerceAtLeast(1)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && fmt.containsKey(MediaFormat.KEY_PCM_ENCODING)) {
                    outputPcmEncoding = fmt.getInteger(MediaFormat.KEY_PCM_ENCODING)
                } else {
                    outputPcmEncoding = AudioFormat.ENCODING_PCM_16BIT
                }
                continue
            }
            if (outIdx < 0) break
            try {
                if ((bufInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                    sawEos = true
                }
                val outBuf = dec.getOutputBuffer(outIdx)
                if (outBuf != null && bufInfo.size > 0) {
                    if (firstOutputPtsRef[0] < 0L && bufInfo.presentationTimeUs >= 0L) {
                        firstOutputPtsRef[0] = bufInfo.presentationTimeUs
                    }
                    outBuf.position(bufInfo.offset)
                    outBuf.limit(bufInfo.offset + bufInfo.size)
                    val mono = extractMonoFloatLocked(outBuf, bufInfo.size, outputChannels, outputPcmEncoding)
                    if (mono != null && mono.isNotEmpty()) {
                        appendResampledMonoFloat32Locked(mono, outputRate, outFloats)
                    }
                }
            } finally {
                dec.releaseOutputBuffer(outIdx, false)
            }
            if (sawEos) break
        }
        return sawEos
    }

    private fun extractMonoFloatLocked(
        outBuf: ByteBuffer,
        sizeBytes: Int,
        channels: Int,
        encoding: Int,
    ): FloatArray? {
        val ch = channels.coerceAtLeast(1)
        return when (encoding) {
            AudioFormat.ENCODING_PCM_FLOAT -> {
                val floatCount = sizeBytes / 4
                val frames = floatCount / ch
                if (frames <= 0) return null
                val floats = FloatArray(floatCount)
                outBuf.order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer().get(floats)
                if (ch == 1) {
                    floats
                } else {
                    val mono = FloatArray(frames)
                    val inv = 1.0f / ch
                    for (i in 0 until frames) {
                        var sum = 0.0f
                        val base = i * ch
                        for (c in 0 until ch) sum += floats[base + c]
                        mono[i] = sum * inv
                    }
                    mono
                }
            }

            AudioFormat.ENCODING_PCM_16BIT -> {
                val shortCount = sizeBytes / 2
                val frames = shortCount / ch
                if (frames <= 0) return null
                val pcm16 = ShortArray(shortCount)
                outBuf.order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().get(pcm16)
                val mono = FloatArray(frames)
                if (ch == 1) {
                    for (i in 0 until frames) mono[i] = pcm16[i] / 32768.0f
                } else {
                    val inv = 1.0f / (32768.0f * ch)
                    for (i in 0 until frames) {
                        var sum = 0
                        val base = i * ch
                        for (c in 0 until ch) sum += pcm16[base + c]
                        mono[i] = sum * inv
                    }
                }
                mono
            }

            else -> null
        }
    }

    private fun appendResampledMonoFloat32Locked(
        mono: FloatArray,
        srcRate: Int,
        dest: ByteArrayOutputStream,
    ) {
        val frames = mono.size
        if (frames <= 0) return
        val safeSrcRate = srcRate.coerceAtLeast(7350)
        if (resamplerSrcRate != safeSrcRate || !firReady) {
            resamplerSrcRate = safeSrcRate
            resamplePos = 0.0
            hasPrevSample = false
            hpPrevIn = mono[0]
            hpPrevOut = 0.0f
            configureFrontEndFiltersLocked(safeSrcRate)
        }

        // Stage 1: 80 Hz 1-pole DC/wind-rumble high-pass filter.
        val hpOut = FloatArray(frames)
        val a = hpAlpha
        var prevIn = hpPrevIn
        var prevOut = hpPrevOut
        for (i in 0 until frames) {
            val x = mono[i]
            val y = a * (prevOut + x - prevIn)
            hpOut[i] = y
            prevIn = x
            prevOut = y
        }
        hpPrevIn = prevIn
        hpPrevOut = prevOut

        if (safeSrcRate == TARGET_RATE) {
            applySpeechAgcAndLimitLocked(hpOut, frames)
            val bytes = ByteArray(frames * 4)
            val bb = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
            for (i in 0 until frames) bb.putFloat(hpOut[i])
            dest.write(bytes)
            prevPrevSample = if (frames >= 2) hpOut[frames - 2] else prevSample
            prevSample = hpOut[frames - 1]
            hasPrevSample = true
            return
        }

        // Stage 2: 31-tap Blackman-windowed sinc anti-aliasing FIR low-pass filter (fc = 6.8 kHz)
        // with 30-sample boundary history carried seamlessly across MediaCodec output buffers.
        val filtered = if (safeSrcRate > TARGET_RATE) {
            val c = firCoeffs
            val hist = firHistory
            FloatArray(frames).also { out ->
                for (i in 0 until frames) {
                    var acc = 0.0f
                    for (t in c.indices) {
                        val idx = i - t
                        val sample = if (idx >= 0) hpOut[idx] else hist[hist.size + idx]
                        acc += c[t] * sample
                    }
                    out[i] = acc
                }
                val copied = minOf(frames, hist.size)
                val keep = hist.size - copied
                if (keep > 0) System.arraycopy(hist, copied, hist, 0, keep)
                System.arraycopy(hpOut, frames - copied, hist, keep, copied)
            }
        } else {
            hpOut
        }

        val step = safeSrcRate.toDouble() / TARGET_RATE.toDouble()
        val estimatedOut = ((frames / step) + 4).toInt().coerceAtLeast(4)
        val outSamples = FloatArray(estimatedOut)
        var outCount = 0
        var pos = resamplePos

        while (pos < frames.toDouble()) {
            val idx = kotlin.math.floor(pos).toInt()
            val frac = (pos - idx).toFloat()
            val s0 = if (idx < 0) (if (hasPrevSample) prevSample else filtered[0]) else filtered[idx.coerceIn(0, frames - 1)]
            val s1 = filtered[(idx + 1).coerceIn(0, frames - 1)]
            if (outCount < outSamples.size) {
                outSamples[outCount++] = s0 + (s1 - s0) * frac
            }
            pos += step
        }

        resamplePos = pos - frames.toDouble()
        prevPrevSample = if (frames >= 2) filtered[frames - 2] else prevSample
        prevSample = filtered[frames - 1]
        hasPrevSample = true

        if (outCount > 0) {
            // Stage 3: Noise-gated speech soft-AGC + soft peak limiter on 16 kHz output.
            applySpeechAgcAndLimitLocked(outSamples, outCount)
            val bytes = ByteArray(outCount * 4)
            val bb = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
            for (i in 0 until outCount) bb.putFloat(outSamples[i])
            dest.write(bytes)
        }
    }

    private fun releaseLocked() {
        try {
            codec?.stop()
        } catch (_: Throwable) {
        }
        try {
            codec?.release()
        } catch (_: Throwable) {
        }
        codec = null
        configuredRate = 0
        configuredChannels = 0
        configuredProfile = 0
        configuredAsc = null
        outputPcmEncoding = AudioFormat.ENCODING_PCM_16BIT
        resetResamplerLocked()
    }

    fun dispose() {
        disposed = true
        synchronized(lock) {
            releaseLocked()
            activeSessionId = 0
        }
    }
}
