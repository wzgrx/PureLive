package com.mystyle.purelive.astra

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import androidx.core.app.ServiceCompat
import io.flutter.plugin.common.MethodChannel

/** The Flutter engine owns the decoder. A notification cannot recreate a room
 * after the engine or its playback owner has gone away. */
class PlaybackService : Service() {
    data class Track(val elapsed: Long, val length: Long, val rate: Float,
                     val music: Boolean, val previous: Boolean, val next: Boolean)
    private data class Item(val id: Int, val playing: Boolean, val title: String = "PureLive",
                            val subtitle: String = "", val track: Track? = null, val waiting: Boolean = false,
                            val revision: Long = 0L, val cover: Bitmap? = null)

    companion object {
        private const val ID = 63402
        internal const val GROUP = "astra.watch"
        internal const val PAUSE = "astra.media.pause"
        internal const val PLAY = "astra.media.play"
        internal const val MUTE = "astra.media.mute"
        internal const val UNMUTE = "astra.media.unmute"
        private const val STOP = "astra.media.stop"
        private const val PREVIOUS = "astra.media.previous"
        private const val NEXT = "astra.media.next"
        private var bridge: MethodChannel? = null
        private var current: Item? = null
        private var running: PlaybackService? = null
        private var starting = false
        private var hidden = false
        private var owner: java.lang.ref.WeakReference<MainActivity>? = null

        fun attach(activity: MainActivity,channel: MethodChannel) {
            if (bridge != null && bridge !== channel) {
                current = null
                running?.end()
            }
            hidden=false
            owner=java.lang.ref.WeakReference(activity)
            bridge=channel
        }

        fun update(app: Context, channel: MethodChannel, id: Int, playing: Boolean,
                   title: String, subtitle: String, track: Track?, waiting: Boolean, revision: Long): Boolean {
            if (bridge !== channel) return false
            val cover=current?.takeIf { it.id==id && it.revision==revision && !waiting }?.cover
            val item = if (id > 0) Item(id,playing || waiting,title,subtitle,track,waiting,revision,cover) else null
            current = item
            if (item == null) {
                running?.end()
                return true
            }
            val service = running
            if (service != null) return service.publish(item)
            if (starting) return true
            // A retry may keep an existing notification but must not
            // launch a new foreground service from the background.
            if (waiting) {
                current = null
                return false
            }
            if (!playing) return true
            return try {
                val intent = Intent(app,PlaybackService::class.java)
                starting = true
                if (Build.VERSION.SDK_INT >= 26) app.startForegroundService(intent) else app.startService(intent)
                true
            } catch (_: RuntimeException) {
                starting = false
                current = null
                false
            }
        }

        fun refreshLabels(context: Context) {
            SystemLabels.rename(context,GROUP,"后台播放")
            val item=current ?: return
            val service=running ?: return
            if (!service.retired && service.sessionId==item.id) service.refreshMetadata(item)
        }

        fun artwork(channel: MethodChannel, id: Int, revision: Long, bytes: ByteArray): Boolean {
            val item=current ?: return false
            if (bridge !== channel || item.id!=id || revision!=item.revision || item.waiting ||
                bytes.isEmpty() || bytes.size>524288) return false
            return try {
                val bounds=BitmapFactory.Options().apply { inJustDecodeBounds=true }
                BitmapFactory.decodeByteArray(bytes,0,bytes.size,bounds)
                if (bounds.outWidth !in 1..256 || bounds.outHeight !in 1..256) return false
                val cover=BitmapFactory.decodeByteArray(bytes,0,bytes.size) ?: return false
                val updated=item.copy(cover=cover)
                current=updated
                // A late image may update a matching live notification, never
                // create a service or extend a paused notification's timeout.
                running?.takeIf { it.sessionId==id && !it.retired }?.refreshMetadata(updated)
                true
            } catch (_: RuntimeException) { false }
        }

        fun visibility(channel: MethodChannel?, away: Boolean) {
            if (bridge !== channel || hidden==away) return
            hidden=away
            running?.syncHold()
        }

        fun detach(channel: MethodChannel?) {
            if (bridge !== channel) return
            current = null
            bridge = null
            hidden=false
            owner=null
            running?.end()
        }
    }

