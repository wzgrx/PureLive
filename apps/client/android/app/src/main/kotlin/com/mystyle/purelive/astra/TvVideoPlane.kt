package com.mystyle.purelive.astra

import android.content.Context
import android.graphics.Color
import android.view.Gravity
import android.view.SurfaceView
import android.view.View
import android.widget.FrameLayout
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import kotlin.math.roundToInt

/**
 * A platform view bound to one Media3 output, using Android hybrid composition.
 * There is no process-wide active surface. A late disposal only releases the
 * binding owned by that specific view.
 */
internal class TvVideoFactory(private val bind: (Long, TvVideoPlane) -> (() -> Unit)?) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val plane = TvVideoPlane(context)
        val id = ((args as? Map<*, *>)?.get("output") as? Number)?.toLong()
        val release = id?.let { bind(it, plane) }
        return object : PlatformView {
            override fun getView(): View = plane
            override fun dispose() { release?.invoke() }
        }
    }
}

internal class TvVideoPlane(context: Context) : FrameLayout(context) {
    val surface = SurfaceView(context)
    private var aspect = 0.0
    private var fit = "contain"

    init {
        clipChildren = true
        isFocusable = false
        descendantFocusability = FOCUS_BLOCK_DESCENDANTS
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
        setBackgroundColor(Color.BLACK)
        surface.isFocusable = false
        surface.isClickable = false
        addView(surface, LayoutParams(-1, -1, Gravity.CENTER))
    }

    fun display(ratio: Double, mode: String) {
        if (aspect == ratio && fit == mode) return
        aspect = ratio
        fit = mode
        resize(width, height)
    }

    override fun onSizeChanged(w: Int, h: Int, oldW: Int, oldH: Int) {
        super.onSizeChanged(w,h,oldW,oldH)
        resize(w,h)
    }

    private fun resize(w: Int, h: Int) {
        if (w < 1 || h < 1 || aspect <= 0.0) return
        val widthLimited = (w.toDouble() / h < aspect) != (fit == "cover")
        val destW = if (fit == "fill" || widthLimited) w else (h * aspect).roundToInt()
        val destH = if (fit == "fill" || !widthLimited) h else (w / aspect).roundToInt()
        val bounds = surface.layoutParams as LayoutParams
        if (bounds.width != destW || bounds.height != destH) {
            bounds.width = destW.coerceIn(1,16384)
            bounds.height = destH.coerceIn(1,16384)
            surface.layoutParams = bounds
        }
    }
}
