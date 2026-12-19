package com.mystyle.purelive.astra

import android.app.Activity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.MediaRecorder
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.provider.MediaStore
import android.util.DisplayMetrics
import android.view.WindowManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.min

// Local UI only. No LAN command, file endpoint, microphone or boot receiver.
internal class ScreenMoviePrompt(private val activity: Activity, messenger: BinaryMessenger) {
    private val port = MethodChannel(messenger, "astra/screen_movie")
    private var selecting = false
    private val update: (String) -> Unit = { state -> port.invokeMethod("state", state) }

    init {
        ScreenMovie.listener = update
        port.setMethodCallHandler { call, result ->
            when (call.method) {
                "state" -> result.success(if (selecting) "choosing" else ScreenMovie.phase)
                "stop" -> {
                    selecting = false
                    ScreenMovie.end()
                    result.success(null)
                }
                "start" -> {
                    try {
                        check(!selecting && ScreenMovie.phase=="idle" && !activity.isFinishing && !activity.isDestroyed)
                        if (!ScreenMovie.canNotify(activity)) {
                            result.error("notifications","Recording notification is disabled",null)
                            return@setMethodCallHandler
                        }
                        val manager=activity.getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
                        selecting = true
                        activity.startActivityForResult(manager.createScreenCaptureIntent(), REQUEST)
                        result.success(null)
                    } catch (e: Exception) {
                        selecting=false
                        result.error("capture",e.javaClass.simpleName,null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    fun receive(request: Int, status: Int, data: Intent?): Boolean {
        if (request!=REQUEST) return false
        if (!selecting) return true
        selecting=false
        if (status!=Activity.RESULT_OK || data==null || activity.isFinishing || activity.isDestroyed) {
            update("cancelled")
            return true
        }
        ScreenMovie.begin(activity,data)
        return true
    }

    fun detach() {
        selecting=false
        port.setMethodCallHandler(null)
        if (ScreenMovie.listener===update) {
            ScreenMovie.listener=null
            ScreenMovie.end()
        }
    }

    companion object { private const val REQUEST=6392 }
}

class ScreenMovie : Service() {
    companion object {
        private const val GROUP="astra.local.movie"
        private const val ID=7812
        private const val STOP="astra.local.movie.STOP"
        private val main=Handler(Looper.getMainLooper())
        private var active: ScreenMovie?=null
        private var pending: Intent?=null
        private var generation=0
        internal var listener: ((String)->Unit)?=null
        internal var phase="idle"
            private set

        fun refreshLabels(context: Context) {
            SystemLabels.rename(context,GROUP,"本机录屏")
            val service=active ?: return
            if (service.stopping.get()) return
            val stop=service.stopAction ?: return
            service.getSystemService(NotificationManager::class.java)?.notify(ID,service.statusNotice(stop))
        }

        internal fun canNotify(context: Context): Boolean {
            if (Build.VERSION.SDK_INT>=33 && context.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS)
                != android.content.pm.PackageManager.PERMISSION_GRANTED) return false
            if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) return false
            if (Build.VERSION.SDK_INT>=26) {
                val manager=context.getSystemService(NotificationManager::class.java)
                manager.createNotificationChannel(NotificationChannel(GROUP,SystemLabels["本机录屏"],NotificationManager.IMPORTANCE_LOW))
                return manager.getNotificationChannel(GROUP)?.importance!=NotificationManager.IMPORTANCE_NONE
            }
            return true
        }

        private fun state(key: String) {
            phase=if (key=="starting" || key=="recording" || key=="saving") key else "idle"
            listener?.invoke(key)
        }

        internal fun begin(context: Context, consent: Intent) {
            if (phase!="idle" || pending!=null || active!=null) return
            val stamp=++generation
            // A one-shot result only in memory. Never serialize it or replay it
            // if Android restarts this process.
            pending=consent
            state("starting")
            try {
                val launch=Intent(context,ScreenMovie::class.java).putExtra("generation",stamp)
                if (Build.VERSION.SDK_INT>=26) context.startForegroundService(launch)
                else context.startService(launch)
                main.postDelayed({
                    if (stamp==generation && pending!=null) {
                        pending=null
                        state("failed")
                    }
                },8000L)
            } catch (_: Exception) {
                pending=null
                state("failed")
            }
        }

        internal fun end() {
            if (pending!=null) {
                pending=null
                state("cancelled")
            }
            active?.finish()
        }
    }

    private val workerThread=HandlerThread("PureLive-local-movie")
    private lateinit var worker: Handler
    private val stopping=AtomicBoolean()
    private var projection: MediaProjection?=null
    private var display: VirtualDisplay?=null
    private var surface: android.view.Surface?=null
    private var recorder: MediaRecorder?=null
    private var descriptor: ParcelFileDescriptor?=null
    private var movie: Uri?=null
    private var legacy: File?=null
    private var started=false
    private var destroyed=false
    private val callback=object : MediaProjection.Callback() {
        override fun onStop() { main.post { finish() } }
    }

    // Retain the exact stop action and chronometer origin of this projection.
    private var stopAction: PendingIntent?=null
    private var noticeStart=0L
    private fun statusNotice(stop: PendingIntent) = NotificationCompat.Builder(this,GROUP)
        .setSmallIcon(R.drawable.astra_recording)
        .setContentTitle(SystemLabels["PureLive 正在录制屏幕"])
        .setContentText(SystemLabels["仅保存画面到本机，轻触停止录屏"])
        .setContentIntent(stop).setOngoing(true).setUsesChronometer(true)
        .setWhen(noticeStart).setOnlyAlertOnce(true)
        .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
        .addAction(0,SystemLabels["停止并保存"],stop).build()

    override fun onBind(intent: Intent?): IBinder?=null

    override fun onStartCommand(intent: Intent?,flags: Int,startId: Int): Int {
        val ticket=intent?.getIntExtra("generation",-1) ?: -1
        if (intent?.action==STOP) {
            if (ticket==generation && active===this) finish()
            if (active==null) stopSelf(startId)
            return START_NOT_STICKY
        }
        if (active!=null) return START_NOT_STICKY
        val consent=pending
        if (ticket!=generation || consent==null) {
            stopSelf(startId)
            return START_NOT_STICKY
        }
        pending=null
        active=this
        workerThread.start()
        worker=Handler(workerThread.looper)
        try {
            check(canNotify(this))
            val stop=PendingIntent.getService(this,ticket,
                Intent(this,ScreenMovie::class.java).setAction(STOP).putExtra("generation",ticket),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            stopAction=stop
            noticeStart=System.currentTimeMillis()
            val notification=statusNotice(stop)
            if (Build.VERSION.SDK_INT>=29) {
                startForeground(ID,notification,ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
            } else startForeground(ID,notification)
            val size=dimensions()
            worker.post {
                try {
                    if (!stopping.get()) record(consent,size)
                } catch (_: Exception) { main.post { finish() } }
            }
        } catch (_: Exception) { finish() }
        return START_NOT_STICKY
    }

    @Suppress("DEPRECATION")
    private fun dimensions(): IntArray {
        val wm=getSystemService(Context.WINDOW_SERVICE) as WindowManager
        val (width,height)=if (Build.VERSION.SDK_INT>=30) {
            val bounds=wm.maximumWindowMetrics.bounds
            bounds.width() to bounds.height()
        } else {
            val metrics=DisplayMetrics()
            wm.defaultDisplay.getRealMetrics(metrics)
            metrics.widthPixels to metrics.heightPixels
        }
        require(width>0 && height>0)
        val scale=min(1.0,min(1920.0/maxOf(width,height),1080.0/minOf(width,height)))
        fun align(px: Int)=((px*scale).toInt()/16*16).coerceAtLeast(16)
        return intArrayOf(align(width),align(height),resources.displayMetrics.densityDpi)
    }

    private fun output(): ParcelFileDescriptor {
        val filename="PureLive-Screen-"+System.currentTimeMillis()+".mp4"
        if (Build.VERSION.SDK_INT>=29) {
            val values=ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME,filename)
                put(MediaStore.MediaColumns.MIME_TYPE,"video/mp4")
                put(MediaStore.MediaColumns.RELATIVE_PATH,"Movies/PureLive")
                put(MediaStore.MediaColumns.IS_PENDING,1)
            }
            val location=requireNotNull(contentResolver.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI,values))
            movie=location
            return requireNotNull(contentResolver.openFileDescriptor(location,"rw"))
        }
        val folder=requireNotNull(getExternalFilesDir(Environment.DIRECTORY_MOVIES))
        val owned=File(folder,filename)
        check(owned.createNewFile())
        legacy=owned
        return ParcelFileDescriptor.open(owned,ParcelFileDescriptor.MODE_READ_WRITE)
    }

    @Suppress("DEPRECATION")
    private fun record(consent: Intent,size: IntArray) {
        val manager=getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
        val session=requireNotNull(manager.getMediaProjection(Activity.RESULT_OK,consent))
        projection=session
        session.registerCallback(callback,main)
        if (stopping.get()) return
        val out=output()
        descriptor=out
        val writer=if (Build.VERSION.SDK_INT>=31) MediaRecorder(this) else MediaRecorder()
        recorder=writer
        writer.setVideoSource(MediaRecorder.VideoSource.SURFACE)
        writer.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
        writer.setVideoEncoder(MediaRecorder.VideoEncoder.H264)
        writer.setVideoSize(size[0],size[1])
        writer.setVideoFrameRate(30)
        writer.setVideoEncodingBitRate(6_000_000)
        writer.setOutputFile(out.fileDescriptor)
        writer.setOnErrorListener { _,_,_ -> main.post { finish() } }
        writer.prepare()
        if (stopping.get()) return
        val input=writer.surface
        surface=input
        display=requireNotNull(session.createVirtualDisplay("PureLive local video",
            size[0],size[1],size[2],DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
            input,null,worker))
        if (stopping.get()) return
        writer.start()
        started=true
        main.post { if (!stopping.get() && active===this) state("recording") }
    }

    private fun finish() {
        if (!stopping.compareAndSet(false,true)) return
        if (active===this) state("saving")
        worker.post {
            var saved=started && runCatching { recorder?.stop() }.isSuccess
            runCatching { display?.release() }
            runCatching { projection?.unregisterCallback(callback) }
            runCatching { projection?.stop() }
            runCatching { surface?.release() }
            runCatching { recorder?.release() }
            runCatching { descriptor?.close() }
            movie?.let { location ->
                if (saved) saved=runCatching {
                    val ready=ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING,0) }
                    contentResolver.update(location,ready,null,null)==1
                }.getOrDefault(false)
                if (!saved) runCatching { contentResolver.delete(location,null,null) }
            }
            if (!saved) runCatching { legacy?.delete() }
            workerThread.quitSafely()
            main.post {
                if (active===this) {
                    active=null
                    if (!destroyed) stopSelf()
                    state(if (!saved) "failed" else if (legacy==null) "saved" else "savedLocal")
                }
            }
        }
    }

    override fun onDestroy() {
        destroyed=true
        if (active===this) finish()
        super.onDestroy()
    }
}
