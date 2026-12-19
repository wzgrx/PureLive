package com.mystyle.purelive.astra

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

// The WebRTC plugin obtains projection consent. This service owns only the
// visible foreground notification, and never starts a projection itself.
class MirrorIndicator : Service() {
    companion object {
        private const val CHANNEL="astra.lan.sharing"
        private const val NUMBER=63487
        private const val STOP="astra.local.STOP_SHARE"
        private val handler=Handler(Looper.getMainLooper())
        private var port: MethodChannel?=null
        private var pending: MethodChannel.Result?=null
        private var live: MirrorIndicator?=null
        private var ticket=0
        private var serial=0

        fun refreshLabels(context: Context) {
            SystemLabels.rename(context,CHANNEL,"屏幕共享")
            val service=live ?: return
            if (ticket==0 || pending!=null) return
            val stop=service.stopAction ?: return
            service.getSystemService(NotificationManager::class.java)?.notify(NUMBER,service.statusNotice(stop))
        }

        private fun clear(notify: Boolean) {
            val stamp=ticket
            ticket=0
            val reply=pending
            pending=null
            val service=live
            live=null
            service?.stopSelf()
            reply?.success(false)
            if (notify && stamp!=0) port?.invokeMethod("stop",stamp)
        }

        fun bind(context: Context,messenger: BinaryMessenger): MethodChannel {
            val channel=MethodChannel(messenger,"astra/screen_share")
            port=channel
            channel.setMethodCallHandler { call,result ->
                val stamp=(call.arguments as? Number)?.toInt() ?: 0
                when (call.method) {
                    "stop" -> {
                        if (stamp==ticket) clear(false)
                        result.success(null)
                    }
                    "begin" -> {
                        if (stamp<=0 || ticket!=0 || ScreenMovie.phase!="idle") {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        ticket=stamp
                        pending=result
                        val sequence=++serial
                        try {
                            val command=Intent(context,MirrorIndicator::class.java).putExtra("serial",sequence)
                            if (Build.VERSION.SDK_INT>=26) context.startForegroundService(command)
                            else context.startService(command)
                            handler.postDelayed({
                                if (sequence==serial && pending!=null) clear(false)
                            },7000L)
                        } catch (_: Exception) { clear(false) }
                    }
                    else -> result.notImplemented()
                }
            }
            return channel
        }

        fun detach(channel: MethodChannel?) {
            channel?.setMethodCallHandler(null)
            if (port===channel) {
                clear(true)
                port=null
            }
        }
    }

    // Retain the exact stop action and chronometer origin of this projection.
    private var stopAction: PendingIntent?=null
    private var noticeStart=0L
    private fun statusNotice(stop: PendingIntent) = NotificationCompat.Builder(this,CHANNEL)
        .setContentTitle(SystemLabels["PureLive 正在共享屏幕"])
        .setContentText(SystemLabels["仅发送画面，轻触停止共享"])
        .setSmallIcon(R.drawable.astra_recording)
        .setContentIntent(stop).addAction(0,SystemLabels["停止共享"],stop)
        .setOngoing(true).setUsesChronometer(true)
        .setWhen(noticeStart).setOnlyAlertOnce(true).build()

    override fun onBind(intent: Intent?): IBinder?=null
    override fun onStartCommand(intent: Intent?,flags: Int,startId: Int): Int {
        if (intent==null || intent.getIntExtra("serial",-1)!=serial || ticket==0) {
            if (live==null) stopSelf(startId)
            return START_NOT_STICKY
        }
        if (intent.action==STOP) {
            clear(true)
            stopSelf(startId)
            return START_NOT_STICKY
        }
        try {
            live=this
            check(NotificationManagerCompat.from(this).areNotificationsEnabled())
            if (Build.VERSION.SDK_INT>=26) {
                val manager=getSystemService(NotificationManager::class.java)
                manager.createNotificationChannel(NotificationChannel(CHANNEL,SystemLabels["屏幕共享"],NotificationManager.IMPORTANCE_LOW))
                check(manager.getNotificationChannel(CHANNEL)?.importance!=NotificationManager.IMPORTANCE_NONE)
            }
            val stop=PendingIntent.getService(this,serial,
                Intent(this,MirrorIndicator::class.java).setAction(STOP).putExtra("serial",serial),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            stopAction=stop
            noticeStart=System.currentTimeMillis()
            val notice=statusNotice(stop)
            if (Build.VERSION.SDK_INT>=29) startForeground(NUMBER,notice,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
            else startForeground(NUMBER,notice)
            val result=pending
            pending=null
            result?.success(true)
        } catch (_: Exception) { clear(true) }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        if (live===this) {
            live=null
            clear(true)
        }
        super.onDestroy()
    }
}
