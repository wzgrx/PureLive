package com.mystyle.purelive.astra

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper

/** One focus request for all audible cells of this Flutter engine. */
internal class WallAudioFocus(context: Context) {
    interface Cell {
        fun applyWallGain()
        fun interruptWall()
    }

    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
    private val main = Handler(Looper.getMainLooper())
    private val members = mutableSetOf<Cell>()
    private var owner: AudioManager.OnAudioFocusChangeListener? = null
    private var abandon: (() -> Unit)? = null
    private val releaseIdle = Runnable { releaseIfIdle() }
    var gain = 1.0
        private set

    fun join(cell: Cell): Boolean {
        main.removeCallbacks(releaseIdle)
        if (owner == null && !acquire()) return false
        members.add(cell)
        return true
    }

    fun leave(cell: Cell, switching: Boolean = false) {
        val removed = members.remove(cell)
        if (members.isNotEmpty() || owner == null) return
        // The mixer mutes the old cell before giving volume to its successor.
        if (!switching) releaseIfIdle()
        else if (removed && !main.postDelayed(releaseIdle, 150L)) releaseIfIdle()
    }

    fun releaseIfIdle() {
        if (members.isNotEmpty()) return
        main.removeCallbacks(releaseIdle)
        owner = null
        gain = 1.0
        val release = abandon
        abandon = null
        runCatching { release?.invoke() }
    }

    fun close() {
        members.clear()
        releaseIfIdle()
    }

    @Suppress("DEPRECATION")
    private fun acquire(): Boolean {
        val manager = audio ?: return false
        val listener = object : AudioManager.OnAudioFocusChangeListener {
            override fun onAudioFocusChange(change: Int) {
                if (Looper.myLooper() == main.looper) dispatch(this, change)
                else main.post { dispatch(this, change) }
            }
        }
        owner = listener
        val result = try {
            if (Build.VERSION.SDK_INT >= 26) {
                val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                    .setAudioAttributes(AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
                        .build())
                    .setOnAudioFocusChangeListener(listener, main)
                    .build()
                abandon = { manager.abandonAudioFocusRequest(request) }
                manager.requestAudioFocus(request)
            } else {
                abandon = { manager.abandonAudioFocus(listener) }
                manager.requestAudioFocus(listener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN)
            }
        } catch (_: RuntimeException) {
            AudioManager.AUDIOFOCUS_REQUEST_FAILED
        }
        if (result == AudioManager.AUDIOFOCUS_REQUEST_GRANTED && owner === listener) return true
        releaseIfIdle()
        return false
    }

    private fun dispatch(listener: AudioManager.OnAudioFocusChangeListener, change: Int) {
        // A callback already queued for a retired request must never affect
        // a new wall or a single-room player that has since taken the focus.
        if (owner !== listener) return
        val targets = members.toList()
        if (change == AudioManager.AUDIOFOCUS_LOSS) {
            close()
            for (cell in targets) runCatching { cell.interruptWall() }
            return
        }
        // Keep a live picture current during transient interruptions. Only
        // cells still in the mix restore gain, using their latest user level.
        gain = when (change) {
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> 0.0
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> 0.2
            AudioManager.AUDIOFOCUS_GAIN -> 1.0
            else -> return
        }
        for (cell in targets) runCatching { cell.applyWallGain() }
    }
}
