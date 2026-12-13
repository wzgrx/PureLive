package com.mystyle.purelive.astra

import android.app.Activity
import android.os.Build
import android.view.Surface
import android.view.View
import android.view.ViewGroup
import io.flutter.embedding.android.FlutterSurfaceView
import kotlin.math.abs
import kotlin.math.round

/** Window-local hints. Never switch resolutions or force a physical mode id. */
internal class DisplayRate(private val host: Activity) {
    private var previous: Float? = null
    private var requested: Float? = null

    @Suppress("DEPRECATION")
    fun apply(high: Boolean, fps: Double?) {
        if (host.isDestroyed) return
        val display = if (Build.VERSION.SDK_INT >= 30) host.display else host.windowManager.defaultDisplay
        if (display == null) return
        val current = display.mode
        val supported = display.supportedModes.asSequence().filter {
            it.physicalWidth == current.physicalWidth && it.physicalHeight == current.physicalHeight
        }.map { it.refreshRate }.filter { it.isFinite() && it > 0 }.distinct().sorted().toList()
        val movie = fps?.takeIf { it.isFinite() && it in 1.0..240.0 }?.let {
            val n = round(it)
            if (abs(it-n)/it <= 0.005) n else it
        }
        val target = when {
            supported.isEmpty() -> 0f
            movie != null -> {
                val matches = supported.filter { hz ->
                    val multiple = round(hz/movie)
                    multiple >= 1 && abs(hz-multiple*movie)/hz <= 0.005
                }
                if (matches.isEmpty()) supported.last()
                else if (high) matches.last()
                else matches.lastOrNull { it <= 60.5f } ?: matches.first()
            }
            high -> supported.last()
            else -> 0f
        }
        val window=host.window
        val attributes=window.attributes
        if (target>0f) {
            if (previous==null) previous=attributes.preferredRefreshRate
            requested=target
            if (abs(attributes.preferredRefreshRate-target) > 0.01f) {
                attributes.preferredRefreshRate=target
                window.attributes=attributes
            }
        } else {
            val prior=previous
            if (prior!=null && requested==attributes.preferredRefreshRate) {
                attributes.preferredRefreshRate=prior
                window.attributes=attributes
            }
            previous=null
            requested=null
        }
        if (Build.VERSION.SDK_INT>=31) {
            val surface=flutterSurface(window.decorView)?.holder?.surface ?: return
            if (surface.isValid) {
                val rule=if (movie!=null && target>0f) Surface.FRAME_RATE_COMPATIBILITY_FIXED_SOURCE
                    else Surface.FRAME_RATE_COMPATIBILITY_DEFAULT
                runCatching {
                    surface.setFrameRate(target,rule,Surface.CHANGE_FRAME_RATE_ONLY_IF_SEAMLESS)
                }
            }
        }
    }

    private fun flutterSurface(view: View): FlutterSurfaceView? {
        if (view is FlutterSurfaceView) return view
        if (view is ViewGroup) {
            for (i in 0 until view.childCount) flutterSurface(view.getChildAt(i))?.let { return it }
        }
        return null
    }
}
