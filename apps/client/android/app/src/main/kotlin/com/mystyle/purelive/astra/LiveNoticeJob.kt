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
    private var port: MethodChannel? = null
    private var current: JobParameters? = null
    private val deadline = Runnable { current?.let { finish(it) } }

    override fun onStartJob(params: JobParameters): Boolean {
        if (!LiveNotices.active(this) || current != null) return false
        val started = System.currentTimeMillis()
        val version = LiveNotices.revision(this)
        current=params
        main.postDelayed(deadline,85000L)
        fun usable() = current === params && LiveNotices.active(this) && version==LiveNotices.revision(this)
        try {
            val loader=FlutterInjector.instance().flutterLoader()
            loader.startInitialization(applicationContext)
            loader.ensureInitializationCompleteAsync(applicationContext,emptyArray(),main,Runnable {
                if (!usable()) { finish(params); return@Runnable }
                try {
                    val runtime=FlutterEngine(applicationContext,emptyArray<String>(),false)
                    engine=runtime
                    val channel=MethodChannel(runtime.dartExecutor.binaryMessenger,"astra/alerts-worker")
                    port=channel
                    var loaded=false
                    channel.setMethodCallHandler { call, result ->
                        try {
                            when (call.method) {
                                "rooms" -> {
                                    val rooms = if (usable() && !loaded) LiveNotices.slice(this) else emptyList()
                                    loaded=true
                                    result.success(rooms)
                                }
                                "done","failed" -> {
                                    if (call.method=="done" && usable()) {
                                        val changes = (call.arguments as? List<*>)?.filterIsInstance<Map<*,*>>().orEmpty()
                                        changes.take(20).forEach { LiveNotices.observe(this,it,started) }
                                    }
                                    result.success(null)
                                    main.post { finish(params) }
                                }
                                else -> result.notImplemented()
                            }
                        } catch (_: Exception) {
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
        main.removeCallbacks(deadline)
        current=null
        port?.setMethodCallHandler(null)
        port=null
        engine?.destroy()
        engine=null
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
