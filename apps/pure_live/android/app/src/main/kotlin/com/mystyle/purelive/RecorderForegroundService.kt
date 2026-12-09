package com.mystyle.purelive

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager

/**
 * What the recording notifications say (docs/A-界面设计/A14-系统界面/A14.1-系统界面 c3–c5), sent
 * by Dart with every change: [title] and [text] ("正在录制 · 晚风" over the
 * title and quality, or "正在录制 N 个直播间" over the streamers), [since]
 * for the system's clock (no refresh every second), [task] (the one active
 * task's id: a tap opens the recording centre at it, H05.2; null with none
 * or several), [progress] (0–100 while one room joins, a bar; H05.3), the
 * button words and the channel names.
 */
internal data class RecordWords(
    val title: String,
    val text: String,
    val since: Long?,
    val task: String?,
    val progress: Int?,
    val stop: String,
    val center: String,
    val open: String,
    val channel: String,
    val channelDescription: String,
    val alertChannel: String,
    val alertChannelDescription: String,
) {
    companion object {
        /** Reads the channel's map; missing words fall back to 3.x's. */
        fun from(arguments: Any?): RecordWords {
            val map = arguments as? Map<*, *> ?: emptyMap<Any, Any>()
            fun text(key: String, fallback: String, limit: Int = 120) =
                (map[key] as? String)?.trim()?.take(limit)?.ifEmpty { null } ?: fallback
            return RecordWords(
                title = text("title", "直播录制进行中"),
                text = text("text", "", 240),
                since = (map["since"] as? Number)?.toLong(),
                // At most ShareIntakePlugin's MAX_TASK_ID (200), which the centre takes.
                task = (map["task"] as? String)?.trim()?.takeIf { it.isNotEmpty() && it.length <= 200 },
                progress = (map["progress"] as? Number)?.toInt()?.coerceIn(0, 100),
                stop = text("stop", "停止录制"),
                center = text("center", "录制中心"),
                open = text("open", "打开录制中心"),
                channel = text("channel", "录制"),
                channelDescription = text("channelDescription", ""),
                alertChannel = text("alertChannel", "录制提醒"),
                alertChannelDescription = text("alertChannelDescription", ""),
            )
        }
    }
}

/**
 * Foreground lifetime of active recordings (3.x RecorderForegroundService at
 * v3.2.11). The recorder stays in Dart; this service only shows Android that
 * the app is working (data sync) and holds the wake and Wi-Fi locks while it
 * runs. [RecorderPlugin] starts and stops it and learns when Android ends it
 * early: the Android 15 data-sync time limit ([onTimeout]) or an unexpected
 * destroy.
 *
 * The notification (U.14 c2–c5): the record dot in the status bar; who is
 * recorded and since when, updated by Dart ([update]); "停止录制" (Dart stops
 * the recordings, [Listener.onStopRequested]) and "录制中心"; a tap opens the
 * recording centre. Channels "录制" (3.x "Recording") and "录制提醒" for
 * [alert] ("录制已停止", posted by Dart when Android stopped it or a recording
 * failed in the background).
 *
 * Recording after the app is swiped away (M8.1): the recorder runs in the
 * Flutter engine that [MainActivity] (an AudioServiceActivity) keeps cached,
 * so it outlives the activity while this service keeps the process. The one
 * thing that destroys that engine without the activity is audio_service
 * itself: when its media service ends (background playback stopped) and no
 * activity is attached, `AudioServicePlugin.disposeFlutterEngine` destroys
 * the engine, and the recordings with it. While recording, this service
 * therefore binds to the media service (without creating it), so it is not
 * destroyed before the recordings end.
 */
class RecorderForegroundService : Service() {
    internal interface Listener {
        fun onReady()
        fun onStartFailed(message: String)
        fun onEnded(reason: String)
        fun onStopRequested()
        fun onDeferredStopCompleted()
    }

