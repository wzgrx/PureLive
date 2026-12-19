package com.mystyle.purelive.astra

import android.app.Activity
import android.content.Context
import android.media.AudioManager
import android.os.BatteryManager
import android.os.Build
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
    init { channel.setMethodCallHandler(::handle) }

    private fun handle(call: MethodCall, reply: MethodChannel.Result) {
        try {
            val value = (call.arguments as? Number)?.toDouble()?.takeIf { it.isFinite() }?.coerceIn(0.0,1.0)
            when (call.method) {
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
        channel.setMethodCallHandler(null)
        runCatching { displayRate.apply(false,null) }
        restore()
    }
}
