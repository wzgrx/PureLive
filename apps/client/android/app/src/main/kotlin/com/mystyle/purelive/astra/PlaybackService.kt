package com.mystyle.purelive.astra

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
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
    private data class Item(val id: Int, val playing: Boolean)

    companion object {
        private const val ID = 63402
        internal const val GROUP = "astra.watch"
        private const val PAUSE = "astra.media.pause"
        private const val PLAY = "astra.media.play"
        private const val STOP = "astra.media.stop"
        private var bridge: MethodChannel? = null
        private var current: Item? = null
        private var running: PlaybackService? = null
        private var starting = false
        private var owner: java.lang.ref.WeakReference<MainActivity>? = null

        fun attach(activity: MainActivity,channel: MethodChannel) {
            owner=java.lang.ref.WeakReference(activity)
            bridge=channel
        }

        fun update(app: Context, channel: MethodChannel, id: Int, playing: Boolean): Boolean {
            bridge = channel
            val item = if (id > 0) Item(id,playing) else null
            current = item
            if (item == null) {
                running?.end()
                return true
            }
            val service = running
            if (service != null) return service.publish(item)
            if (!playing || starting) return true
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

        fun detach(channel: MethodChannel?) {
            if (bridge !== channel) return
            current = null
            bridge = null
            owner=null
            running?.end()
        }
    }

    private val main = Handler(Looper.getMainLooper())
    private var session: MediaSession? = null
    private var sessionId = 0
    private val expire = Runnable {
        if (running === this && current?.playing != true) end()
    }

    private fun dispatch(id: Int, command: String) {
        if (running !== this || current?.id != id || id != sessionId) return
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
            },main)
            control.setMetadata(MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE,"PureLive")
                .build())
            control.isActive = true
        }
    }

    @Suppress("DEPRECATION")
    private fun notification(item: Item): Notification {
        val control = player(item.id)
        val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        val open = PendingIntent.getActivity(this,ID,Intent(this,MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),flags)
        control.setSessionActivity(open)
        control.setPlaybackState(PlaybackState.Builder()
            .setActions(PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or
                PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_STOP)
            .setState(if (item.playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                PlaybackState.PLAYBACK_POSITION_UNKNOWN,if (item.playing) 1f else 0f)
            .build())
        fun button(action: String, icon: Int, text: String): Notification.Action {
            val intent = Intent(this,PlaybackService::class.java).setAction(action).putExtra("owner",item.id)
            return Notification.Action.Builder(icon,text,PendingIntent.getService(this,item.id,intent,flags)).build()
        }
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(GROUP,"后台播放",NotificationManager.IMPORTANCE_LOW))
            Notification.Builder(this,GROUP)
        } else Notification.Builder(this).setPriority(Notification.PRIORITY_LOW)
        return builder.setContentTitle("PureLive").setSmallIcon(android.R.drawable.ic_media_play)
            .setContentText(if (item.playing) "正在播放" else "已暂停")
            .setContentIntent(open).setOnlyAlertOnce(true).setOngoing(item.playing)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setStyle(Notification.MediaStyle().setMediaSession(control.sessionToken).setShowActionsInCompactView(0,1))
            .addAction(if (item.playing) button(PAUSE,android.R.drawable.ic_media_pause,"暂停")
                       else button(PLAY,android.R.drawable.ic_media_play,"继续"))
            .addAction(button(STOP,android.R.drawable.ic_menu_close_clear_cancel,"停止"))
            .build()
    }

    private fun publish(item: Item): Boolean {
        main.removeCallbacks(expire)
        return try {
            val type = if (Build.VERSION.SDK_INT >= 29) ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK else 0
            ServiceCompat.startForeground(this,ID,notification(item),type)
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
            }
            if (running !== this && !starting) stopSelf(startId)
            return START_NOT_STICKY
        }
        starting = false
        running = this
        val item = current
        // Promotion is required even if the last view closed during start.
        if (!publish(item ?: Item(0,false))) {
            if (item != null) bridge?.invokeMethod("media",mapOf("id" to item.id,"command" to "unavailable"))
        } else if (item == null) end()
        return START_NOT_STICKY
    }

    private fun release() {
        main.removeCallbacks(expire)
        session?.release()
        session = null
        sessionId = 0
        if (running === this) running = null
    }

    private fun end() {
        release()
        ServiceCompat.stopForeground(this,ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        // stopWithTask also terminates this service when the recent task is
        // swiped away. A voluntary stop already cleared running in release().
        val lost=if (running===this && current!=null) owner?.get() else null
        release()
        if (lost!=null) {
            current=null
            lost.lostPlaybackService()
        }
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
