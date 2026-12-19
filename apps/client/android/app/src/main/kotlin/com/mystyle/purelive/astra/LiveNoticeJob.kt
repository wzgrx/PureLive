package com.mystyle.purelive.astra

import android.app.job.JobParameters
import android.app.job.JobService
import android.os.Handler
import android.os.Looper
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

class LiveNoticeJob : JobService() {
    private val main=Handler(Looper.getMainLooper())
    private var engine: FlutterEngine? = null
    private var publicHttp: PublicSiteHttp? = null
    private var port: MethodChannel? = null
    private var current: JobParameters? = null
    private var deadline: Runnable? = null
    // Post to the same looper as the channel handler and bind cancellation
    // to this job. A later run must not inherit a pending cancellation.
    private val invalidate: () -> Unit = {
        val task=current
        if (task!=null) main.post { finish(task) }
    }

    override fun onStartJob(params: JobParameters): Boolean {
        if (!LiveNotices.active(this) || current != null) return false
        val started = System.currentTimeMillis()
        val version = LiveNotices.revision(this)
        val lifecycle = LiveNotices.foregroundEpoch
        // A replacement service can start before the previous engine's
        // completion callback. Only one engine may commit a slice and cursor.
        LiveNotices.invalidateWorker?.invoke()
        current=params
        LiveNotices.invalidateWorker=invalidate
        deadline=Runnable { finish(params) }.also { main.postDelayed(it,85000L) }
        fun usable() = current === params && LiveNotices.invalidateWorker === invalidate &&
            lifecycle == LiveNotices.foregroundEpoch &&
            LiveNotices.active(this) && version==LiveNotices.revision(this)
        try {
            val loader=FlutterInjector.instance().flutterLoader()
            loader.startInitialization(applicationContext)
            loader.ensureInitializationCompleteAsync(applicationContext,emptyArray(),main,Runnable {
                if (!usable()) { finish(params); return@Runnable }
                try {
                    val runtime=FlutterEngine(applicationContext,emptyArray<String>(),false)
                    engine=runtime
                    publicHttp=PublicSiteHttp(runtime.dartExecutor.binaryMessenger)
                    val channel=MethodChannel(runtime.dartExecutor.binaryMessenger,"astra/alerts-worker")
                    port=channel
                    var batch: LiveNotices.Batch? = null
                    var completed=false
                    channel.setMethodCallHandler { call, result ->
                        try {
                            if (completed) {
                                result.success(null)
                                return@setMethodCallHandler
                            }
                            when (call.method) {
                                "rooms" -> {
                                    val request = if (usable() && batch==null) LiveNotices.slice(this) else null
                                    if (request != null) batch=request
                                    result.success(request?.rooms.orEmpty())
                                }
                                "done","failed" -> {
                                    completed=true
                                    val request=batch
                                    batch=null
                                    if (call.method=="done" && request!=null && usable()) {
                                        val payload=call.arguments
                                        val partial=payload as? Map<*,*>
                                        val rows=(partial?.get("results") ?: payload) as? List<*>
                                        val resume=partial?.get("resumeKey") as? String
                                        if (rows!=null) LiveNotices.accept(this,request,rows,started,resume)
                                    }
                                    result.success(null)
                                    main.post { finish(params) }
                                }
                                else -> result.notImplemented()
                            }
                        } catch (_: Exception) {
                            completed=true
                            result.error("alerts","Unable to read notification data",null)
                            main.post { finish(params) }
                        }
                    }
                    runtime.dartExecutor.executeDartEntrypoint(
                        DartExecutor.DartEntrypoint(loader.findAppBundlePath(),"astraLiveAlerts"))
                } catch (_: Exception) { finish(params) }
            })
        } catch (_: Exception) { release(); return false }
        return true
    }

    private fun finish(params: JobParameters) {
        if (current !== params) return
        release()
        jobFinished(params,false)
    }

    private fun release() {
        deadline?.let { main.removeCallbacks(it) }
        deadline=null
        if (LiveNotices.invalidateWorker === invalidate) LiveNotices.invalidateWorker=null
        current=null
        val oldPort=port
        val oldHttp=publicHttp
        val oldEngine=engine
        port=null
        publicHttp=null
        engine=null
        runCatching { oldPort?.setMethodCallHandler(null) }
        runCatching { oldHttp?.dispose() }
        runCatching { oldEngine?.destroy() }
    }
    override fun onStopJob(params: JobParameters): Boolean {
        if (current?.jobId == params.jobId) release()
        return false
    }
    override fun onDestroy() {
        release()
        super.onDestroy()
    }
}
