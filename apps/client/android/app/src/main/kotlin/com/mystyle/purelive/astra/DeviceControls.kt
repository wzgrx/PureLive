package com.mystyle.purelive.astra

import android.app.Activity
import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.media.AudioManager
import android.os.BatteryManager
import android.os.Build
import android.os.PowerManager
import io.flutter.plugin.common.EventChannel
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.math.roundToInt

internal class DeviceControls(private val host: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger,"astra/controls")
    private val sound = host.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private var previous: Float? = null
    private val displayRate = DisplayRate(host)
    private var closed=false
    private val thermal = ThermalEvents(host)
    private val thermalChannel = EventChannel(messenger, "astra/thermal")
    init {
        channel.setMethodCallHandler(::handle)
        thermalChannel.setStreamHandler(thermal)
    }

    // Called only for a prior session that had opted into local diagnostics.
    // Android retains more details than we need. Do not read traces, messages,
    // process summaries, device identifiers or other packages' exit records.
    private fun previousExit(since: Long, reply: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT<30 || since<=0L) {
            reply.success(null)
            return
        }
        val app=host.applicationContext
        Thread({
            val event=runCatching {
                val service=app.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                val last=service.getHistoricalProcessExitReasons(app.packageName,0,8)
                    .firstOrNull { it.processName==app.applicationInfo.processName }
                    ?: return@runCatching null
                if (last.timestamp<since) return@runCatching null
                val code=when (last.reason) {
                    ApplicationExitInfo.REASON_ANR -> "anr"
                    ApplicationExitInfo.REASON_CRASH -> "crash"
                    ApplicationExitInfo.REASON_CRASH_NATIVE -> "nativeCrash"
                    ApplicationExitInfo.REASON_LOW_MEMORY -> "lowMemory"
                    else -> return@runCatching null
                }
                mapOf("at" to last.timestamp,"kind" to code)
            }.getOrNull()
            host.runOnUiThread { if (!closed) reply.success(event) }
        },"astra-exit-info").start()
    }

    private fun handle(call: MethodCall, reply: MethodChannel.Result) {
        try {
            val value = (call.arguments as? Number)?.toDouble()?.takeIf { it.isFinite() }?.coerceIn(0.0,1.0)
            when (call.method) {
                "previousExit" -> previousExit((call.arguments as? Number)?.toLong() ?: 0L,reply)
                "availableModelBytes" -> {
                    val path = call.arguments as? String
                    val directory = path?.let { java.io.File(it) }
                    reply.success(directory?.takeIf { it.isDirectory }?.usableSpace)
                }
                "physicalMemoryBytes", "playbackMemoryMiB" -> {
                    // Match the low-RAM tier used by PlaybackLoadControl.
                    // Some TV builds do not expose /proc/meminfo to apps.
                    val service=host.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                    val info=ActivityManager.MemoryInfo()
                    service.getMemoryInfo(info)
                    if (call.method == "physicalMemoryBytes") {
                        reply.success(info.totalMem.takeIf { it > 0L })
                        return
                    }
                    val total=(info.totalMem/1048576L).toInt()
                    reply.success(if (service.isLowRamDevice) total.takeIf { it in 1..2048 } ?: 2048
                        else total.takeIf { it>0 })
                }
                "displayRate" -> {
                    displayRate.apply(call.argument<Boolean>("high")==true,call.argument<Double>("fps"))
                    reply.success(null)
                }
                "volume" -> {
                    val maximum = sound.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                    if (value!=null && !sound.isVolumeFixed)
                        sound.setStreamVolume(AudioManager.STREAM_MUSIC,(value*maximum).roundToInt(),0)
                    reply.success(sound.getStreamVolume(AudioManager.STREAM_MUSIC).toDouble()/maximum)
                }
                "brightness" -> {
                    val current = host.window.attributes
                    if (value!=null) {
                        if (previous==null) previous=current.screenBrightness
                        current.screenBrightness=value.toFloat().coerceAtLeast(.02f)
                        host.window.attributes=current
                    }
                    val light=current.screenBrightness
                    reply.success(if (light>=0f) light.toDouble() else
                        (Settings.System.getInt(host.contentResolver,Settings.System.SCREEN_BRIGHTNESS,128)/255.0)
                            .coerceIn(.02,1.0))
                }
                "reset" -> { restore();reply.success(null) }
                "legacyBars" -> reply.success(Build.VERSION.SDK_INT < Build.VERSION_CODES.Q)
                "rotates" -> reply.success(Settings.System.getInt(host.contentResolver,
                    Settings.System.ACCELEROMETER_ROTATION,0)!=0)
                "landscape" -> {
                    if (!host.isInMultiWindowMode)
                        host.requestedOrientation=android.content.pm.ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
                    reply.success(null)
                }
                "battery" -> {
                    val stat=host.getSystemService(Context.BATTERY_SERVICE) as BatteryManager
                    reply.success(stat.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY).takeIf { it in 0..100 })
                }
                else -> reply.notImplemented()
            }
        } catch (_: RuntimeException) { reply.error("device","Device setting unavailable",null) }
    }

    fun restore() {
        val initial=previous ?: return
        previous=null
        val current=host.window.attributes
        current.screenBrightness=initial
        host.window.attributes=current
    }
    fun close() {
        closed=true
        thermal.stop()
        thermalChannel.setStreamHandler(null)
        channel.setMethodCallHandler(null)
        runCatching { displayRate.apply(false,null) }
        restore()
    }
}

/// Registered only for an active AI workload. Older Android releases expose no
/// equivalent OS severity, so never report a fabricated cool reading there.
private class ThermalEvents(private val host: Activity) : EventChannel.StreamHandler {
    private var disposeListener: (() -> Unit)? = null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        stop()
        if (Build.VERSION.SDK_INT < 29) {
            events.endOfStream()
            return
        }
        try {
            start(events)
        } catch (_: RuntimeException) {
            stop()
            events.endOfStream()
        }
    }

    @android.annotation.TargetApi(29)
    private fun start(events: EventChannel.EventSink) {
        val power = host.getSystemService(Context.POWER_SERVICE) as PowerManager
        var active = true
        var last: String? = null
        fun publish(level: Int) {
            if (!active) return
            val severity = when (level) {
                PowerManager.THERMAL_STATUS_NONE -> "nominal"
                PowerManager.THERMAL_STATUS_LIGHT, PowerManager.THERMAL_STATUS_MODERATE -> "fair"
                PowerManager.THERMAL_STATUS_SEVERE -> "serious"
                PowerManager.THERMAL_STATUS_CRITICAL, PowerManager.THERMAL_STATUS_EMERGENCY,
                PowerManager.THERMAL_STATUS_SHUTDOWN -> "critical"
                else -> return
            }
            if (last != severity) {
                last = severity
                events.success(severity)
            }
        }
        // This overload delivers changes on the main thread. Ignore already
        // queued callbacks from an earlier subscription after cancellation.
        val listener = PowerManager.OnThermalStatusChangedListener { status ->
            if (active) publish(status)
        }
        disposeListener = {
            active = false
            runCatching { power.removeThermalStatusListener(listener) }
        }
        power.addThermalStatusListener(listener)
        publish(power.currentThermalStatus)
    }

    override fun onCancel(arguments: Any?) = stop()

    fun stop() {
        disposeListener?.invoke()
        disposeListener = null
    }
}
