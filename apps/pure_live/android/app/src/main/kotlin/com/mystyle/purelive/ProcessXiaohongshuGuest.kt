package com.mystyle.purelive

import android.app.Activity
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Message
import android.os.Messenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

/** Finite jobs in a separately owned WebView process, with cleanup acknowledgement. */
internal class ProcessXiaohongshuGuest(private val activityProvider: () -> Activity?) {
    private val main = Handler(Looper.getMainLooper())
    private var active: Run? = null
    private var poisoned = false
    val isRunning: Boolean get() = active != null
    fun owns(id: String?): Boolean = id != null && active?.id == id
    private class Run(val id: String, val activity: Activity, val result: MethodChannel.Result) {
        val owner = UUID.randomUUID().toString()
        var bound = false
        var cancelled = false
        var stage = "created"
        var networkCode = 0
        var remote: Messenger? = null
        var timeout: Runnable? = null
        var connection: ServiceConnection? = null
        val waiters = mutableListOf<MethodChannel.Result>()
    }
    fun cancel(id: String?, result: MethodChannel.Result) {
        val run = active
        if (run == null || run.id != id) { result.success(null); return }
        run.waiters.add(result)
        cancel(run)
    }
    private fun cancel(run: Run) {
        run.cancelled = true
        try {
            run.remote?.send(Message.obtain(null, XiaohongshuVisitorService.CANCEL).apply {
                data = Bundle().apply { putString("owner", run.owner) }
            })
        } catch (_: Exception) { complete(run, "cleanup", null) }
    }
    fun dispose() { active?.let(::cancel) }
    fun start(call: MethodCall, result: MethodChannel.Result) {
        if (active != null || poisoned) { result.error("busy", "Visitor browser busy", null); return }
        if (Build.VERSION.SDK_INT < 28) {
            result.error("unsupported", "Independent visitor storage needs Android 9", null); return
        }
        val activity = activityProvider()
        val token = activity?.window?.decorView?.applicationWindowToken
        if (activity == null || activity.isFinishing || activity.isDestroyed || token == null) {
            result.error("unavailable", "Visitor needs the application window", null); return
        }
        val id = call.argument<String>("id") ?: return result.error("invalid", "Invalid visitor job", null)
        val timeoutMs = call.argument<Int>("timeoutMillis") ?: 29000
        if (timeoutMs !in 5000..60000) { result.error("invalid", "Invalid visitor deadline", null); return }
        val run = Run(id, activity, result)
        active = run
        val replies = Messenger(Handler(Looper.getMainLooper()) { message ->
            if (active === run && message.what == XiaohongshuVisitorService.RESULT &&
                message.data.getString("owner") == run.owner) {
                run.stage = message.data.getString("stage") ?: run.stage
                run.networkCode = message.data.getInt("network_code")
                complete(run, message.data.getString("code"), message.data.getString("body"))
            }
            true
        })
        val request = Bundle().apply {
            putString("owner", run.owner)
            putString("url", call.argument<String>("url"))
            putString("capture", call.argument<String>("capture"))
            putString("script", call.argument<String>("script"))
            putInt("timeoutMillis", timeoutMs)
            putString("proxy", call.argument<String>("proxyRule"))
            putBoolean("lateInjection", call.argument<Boolean>("forceLateInjection") == true)
            putBinder("window", token)
        }
        val connection = object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName, binder: IBinder) {
                if (active !== run) return
                if (run.cancelled) { complete(run, "cancelled", null); return }
                try {
                    run.remote = Messenger(binder)
                    run.stage = "load_requested"
                    run.remote!!.send(Message.obtain(null, XiaohongshuVisitorService.START).apply {
                        data = request; replyTo = replies
                    })
                } catch (_: Exception) { complete(run, "cleanup", null) }
            }
            override fun onServiceDisconnected(name: ComponentName) { complete(run, "cleanup", null) }
            override fun onNullBinding(name: ComponentName) { complete(run, "unsupported", null) }
            override fun onBindingDied(name: ComponentName) { complete(run, "cleanup", null) }
        }
        run.connection = connection
        run.timeout = Runnable { complete(run, "cleanup", null) }.also { main.postDelayed(it, (timeoutMs + 6000).toLong()) }
        try {
            run.bound = activity.bindService(Intent(activity, XiaohongshuVisitorService::class.java), connection, Context.BIND_AUTO_CREATE)
            if (!run.bound) complete(run, "unavailable", null)
        } catch (_: Exception) { complete(run, "unavailable", null) }
    }
    private fun complete(run: Run, code: String?, body: String?) {
        if (active !== run) return
        active = null
        run.timeout?.let(main::removeCallbacks)
        if (run.bound) {
            try { run.connection?.let(run.activity::unbindService) } catch (_: Exception) { }
            run.bound = false
        }
        if (code == "cleanup") poisoned = true
        if (code == null && body != null) run.result.success(body)
        else run.result.error(code ?: "invalid", "Visitor process failed", mapOf("stage" to run.stage, "backend" to "process", "network_code" to run.networkCode))
        run.waiters.forEach { it.success(null) }
        run.waiters.clear()
    }
}