    private val main = Handler(Looper.getMainLooper())
    private val hold by lazy { PlaybackHold(applicationContext,main) }
    private fun syncHold() {
        val item=current
        if (hidden && running===this && item!=null && item.playing && sessionId==item.id) {
            hold.update(item.id,item.waiting)
        } else hold.clear()
    }

    private var session: MediaSession? = null
    private var sessionId = 0
    private var retired = false
    private val expire = Runnable {
        val item=current
        if (running === this && item?.playing!=true &&
            (item==null || owner?.get()?.showsPicture(item.id)!=true)) end()
    }

    private fun dispatch(id: Int, command: String, position: Long? = null) {
        val item = current ?: return
        if (running !== this || item.id != id || id != sessionId || id <= 0) return
        if ((command == "mute" || command == "unmute") &&
            (item.track?.music == true || item.waiting || owner?.get()?.inSystemPicture(id) != true)) return
        if (command == "seek") {
            val track = item.track ?: return
            if (position == null || track.length <= 0L || position !in 0L..track.length) return
            bridge?.invokeMethod("media", mapOf("id" to id,"command" to command,"positionMs" to position))
            return
        }
        if (command == "previous" && item.track?.previous != true) return
        if (command == "next" && item.track?.next != true) return
        bridge?.invokeMethod("media", mapOf("id" to id,"command" to command))
    }

    private fun player(id: Int): MediaSession {
        session?.let {
            if (sessionId == id) return it
            it.release()
        }
        sessionId = id
        return MediaSession(this,"PureLive").also { control ->
            session = control
            control.setCallback(object : MediaSession.Callback() {
                override fun onPlay() = dispatch(id,"play")
                override fun onPause() = dispatch(id,"pause")
                override fun onStop() = dispatch(id,"stop")
                override fun onSkipToPrevious() = dispatch(id,"previous")
                override fun onSkipToNext() = dispatch(id,"next")
                override fun onSeekTo(pos: Long) = dispatch(id,"seek",pos)
            },main)
            control.isActive = true
        }
    }

