package com.mystyle.purelive.astra

import android.app.ActivityManager
import android.content.Context
import androidx.media3.common.C
import androidx.media3.common.Timeline
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.LoadControl
import androidx.media3.exoplayer.analytics.PlayerId
import androidx.media3.exoplayer.source.MediaSource
import androidx.media3.exoplayer.source.TrackGroupArray
import androidx.media3.exoplayer.trackselection.ExoTrackSelection
import androidx.media3.exoplayer.upstream.DefaultAllocator

/**
 * One allocator per decoder. The stock policy retains control of startup,
 * seeking and rebuffering. A change in wall size trims future allocation
 * without replacing the renderer, media item, or output surface.
 */
@UnstableApi
internal class PlaybackLoadControl private constructor(
    private val buffers: DefaultAllocator,
    private val policy: DefaultLoadControl,
    private val ceiling: Int,
    private val heapMiB: Int,
    private val wall: Boolean
) : LoadControl {
    // Kotlin delegation skips Java default methods. Media3's compatibility
    // defaults can throw before the first frame. Keep the entire lifecycle,
    // including track selection and the per-player allocator, on one policy.
    override fun onPrepared(playerId: PlayerId) = policy.onPrepared(playerId)
    override fun onStopped(playerId: PlayerId) = policy.onStopped(playerId)
    override fun onReleased(playerId: PlayerId) = policy.onReleased(playerId)
    override fun getAllocator(playerId: PlayerId) = policy.getAllocator(playerId)
    override fun getBackBufferDurationUs(playerId: PlayerId) = policy.getBackBufferDurationUs(playerId)
    override fun retainBackBufferFromKeyframe(playerId: PlayerId) =
        policy.retainBackBufferFromKeyframe(playerId)

    override fun onTracksSelected(
        parameters: LoadControl.Parameters, groups: TrackGroupArray, selections: Array<out ExoTrackSelection?>
    ) = policy.onTracksSelected(parameters, groups, selections)

    override fun shouldStartPlayback(parameters: LoadControl.Parameters) =
        policy.shouldStartPlayback(parameters)

    override fun shouldContinuePreloading(
        playerId: PlayerId, timeline: Timeline, mediaPeriodId: MediaSource.MediaPeriodId,
        bufferedDurationUs: Long
    ) = policy.shouldContinuePreloading(playerId, timeline, mediaPeriodId, bufferedDurationUs)


    @Volatile private var requested = ceiling
    private var applied = 0

    fun adjust(cells: Int, bytes: Int) {
        if (wall != (cells > 0)) return
        val perPlayer = if (wall) (heapMiB / (cells.coerceIn(2, 9) * 5)).coerceIn(4, 24) else 32
        requested = minOf(ceiling, bytes.coerceIn(4 * MIB, 32 * MIB), perPlayer * MIB)
    }

    override fun shouldContinueLoading(parameters: LoadControl.Parameters): Boolean {
        val limit = requested
        if (limit != applied) {
            buffers.setTargetBufferSize(limit)
            applied = limit
        }
        if (!policy.shouldContinueLoading(parameters)) return false
        // A single high-bitrate chunk may exceed a tile's soft share. Keep
        // the decoder eligible to finish startup up to Media3's hard target.
        val minimum = (1_200_000L * parameters.playbackSpeed.coerceAtLeast(1f)).toLong()
        return buffers.totalBytesAllocated < limit || parameters.bufferedDurationUs < minimum
    }

    companion object {
        private const val MIB = 1024 * 1024

        fun create(context: Context, cells: Int, bytes: Int): PlaybackLoadControl {
            val manager = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
            val heap = manager?.memoryClass?.takeIf { it > 0 } ?: 128
            val wall = cells > 0
            val ceilingMiB = when {
                manager?.isLowRamDevice == true -> if (wall) 6 else 12
                wall -> minOf(24, (heap / 10).coerceAtLeast(6))
                else -> minOf(32, (heap / 4).coerceAtLeast(8))
            }
            val ceiling = if (wall) ceilingMiB * MIB else bytes.coerceIn(4 * MIB, ceilingMiB * MIB)
            val allocator = DefaultAllocator(true, C.DEFAULT_BUFFER_SEGMENT_SIZE)
            val builder = DefaultLoadControl.Builder()
                .setAllocator(allocator)
                .setTargetBufferBytes(ceiling)
                .setPrioritizeTimeOverSizeThresholds(false)
            if (wall) builder.setBufferDurationsMs(2_000, 5_000, 500, 1_000)
            return PlaybackLoadControl(allocator, builder.build(), ceiling, heap, wall)
                .also { it.adjust(cells, bytes) }
        }
    }
}
