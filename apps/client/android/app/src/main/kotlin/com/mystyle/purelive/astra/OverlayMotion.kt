package com.mystyle.purelive.astra

import android.view.MotionEvent
import android.view.VelocityTracker
import android.view.View
import android.view.ViewConfiguration
import kotlin.math.hypot

/** Screen coordinates stay stable while WindowManager moves the receiving
 * view. A new finger count starts a fresh measurement, never a new tap. */
internal class OverlayMotion(
    view: View,
    private val canScale: Boolean,
    private val start: () -> Unit,
    private val update: (Float, Float, Float?) -> Unit,
    private val finish: (Boolean, Float) -> Unit,
) : View.OnTouchListener {
    private val configuration=ViewConfiguration.get(view.context)
    private val slop=configuration.scaledTouchSlop.toFloat()
    private var active=false
    private var moved=false
    private var multi=false
    private var originX=0f
    private var originY=0f
    private var initialSpan=0f
    private var velocity: VelocityTracker?=null

    init { view.setOnTouchListener(this) }

    fun disposeGesture() {
        active=false
        velocity?.recycle()
        velocity=null
    }

    private fun track(event: MotionEvent) {
        val tracker=velocity ?: return
        val screen=MotionEvent.obtain(event)
        try {
            screen.offsetLocation(event.rawX-event.x,event.rawY-event.y)
            tracker.addMovement(screen)
        } finally { screen.recycle() }
    }

    private fun span(event: MotionEvent) = hypot(
        event.getX(1)-event.getX(0),event.getY(1)-event.getY(0))

    override fun onTouch(v: View,event: MotionEvent): Boolean {
        if (event.actionMasked!=MotionEvent.ACTION_DOWN && !active) return true
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                disposeGesture()
                active=true
                moved=false
                multi=false
                originX=event.rawX
                originY=event.rawY
                velocity=VelocityTracker.obtain()
                track(event)
                start()
            }
            MotionEvent.ACTION_POINTER_DOWN -> {
                if (!canScale || event.pointerCount!=2) {
                    disposeGesture()
                    finish(true,0f)
                    return true
                }
                multi=true
                moved=true
                initialSpan=span(event).coerceAtLeast(slop)
                velocity?.recycle()
                velocity=null
                start()
            }
            MotionEvent.ACTION_POINTER_UP -> {
                // Continue dragging from the surviving finger. API 26–28
                // only have rawX/rawY for pointer zero.
                val other=if (event.actionIndex==0) 1 else 0
                originX=event.rawX+event.getX(other)-event.x
                originY=event.rawY+event.getY(other)-event.y
                start()
            }
            MotionEvent.ACTION_MOVE -> {
                if (event.pointerCount==2) {
                    val factor=span(event)/initialSpan
                    if (factor.isFinite() && factor>0f) update(0f,0f,factor)
                } else {
                    track(event)
                    val dx=event.rawX-originX
                    val dy=event.rawY-originY
                    if (hypot(dx,dy)>slop) moved=true
                    if (moved) update(dx,dy,null)
                }
            }
            MotionEvent.ACTION_UP -> {
                track(event)
                val speed=velocity?.run {
                    computeCurrentVelocity(1000,configuration.scaledMaximumFlingVelocity.toFloat())
                    xVelocity
                } ?: 0f
                disposeGesture()
                if (!moved) v.performClick()
                else finish(false,if (multi) 0f else speed)
            }
            MotionEvent.ACTION_CANCEL -> {
                disposeGesture()
                finish(true,0f)
            }
        }
        return true
    }
}