    @Suppress("DEPRECATION")
    private fun notification(item: Item, keepClock: Boolean = false): Notification {
        val control = player(item.id)
        val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        val open = PendingIntent.getActivity(this,ID,Intent(this,MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),flags)
        control.setSessionActivity(open)
        val metadata = MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE,item.title)
            .putString(MediaMetadata.METADATA_KEY_ARTIST,item.subtitle)
        item.cover?.let { metadata.putBitmap(MediaMetadata.METADATA_KEY_ART,it) }
        var actions = PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or
            PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_STOP
        var elapsed = PlaybackState.PLAYBACK_POSITION_UNKNOWN
        item.track?.let { track ->
            if (track.previous) actions = actions or PlaybackState.ACTION_SKIP_TO_PREVIOUS
            if (track.next) actions = actions or PlaybackState.ACTION_SKIP_TO_NEXT
            if (track.length > 0L) {
                metadata.putLong(MediaMetadata.METADATA_KEY_DURATION,track.length)
                actions = actions or PlaybackState.ACTION_SEEK_TO
                elapsed = track.elapsed.coerceIn(0L,track.length)
            }
        }
        control.setMetadata(metadata.build())
        if (!keepClock) {
            control.setPlaybackState(PlaybackState.Builder().setActions(actions)
                .setState(when {
                    item.waiting -> PlaybackState.STATE_BUFFERING
                    item.playing -> PlaybackState.STATE_PLAYING
                    else -> PlaybackState.STATE_PAUSED
                },elapsed,if (item.playing && !item.waiting) (item.track?.rate ?: 1f) else 0f)
                .build())
        }
        fun button(action: String, icon: Int, text: String): Notification.Action {
            val intent = Intent(this,PlaybackService::class.java).setAction(action).putExtra("owner",item.id)
            return Notification.Action.Builder(icon,text,PendingIntent.getService(this,item.id,intent,flags)).build()
        }
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(GROUP,SystemLabels["后台播放"],NotificationManager.IMPORTANCE_LOW))
            Notification.Builder(this,GROUP)
        } else Notification.Builder(this).setPriority(Notification.PRIORITY_LOW)
        val state=when { item.waiting -> SystemLabels["等待直播恢复"]; item.playing -> SystemLabels["正在播放"]; else -> SystemLabels["已暂停"] }
        val description=when {
            item.subtitle.isEmpty() -> state
            item.waiting && item.track==null -> item.subtitle
            else -> item.subtitle+" · "+state
        }
        val style = Notification.MediaStyle().setMediaSession(control.sessionToken)
        val track=item.track
        if (track?.previous == true) {
            builder.addAction(button(PREVIOUS,android.R.drawable.ic_media_previous,
                if (track.music) SystemLabels["上一首"] else SystemLabels["上一集"]))
        }
        // Stop is appended below. Compact buttons always point to real actions.
        if (track?.previous == true || track?.next == true) style.setShowActionsInCompactView(0,1,2)
        else style.setShowActionsInCompactView(0,1)
        builder.addAction(if (item.playing) button(PAUSE,android.R.drawable.ic_media_pause,SystemLabels["暂停"])
                          else button(PLAY,android.R.drawable.ic_media_play,SystemLabels["继续播放"]))
        if (track?.next == true) builder.addAction(button(NEXT,android.R.drawable.ic_media_next,
            if (track.music) SystemLabels["下一首"] else SystemLabels["下一集"]))
        item.cover?.let { builder.setLargeIcon(it) }
        return builder.setContentTitle(item.title).setSmallIcon(R.drawable.ic_live_notice)
            .setContentText(description)
            .setContentIntent(open).setOnlyAlertOnce(true).setOngoing(item.playing)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setStyle(style)
            .addAction(button(STOP,android.R.drawable.ic_menu_close_clear_cancel,SystemLabels["停止"]))
            .build()
    }

    private fun refreshMetadata(item: Item) {
        val updated=notification(item,keepClock=true)
        (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify(ID,updated)
    }

    private fun publish(item: Item): Boolean {
        main.removeCallbacks(expire)
        return try {
            val type = if (Build.VERSION.SDK_INT >= 29) ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK else 0
            ServiceCompat.startForeground(this,ID,notification(item),type)
            syncHold()
            if (!item.playing) main.postDelayed(expire,60000L)
            true
        } catch (_: RuntimeException) {
            end()
            false
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action
        if (intent != null && action != null) {
            val id = intent.getIntExtra("owner",0)
            when (action) {
                PAUSE -> dispatch(id,"pause")
                PLAY -> dispatch(id,"play")
                STOP -> dispatch(id,"stop")
                MUTE -> dispatch(id,"mute")
                UNMUTE -> dispatch(id,"unmute")
                PREVIOUS -> dispatch(id,"previous")
                NEXT -> dispatch(id,"next")
            }
            if (running !== this && !starting) stopSelf(startId)
            return START_NOT_STICKY
        }
        starting = false
        retired = false
        running = this
        val item = current
        // Promotion is required even if the last view closed during start.
        if (!publish(item ?: Item(0,false))) {
            if (item != null) bridge?.invokeMethod("media",mapOf("id" to item.id,"command" to "unavailable"))
        } else if (item == null) end()
        return START_NOT_STICKY
    }

    private fun release() {
        hold.clear()
        main.removeCallbacks(expire)
        session?.release()
        session = null
        sessionId = 0
        if (running === this) running = null
    }

    private fun end() {
        retired = true
        release()
        ServiceCompat.stopForeground(this,ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // A stale service can still get its final callback after a new
        // player has attached. Never stop or retire the replacement.
        if (running === this || !retired && running == null && starting) {
            val item = current
            val channel = bridge
            current = null
            starting = false
            try {
                if (item != null && channel != null) {
                    owner?.get()?.lostPlaybackService(channel,item.id,removed=true)
                }
            } finally {
                end()
            }
        }
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        // Fallback for an unexpected teardown without onTaskRemoved.
        // A voluntary stop already cleared running in release().
        val item=if (running===this) current else null
        val channel=bridge
        release()
        if (item!=null && channel!=null) {
            current=null
            owner?.get()?.lostPlaybackService(channel,item.id,removed=false)
        }
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
