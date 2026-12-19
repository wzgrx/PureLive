package com.mystyle.purelive.astra

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.provider.Settings
import android.view.Gravity
import android.view.MotionEvent
import android.view.TextureView
import android.view.View
import android.view.ViewConfiguration
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ImageButton
import android.widget.LinearLayout
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** The floating view holds no media addresses, player or persistent service.
 * The owning activity supplies one output and takes it back on resume. */
internal class VideoOverlay(
    private val owner: Activity,
    val output: Long,
    private val transport: (String)->Unit,
    private val dismissed: ()->Unit,
) {
    private val manager=owner.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private val density=owner.resources.displayMetrics.density
    private fun px(value: Int)=(density*value).roundToInt()
    private val root=FrameLayout(owner)
    val video=TextureView(owner)
    private var placed=false
    private var docked=false
    private var left=false
    private var playback=true
    private var release: (() -> Unit)?=null
    private var ratio=16f/9
    private var scale=1f
    private val bar=LinearLayout(owner)
    private val play=ImageButton(owner)
    private val tab=ImageButton(owner)
    private val actions=mutableMapOf<ImageButton,String>()
    private val params=WindowManager.LayoutParams().apply {
        width=px(220)
        height=px(124)
        type=WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        flags=WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
            WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL
        format=PixelFormat.TRANSLUCENT
        gravity=Gravity.TOP or Gravity.LEFT
        title=SystemLabels["PureLive 小窗"]
    }
    private val accessibility=owner.getSystemService(Context.ACCESSIBILITY_SERVICE)
        as android.view.accessibility.AccessibilityManager
    private val hide=Runnable {
        if (placed && playback && !docked && !accessibility.isTouchExplorationEnabled) bar.visibility=View.INVISIBLE
    }

    private fun action(view: ImageButton, icon: Int, text: String, run: ()->Unit) {
        view.setImageResource(icon)
        view.setColorFilter(Color.WHITE)
        view.setBackgroundColor(Color.TRANSPARENT)
        actions[view]=text
        view.contentDescription=SystemLabels[text]
        view.setPadding(px(5),px(5),px(5),px(5))
        view.setOnClickListener {
            if (placed) {
                run()
                if (placed) reveal()
            }
        }
    }
    private fun reveal() {
        root.removeCallbacks(hide)
        if (!docked) {
            bar.visibility=View.VISIBLE
            if (playback) root.postDelayed(hide,4000)
        }
    }

    fun refreshLabels() {
        if (!placed) return
        params.title=SystemLabels["PureLive 小窗"]
        root.contentDescription=params.title
        for ((button,text) in actions) button.contentDescription=SystemLabels[text]
        play.contentDescription=SystemLabels[if (playback) "暂停" else "继续播放"]
        manager.updateViewLayout(root,params)
    }

    fun state(playing: Boolean) {
        playback=playing
        play.setImageResource(if (playing) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play)
        play.contentDescription=SystemLabels[if (playing) "暂停" else "继续播放"]
        if (placed) reveal()
    }

    private fun restore() {
        try {
            owner.startActivity(Intent(owner,MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or Intent.FLAG_ACTIVITY_SINGLE_TOP))
        } catch (_: RuntimeException) {
            // Leave playback and the close control available.
        }
    }

    fun show(shape: Int,factor: Double,attach: (TextureView)->(() -> Unit)?): Boolean {
        if (Build.VERSION.SDK_INT<26 || !Settings.canDrawOverlays(owner) || owner.isFinishing ||
            owner.isDestroyed || placed) return false
        return try {
            root.contentDescription=SystemLabels["PureLive 小窗"]
            root.background=GradientDrawable().apply {
                cornerRadius=px(12).toFloat()
                setColor(Color.BLACK)
            }
            root.clipToOutline=true
            root.addView(video,FrameLayout.LayoutParams(-1,-1))
            root.setOnClickListener { if (docked) fold(false) else reveal() }
            drag(root)
            bar.orientation=LinearLayout.HORIZONTAL
            bar.setBackgroundColor(0xC4151922.toInt())
            val expand=ImageButton(owner)
            val shrink=ImageButton(owner)
            val dismissButton=ImageButton(owner)
            action(expand,android.R.drawable.ic_menu_view,"恢复直播间",::restore)
            action(play,android.R.drawable.ic_media_pause,"暂停") {
                transport(if (playback) "pause" else "play")
            }
            action(shrink,android.R.drawable.ic_menu_revert,"收至边缘") { fold(true) }
            action(dismissButton,android.R.drawable.ic_menu_close_clear_cancel,"关闭小窗",dismissed)
            for (button in listOf(expand,play,shrink,dismissButton)) {
                bar.addView(button,LinearLayout.LayoutParams(0,-1,1f))
            }
            root.addView(bar,FrameLayout.LayoutParams(-1,px(40),Gravity.BOTTOM))
            action(tab,android.R.drawable.ic_media_play,"展开小窗") { fold(false) }
            tab.visibility=View.GONE
            drag(tab)
            root.addView(tab,FrameLayout.LayoutParams(-1,-1))
            layout(shape,factor)
            manager.addView(root,params)
            placed=true
            val restoreOutput=attach(video)
            if (restoreOutput==null) {
                close()
                false
            } else {
                release=restoreOutput
                reveal()
                true
            }
        } catch (_: RuntimeException) {
            close()
            false
        }
    }

    fun layout(shape: Int,factor: Double) {
        ratio=shape.coerceIn(430,2320)/1000f
        scale=if (factor.isFinite()) factor.toFloat().coerceIn(.25f,4f) else 1f
        val (width,height)=area()
        if (docked) {
            params.width=px(44)
            params.height=px(60)
            params.x=if (left) 0 else width-params.width
        } else {
            val maxWidth=min(width-px(12),((height-px(12))*ratio).roundToInt()).coerceAtLeast(1)
            val preferred=(if (ratio<1) px(264)*ratio else px(220).toFloat())*scale
            params.width=max(preferred.roundToInt(),px(168)).coerceAtMost(maxWidth)
            params.height=(params.width/ratio).roundToInt().coerceAtLeast(1)
            if (!placed) {
                params.x=width-params.width-px(12)
                params.y=height-params.height-px(64)
            }
        }
        move()
    }
    private fun area(): Pair<Int,Int> {
        if (Build.VERSION.SDK_INT>=30) {
            val bounds=manager.currentWindowMetrics.bounds
            val bars=manager.currentWindowMetrics.windowInsets.getInsetsIgnoringVisibility(
                android.view.WindowInsets.Type.systemBars() or android.view.WindowInsets.Type.displayCutout())
            return Pair(bounds.width()-bars.left-bars.right,bounds.height()-bars.top-bars.bottom)
        }
        val metrics=owner.resources.displayMetrics
        return Pair(metrics.widthPixels,metrics.heightPixels)
    }

    private fun move() {
        val (w,h)=area()
        params.x=params.x.coerceIn(0,max(0,w-params.width))
        params.y=params.y.coerceIn(0,max(0,h-params.height))
        if (placed) {
            try { manager.updateViewLayout(root,params) }
            catch (_: RuntimeException) { dismissed() }
        }
    }
    private fun fold(value: Boolean) {
        if (value) left=params.x+params.width/2<area().first/2
        docked=value
        bar.visibility=if (value) View.GONE else View.VISIBLE
        tab.visibility=if (value) View.VISIBLE else View.GONE
        tab.rotation=if (!left) 180f else 0f
        video.alpha=if (value) 0f else 1f
        layout((ratio*1000).roundToInt(),scale.toDouble())
        if (!value && placed) reveal()
    }

    private fun drag(target: View) {
        var x=0
        var y=0
        var dx=0f
        var dy=0f
        var moved=false
        val slop=ViewConfiguration.get(owner).scaledTouchSlop
        target.setOnTouchListener { view,event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    x=params.x
                    y=params.y
                    dx=event.rawX
                    dy=event.rawY
                    moved=false
                    root.removeCallbacks(hide)
                }
                MotionEvent.ACTION_MOVE -> {
                    val mx=event.rawX-dx
                    val my=event.rawY-dy
                    if (abs(mx)+abs(my)>slop) moved=true
                    if (moved) {
                        if (!docked) params.x=x+mx.roundToInt()
                        params.y=y+my.roundToInt()
                        move()
                    }
                }
                MotionEvent.ACTION_UP -> if (!moved) view.performClick() else reveal()
                MotionEvent.ACTION_CANCEL -> reveal()
            }
            true
        }
    }

    fun close() {
        root.removeCallbacks(hide)
        val callback=release
        release=null
        runCatching { callback?.invoke() }
        if (placed) {
            placed=false
            runCatching { manager.removeViewImmediate(root) }
        }
    }
}
