package com.mystyle.purelive.astra

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** The Dart engine owns the writers. No sticky restart, boot start or account access. */
class RecordingService : Service() {
    private data class State(val count: Int, val since: Long, val stopping: Boolean, val phase: String = "saving",
                             val revision: Long = 0L)

    private enum class Stage { Idle, Launching, Running, FinishAfterLaunch }

    companion object {
        internal const val GROUP = "astra-archive-v1"
        private const val ID = 630036
        private const val OPEN = "com.mystyle.purelive.astra.ARCHIVE"
        private const val STOP = "com.mystyle.purelive.astra.END_CAPTURE"
        private var bridge: MethodChannel? = null
        private var attached = false
        private var instance: RecordingService? = null
        // All transitions run on the platform thread. Never call stopSelf
        // between the launch request and Android delivering onStartCommand.
        private var stage = Stage.Idle
        private var desired: State? = null

        private fun request(app: Context, next: State?): Boolean {
            desired = next
            if (stage == Stage.Launching || stage == Stage.FinishAfterLaunch) {
                stage = if (next == null) Stage.FinishAfterLaunch else Stage.Launching
                return true
            }
            val service = instance
            if (next == null) {
                service?.end()
                return true
            }
            if (service != null) {
                val posted = service.update(next)
                // The first onStartCommand acknowledgement may already refer
                // to a superseded writer. Confirm the actual displayed group.
                bridge?.invokeMethod(if (posted) "running" else "noticeUnavailable", next.revision)
                return true
            }
            stage = Stage.Launching
            return try {
                checkNotNull(ContextCompat.startForegroundService(app, Intent(app, RecordingService::class.java)))
                true
            } catch (_: RuntimeException) {
                stage = Stage.Idle
                desired = null
                false
            }
        }

        private const val ALERTS = "astra-archive-errors-v1"

        fun refreshLabels(context: Context) {
            SystemLabels.rename(context,GROUP,"录制状态")
            SystemLabels.rename(context,ALERTS,"录制中断提醒")
            val service=instance ?: return
            val state=desired ?: return
            service.getSystemService(NotificationManager::class.java)?.notify(ID,service.notification(state))
        }

        private fun openCenter(context: Context): PendingIntent {
            val intent = Intent(context, MainActivity::class.java)
                .setAction(OPEN).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            return PendingIntent.getActivity(context, ID, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }

        /** Only the terminal state is shared with Android. Details stay in the app. */
        private fun reportFailure(context: Context): Boolean {
            if (Build.VERSION.SDK_INT >= 33 && ContextCompat.checkSelfPermission(context,
                    android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED) return false
            val manager = context.getSystemService(NotificationManager::class.java) ?: return false
            if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) return false
            if (Build.VERSION.SDK_INT >= 26) {
                manager.createNotificationChannel(NotificationChannel(
                    ALERTS, SystemLabels["录制中断提醒"], NotificationManager.IMPORTANCE_DEFAULT))
                if (manager.getNotificationChannel(ALERTS)?.importance == NotificationManager.IMPORTANCE_NONE) {
                    return false
                }
            }
            val open = openCenter(context)
            val alert = NotificationCompat.Builder(context, ALERTS)
                .setSmallIcon(R.drawable.astra_recording)
                .setContentTitle(SystemLabels["有录制任务未完成"])
                .setContentText(SystemLabels["轻触进入录制中心，查看原因或重试"])
                .setContentIntent(open)
                .setCategory(NotificationCompat.CATEGORY_ERROR)
                .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
                .setOnlyAlertOnce(true)
                .setAutoCancel(true)
                .addAction(0, SystemLabels["录制中心"], open)
                .build()
            manager.notify(ID + 2, alert)
            return true
        }

        private fun takeOpen(intent: Intent?): Boolean {
            if (intent == null || intent.action != OPEN) return false
            intent.action = null
            return true
        }

        fun incoming(intent: Intent) {
            if (attached && takeOpen(intent)) bridge?.invokeMethod("open", null)
        }

        fun bind(context: Context, messenger: BinaryMessenger, initial: () -> Intent?): MethodChannel {
            val app = context.applicationContext
            val port = MethodChannel(messenger, "astra/recorder")
            bridge = port
            attached = false
            port.setMethodCallHandler { call, result ->
                if (bridge !== port) {
                    result.error("detached", "Recorder detached", null)
                    return@setMethodCallHandler
                }
                when (call.method) {
                    "ready" -> {
                        attached = true
                        result.success(takeOpen(initial()))
                    }
                    "failure" -> result.success(runCatching { reportFailure(app) }.getOrDefault(false))
                    "notifications" -> {
                        val channel = Build.VERSION.SDK_INT < 26 ||
                            app.getSystemService(NotificationManager::class.java)
                                .getNotificationChannel(GROUP)?.importance != NotificationManager.IMPORTANCE_NONE
                        result.success(channel && NotificationManagerCompat.from(app).areNotificationsEnabled())
                    }
                    "state" -> {
                        val count = (call.argument<Number>("count")?.toInt() ?: 0).coerceIn(0, 10)
                        val since = call.argument<Number>("since")?.toLong() ?: System.currentTimeMillis()
                        val phase = when (val requested = call.argument<String>("phase").orEmpty()) {
                            "saving", "packing", "retry", "starting", "writing" -> requested
                            else -> if (call.argument<Boolean>("saving") == true) "saving" else "writing"
                        }
                        val revision = call.argument<Number>("revision")?.toLong() ?: 0L
                        val next = if (count == 0) null else State(count, since,
                            phase == "saving" || phase == "packing", phase, revision)
                        result.success(request(app, next))
                    }
                    else -> result.notImplemented()
                }
            }
            return port
        }

        fun detach(port: MethodChannel?) {
            port?.setMethodCallHandler(null)
            if (bridge !== port) return
            attached = false
            bridge = null
            desired = null
            if (stage == Stage.Launching) stage = Stage.FinishAfterLaunch
            instance?.end()
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun notification(value: State): Notification {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(GROUP, SystemLabels["录制状态"], NotificationManager.IMPORTANCE_LOW))
        }
        val open = openCenter(this)
        val stop = PendingIntent.getService(this, ID + 1,
            Intent(this, RecordingService::class.java).setAction(STOP).putExtra("revision", value.revision),
            PendingIntent.FLAG_CANCEL_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val builder = NotificationCompat.Builder(this, GROUP)
            .setSmallIcon(R.drawable.astra_recording)
            .setContentTitle(when (value.phase) {
                "saving" -> SystemLabels["正在保存录制"]
                "packing" -> SystemLabels["正在转封装"]
                "retry" -> SystemLabels["正在重新连接"]
                "starting" -> SystemLabels["正在准备录制"]
                else -> SystemLabels["{count} 路录制中"].replace("{count}",value.count.toString())
            })
            .setContentText(SystemLabels["轻触查看录制中心"])
            .setContentIntent(open)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setWhen(value.since)
            .setUsesChronometer(value.phase == "writing")
            .addAction(0, SystemLabels["录制中心"], open)
        if (!value.stopping) builder.addAction(0, SystemLabels["停止全部录制"], stop)
        return builder.build()
    }

    private fun publish(value: State) {
        val notification = notification(value)
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(ID, notification)
        }
    }

    private val hold by lazy {
        PlaybackHold(applicationContext, android.os.Handler(mainLooper), recording = true)
    }

    private fun keep(state: State) {
        hold.update(ID, waiting = state.phase == "retry", useWifi = state.phase == "writing")
    }

    private fun update(state: State): Boolean {
        // A failed notification update does not cancel a running writer.
        keep(state)
        return runCatching {
            getSystemService(NotificationManager::class.java).notify(ID, notification(state))
        }.isSuccess
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val state = desired
        if (intent?.action == STOP) {
            val revision = intent.getLongExtra("revision", -1L)
            if (instance === this && stage == Stage.Running && state != null &&
                !state.stopping && revision == state.revision) {
                bridge?.invokeMethod("stop", revision)
            } else if (stage == Stage.Idle && state == null) {
                stopSelfResult(startId)
            }
            return START_NOT_STICKY
        }
        try {
            // Satisfy the foreground launch even for a task cancelled in
            // the short interval before this callback. Never restart it.
            publish(state ?: State(0, System.currentTimeMillis(), true))
            instance = this
            stage = Stage.Running
            if (state == null || bridge == null) {
                end()
            } else {
                keep(state)
                bridge?.invokeMethod("running", state.revision)
            }
        } catch (_: RuntimeException) {
            desired = null
            stage = Stage.Idle
            end()
            if (state != null) bridge?.invokeMethod("unavailable", state.revision)
        }
        return START_NOT_STICKY
    }

    @Suppress("DEPRECATION")
    private fun end() {
        if (instance === this) {
            instance = null
            stage = Stage.Idle
        }
        hold.clear()
        try {
            if (Build.VERSION.SDK_INT >= 24) stopForeground(STOP_FOREGROUND_REMOVE)
            else stopForeground(true)
        } catch (_: RuntimeException) {
            // System teardown may already have removed the foreground token.
            // Still finish the service and deliver the interruption revision.
        } finally {
            stopSelf()
        }
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        if (instance !== this) {
            stopSelfResult(startId)
            return
        }
        val expired = desired
        desired = null
        end()
        if (expired != null) bridge?.invokeMethod("timeout", expired.revision)
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        if (instance === this || stage == Stage.Launching) {
            val removed = desired
            request(applicationContext, null)
            if (removed != null) bridge?.invokeMethod("removed", removed.revision)
        }
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        hold.clear()
        if (instance === this) {
            val lost = desired
            instance = null
            stage = Stage.Idle
            desired = null
            if (lost != null) bridge?.invokeMethod("unavailable", lost.revision)
        }
        super.onDestroy()
    }
}