    companion object {
        private const val ACTION_START = "com.mystyle.purelive.recorder.START"
        private const val ACTION_STOP_ALL = "com.mystyle.purelive.recorder.STOP_ALL"
        private const val CHANNEL_ID = "pure_live_recording"
        private const val ALERT_CHANNEL_ID = "pure_live_recording_alerts"
        private const val NOTIFICATION_ID = 20260906

        private val mainHandler = Handler(Looper.getMainLooper())
        internal var listener: Listener? = null
        private var running: RecorderForegroundService? = null
        private var pendingStartCommands = 0
        private var stopRequestedWhileStarting = false
        private var words = RecordWords.from(null)

        private fun runOnMain(block: () -> Unit) {
            if (Looper.myLooper() == Looper.getMainLooper()) {
                block()
            } else {
                mainHandler.post(block)
            }
        }

        internal fun start(context: Context, words: RecordWords) {
            this.words = words
            stopRequestedWhileStarting = false
            val service = running
            if (service != null && service.foreground && !service.stoppedOnRequest && pendingStartCommands == 0) {
                update(context, words)
                post { it.onReady() }
                return
            }
            val intent = Intent(context, RecorderForegroundService::class.java).apply { action = ACTION_START }
            context.startForegroundService(intent)
            pendingStartCommands++
        }

        /** New words for the notification while it shows. */
        internal fun update(context: Context, words: RecordWords) {
            runOnMain {
                this.words = words
                val service = running ?: return@runOnMain
                if (!service.foreground || service.stoppedOnRequest) return@runOnMain
                try {
                    channels(context, words)
                    context.getSystemService(NotificationManager::class.java)
                        ?.notify(NOTIFICATION_ID, service.buildNotification(words))
                } catch (_: Exception) {
                    // Notifications are off; the service keeps running.
                }
            }
        }

        /**
         * Posts the "录制已停止" reminder [id] (one per task, [id] is the task's);
         * it and its button open the recording centre at that task (F02 c2).
         */
        internal fun alert(context: Context, id: String, title: String, text: String, words: RecordWords) {
            try {
                channels(context, words)
                val open = openRecordings(context, taskRequest(id), id)
                val notification = Notification.Builder(context, ALERT_CHANNEL_ID)
                    .setSmallIcon(R.drawable.ic_stat_record_stopped)
                    .setContentTitle(title)
                    .setContentText(text)
                    .setStyle(Notification.BigTextStyle().bigText(text))
                    .setContentIntent(open)
                    .addAction(Notification.Action.Builder(null, words.open, open).build())
                    .setCategory(Notification.CATEGORY_ERROR)
                    .setAutoCancel(true)
                    .build()
                context.getSystemService(NotificationManager::class.java)
                    ?.notify("record_alert:$id", NOTIFICATION_ID + 1, notification)
            } catch (_: Exception) {
                // Notifications are off.
            }
        }

        /** Creates (or renames: 3.x's English "Recording") the two channels. */
        private fun channels(context: Context, words: RecordWords) {
            val manager = context.getSystemService(NotificationManager::class.java) ?: return
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, words.channel, NotificationManager.IMPORTANCE_LOW).apply {
                    description = words.channelDescription
                    setShowBadge(false)
                },
            )
            manager.createNotificationChannel(
                NotificationChannel(ALERT_CHANNEL_ID, words.alertChannel, NotificationManager.IMPORTANCE_DEFAULT).apply {
                    description = words.alertChannelDescription
                },
            )
        }

        /**
         * The recording centre, in the running task or a new activity on the
         * cached engine; at [task] (its id) when given.
         */
        private fun openRecordings(context: Context, request: Int, task: String? = null): PendingIntent =
            PendingIntent.getActivity(
                context,
                request,
                ShareIntakePlugin.openRoute(context, ShareIntakePlugin.ROUTE_RECORDINGS).apply {
                    if (task != null) putExtra(ShareIntakePlugin.EXTRA_TASK, task)
                },
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

        /**
         * The request code of [task]'s reminder: one per task, since Android
         * keeps one pending intent per code and the extras do not tell them
         * apart (with one code, every reminder would open the last task).
         * Clear of the ongoing notification's codes 0–4.
         */
        private fun taskRequest(task: String): Int = 0x1000 + (task.hashCode() and 0x0FFFFFFF)

        /**
         * Stops the service on request (not reported as an interruption).
         *
         * Returns `true` when a [startForegroundService] call is still in flight
         * and the stop has been deferred until [onStartCommand] satisfies
         * Android's mandatory `startForeground()` contract (avoiding
         * `ForegroundServiceDidNotStartInTimeException` on Android 12-17).
         */
        internal fun stop(context: Context): Boolean {
            if (Looper.myLooper() != Looper.getMainLooper()) {
                mainHandler.post { stop(context) }
                return pendingStartCommands > 0
            }
            if (pendingStartCommands > 0) {
                stopRequestedWhileStarting = true
                running?.stoppedOnRequest = true
                return true
            }
            val service = running
            if (service != null) {
                service.stoppedOnRequest = true
                service.releaseLocks()
                try {
                    if (service.foreground) {
                        service.stopForeground(Service.STOP_FOREGROUND_REMOVE)
                        service.foreground = false
                    }
                    service.stopSelf()
                } catch (_: Exception) {
                    // The service is already tearing down.
                }
            } else {
                try {
                    context.stopService(Intent(context, RecorderForegroundService::class.java))
                } catch (_: Exception) {
                    // Stopping an inactive service may throw on background limits.
                }
            }
            return false
        }

        private fun post(action: (Listener) -> Unit) {
            mainHandler.post { listener?.let(action) }
        }
    }

    private var foreground = false
    private var stoppedOnRequest = false
    private var holdingMediaService = false
    private val mediaServiceHold = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, service: IBinder?) = Unit

        override fun onServiceDisconnected(name: ComponentName?) = Unit
    }
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null

    override fun onCreate() {
        super.onCreate()
        running = this
        channels(this, words)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // "停止录制" on the notification: Dart stops the recordings, then
        // releases the service.
        if (intent?.action == ACTION_STOP_ALL) {
            if (foreground && !stoppedOnRequest) post { it.onStopRequested() }
            return START_NOT_STICKY
        }
        if (intent?.action != ACTION_START) {
            if (!foreground) {
                try {
                    stopSelf(startId)
                } catch (_: Exception) {
                    // Already stopping.
                }
            }
            return START_NOT_STICKY
        }
        val shouldStopImmediately = stopRequestedWhileStarting
        pendingStartCommands = (pendingStartCommands - 1).coerceAtLeast(0)
        if (pendingStartCommands == 0) stopRequestedWhileStarting = false
        stoppedOnRequest = shouldStopImmediately
        try {
            channels(this, words)
            val notification = buildNotification(words)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            foreground = true
            if (shouldStopImmediately) {
                try {
                    stopForeground(STOP_FOREGROUND_REMOVE)
                } catch (_: Exception) {
                    // Already leaving foreground.
                }
                foreground = false
                if (pendingStartCommands == 0) post { it.onDeferredStopCompleted() }
                stopSelf(startId)
                return START_NOT_STICKY
            }
            acquireLocks()
            holdMediaService()
            post { it.onReady() }
        } catch (exception: Exception) {
            stoppedOnRequest = true
            foreground = false
            if (shouldStopImmediately) {
                if (pendingStartCommands == 0) post { it.onDeferredStopCompleted() }
            } else {
                post { it.onStartFailed(exception.localizedMessage ?: "Foreground service startup failed") }
            }
            try {
                stopSelf(startId)
            } catch (_: Exception) {
                // Already stopping.
            }
        }
        return START_NOT_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    // Android 15-17 limit background data-sync services to six hours a day and
    // require a prompt stop here.
    override fun onTimeout(startId: Int, fgsType: Int) {
        if (fgsType != ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC) return
        val notify = !stoppedOnRequest
        stoppedOnRequest = true
        if (notify) post { it.onEnded("timeout") }
        releaseMediaService()
        releaseLocks()
        try {
            if (foreground) stopForeground(STOP_FOREGROUND_REMOVE)
        } catch (_: Exception) {
            // Already leaving foreground.
        }
        foreground = false
        try {
            stopSelf()
        } catch (_: Exception) {
            // Already stopping.
        }
    }

    override fun onDestroy() {
        releaseMediaService()
        releaseLocks()
        val wasForeground = foreground
        foreground = false
        if (running === this) {
            running = null
            if (pendingStartCommands == 0) stopRequestedWhileStarting = false
        }
        if (wasForeground && !stoppedOnRequest) post { it.onEnded("service_stopped") }
        super.onDestroy()
    }

    private fun acquireLocks() {
        if (wakeLock?.isHeld != true) {
            try {
                val power = getSystemService(Context.POWER_SERVICE) as? PowerManager
                wakeLock = power?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "$packageName:recording")?.apply {
                    setReferenceCounted(false)
                    acquire()
                }
            } catch (_: Exception) {
                // Recording continues without the wake lock.
            }
        }
        if (wifiLock?.isHeld != true) {
            try {
                val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    WifiManager.WIFI_MODE_FULL_LOW_LATENCY
                } else {
                    @Suppress("DEPRECATION")
                    WifiManager.WIFI_MODE_FULL_HIGH_PERF
                }
                wifiLock = wifi?.createWifiLock(mode, "$packageName:recording")?.apply {
                    setReferenceCounted(false)
                    acquire()
                }
            } catch (_: Exception) {
                // Recording continues without the Wi-Fi lock.
            }
        }
    }

    // Flags 0: binds when audio_service's media service runs (or once it
    // starts), never starts it.
    private fun holdMediaService() {
        if (holdingMediaService) return
        val intent = Intent("android.media.browse.MediaBrowserService")
            .setClassName(this, "com.ryanheise.audioservice.AudioService")
        holdingMediaService = try {
            bindService(intent, mediaServiceHold, 0)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun releaseMediaService() {
        if (!holdingMediaService) return
        holdingMediaService = false
        try {
            unbindService(mediaServiceHold)
        } catch (_: Exception) {
            // Never bound.
        }
    }

    private fun releaseLocks() {
        val wifi = wifiLock
        wifiLock = null
        if (wifi != null) {
            try {
                if (wifi.isHeld) wifi.release()
            } catch (_: Exception) {
                // Already released or under-locked by the system.
            }
        }
        val wake = wakeLock
        wakeLock = null
        if (wake != null) {
            try {
                if (wake.isHeld) wake.release()
            } catch (_: Exception) {
                // Already released or under-locked by the system.
            }
        }
    }

    private fun buildNotification(words: RecordWords): Notification {
        val stopAll = PendingIntent.getService(
            this,
            3,
            Intent(this, RecorderForegroundService::class.java).setAction(ACTION_STOP_ALL),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_recording)
            .setContentTitle(words.title)
            .setContentText(words.text)
            // Codes 0 and 4 stay: FLAG_UPDATE_CURRENT replaces the extras, so
            // the task goes again when a second recording starts (H05.2).
            .setContentIntent(openRecordings(this, 0, words.task))
            .addAction(Notification.Action.Builder(null, words.stop, stopAll).build())
            .addAction(Notification.Action.Builder(null, words.center, openRecordings(this, 4, words.task)).build())
            .setCategory(Notification.CATEGORY_PROGRESS)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
        val since = words.since
        if (since != null) builder.setWhen(since).setShowWhen(true).setUsesChronometer(true)
        // The join's bar (H05.3); cleared explicitly once it ends.
        val progress = words.progress
        if (progress != null) builder.setProgress(100, progress, false) else builder.setProgress(0, 0, false)
        return builder.build()
    }
}
