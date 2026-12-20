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
import android.view.TextureView
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ImageButton
import android.widget.LinearLayout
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
    private val placement: (Int,String,Double)->Unit,
) {
    private val manager=owner.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private val density get()=owner.resources.displayMetrics.density
    private fun px(value: Int)=(density*value).roundToInt()
    private val root=FrameLayout(owner)
    val video=TextureView(owner)
    private val comments=OverlayComments(owner)
    private var placed=false
    private var docked=false
    val tucked: Boolean get()=docked
    private var left=false
    private var playback=true
    private var release: (() -> Unit)?=null
    private var ratioKey=1778
    private val ratio get()=ratioKey/1000f
    private var preset=1f
    private var scale=1f
    private var available=Pair(1,1)
    private var unit=1f
    private var minWidth=1
    private var maxWidth=1
    private var videoRatio=0.0
    private val grip=ImageButton(owner)
    private val touches=mutableListOf<OverlayMotion>()
    private var snapping: android.animation.ValueAnimator?=null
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
        if (placed && playback && !docked && !accessibility.isTouchExplorationEnabled) {
            bar.visibility=View.INVISIBLE
            grip.visibility=View.INVISIBLE
            exclusions()
        }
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
            grip.visibility=if (params.height>=bar.layoutParams.height+px(36)) View.VISIBLE else View.GONE
            exclusions()
            if (playback) root.postDelayed(hide,4000)
        }
    }

    fun refreshLabels() {
        if (!placed) return
        params.title=SystemLabels["PureLive 小窗"]
        root.contentDescription=params.title
        for ((button,text) in actions) button.contentDescription=SystemLabels[text]
        play.contentDescription=SystemLabels[if (playback) "暂停" else "继续播放"]
        move()
    }

    fun trimComments() = comments.trim()

    fun selectFont(key: String,done: ()->Unit) {
        if (!placed) done() else comments.selectFont(key,done)
    }

    fun comments(data: Map<*,*>): List<Long>? {
        if (!placed) return null
        if (!docked) comments.receive(data)
        return if (docked) emptyList() else comments.needed(data)
    }

    fun state(playing: Boolean) {
        // A playback clock report is not a user interaction. In particular,
        // it must not keep controls over a replay or cancel a pinch.
        if (playback==playing) return
        playback=playing
        comments.visiblePlayback(playing && !docked)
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

    fun show(shape: Int,factor: Double,base: Double,anchor: String,
             attach: (TextureView)->(() -> Unit)?): Boolean {
        if (Build.VERSION.SDK_INT<26 || !Settings.canDrawOverlays(owner) || owner.isFinishing ||
            owner.isDestroyed || placed) return false
        return try {
            root.contentDescription=SystemLabels["PureLive 小窗"]
            root.background=GradientDrawable().apply {
                cornerRadius=px(12).toFloat()
                setColor(Color.BLACK)
            }
            root.clipToOutline=true
            root.isMotionEventSplittingEnabled=false
            root.addView(video,FrameLayout.LayoutParams(-1,-1))
            root.addView(comments,FrameLayout.LayoutParams(-1,-1))
            video.addOnLayoutChangeListener { _,_,_,_,_,_,_,_,_ -> fitVideo() }
            root.setOnClickListener { if (docked) fold(false) else reveal() }
            wire(root)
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
            // Keep both pairs intact while switching to two rows in a
            // portrait window. The grip must stay clear of the controls.
            for (pair in listOf(listOf(expand,play),listOf(shrink,dismissButton))) {
                val group=LinearLayout(owner)
                for (button in pair) group.addView(button,LinearLayout.LayoutParams(0,-1,1f))
                bar.addView(group,LinearLayout.LayoutParams(0,-1,1f))
            }
            root.addView(bar,FrameLayout.LayoutParams(-1,px(40),Gravity.BOTTOM))
            // The corner facing the middle of the display grows the
            // window. A tap offers stepped sizing for one-finger access.
            action(grip,R.drawable.astra_window_resize,"小窗大小") { stepSize() }
            grip.background=GradientDrawable().apply {
                this.shape=GradientDrawable.OVAL
                setColor(0x9911151e.toInt())
            }
            grip.setPadding(px(7),px(7),px(7),px(7))
            root.addView(grip,FrameLayout.LayoutParams(px(36),px(36),Gravity.TOP or Gravity.LEFT))
            wire(grip)
            action(tab,android.R.drawable.ic_media_play,"展开小窗") { fold(false) }
            tab.visibility=View.GONE
            wire(tab)
            root.addView(tab,FrameLayout.LayoutParams(-1,-1))
            layout(shape,factor,base)
            restoreAnchor(anchor)
            manager.addView(root,params)
            placed=true
            exclusions()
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

    // The overlay can be kept alive through a portrait/landscape change
    // while the Flutter texture is detached. Letterbox the real source even
    // when the user chose a fixed landscape PiP shape.
    fun videoAspect(value: Double) {
        if (!value.isFinite() || value<=0 || videoRatio==value) return
        videoRatio=value
        fitVideo()
    }

    private fun fitVideo() {
        val w=video.width
        val h=video.height
        if (w<1 || h<1 || docked || videoRatio<=0) return
        val multiple=videoRatio*h/w
        val transform=android.graphics.Matrix()
        transform.setScale(min(1.0,multiple).toFloat(),min(1.0,1.0/multiple).toFloat(),w/2f,h/2f)
        video.setTransform(transform)
    }

    fun layout(shape: Int,factor: Double,base: Double) {
        val next=shape.coerceIn(430,2320)
        // Reports can still carry the old placement while an Android
        // gesture is finishing. Only a shape change may resize a live view.
        if (placed && next==ratioKey) return
        val reload=!placed || (next<1000)!=(ratioKey<1000)
        ratioKey=next
        if (reload) {
            preset=if (base==.8 || base==1.25) base.toFloat() else 1f
            scale=if (factor.isFinite()) (factor/preset).toFloat().coerceIn(.25f,4f) else 1f
        }
        configurationChanged()
    }

    private fun area(): Pair<Int,Int> {
        if (Build.VERSION.SDK_INT>=30) {
            val screen=manager.currentWindowMetrics
            val bounds=screen.bounds
            val bars=screen.windowInsets.getInsetsIgnoringVisibility(
                android.view.WindowInsets.Type.systemBars() or android.view.WindowInsets.Type.displayCutout())
            return Pair(max(1,bounds.width()-bars.left-bars.right),max(1,bounds.height()-bars.top-bars.bottom))
        }
        val metrics=owner.resources.displayMetrics
        return Pair(max(1,metrics.widthPixels),max(1,metrics.heightPixels))
    }

    fun configurationChanged() {
        interruptGesture()
        val (oldWidth,oldHeight)=available
        val fraction=params.y.toDouble()/oldHeight
        val onLeft=if (docked) left else params.x+params.width/2<oldWidth/2
        available=area()
        val (w,h)=available
        val nominal=(min(w,h)*.56f).coerceIn(px(220).toFloat(),px(360).toFloat())*preset
        unit=if (ratio>=1) nominal else max(px(120).toFloat(),nominal*1.2f*ratio)
        maxWidth=max(1,min(w-px(16),((h-px(16))*ratio).toInt()))
        minWidth=min(maxWidth,if (ratio>=1) max(px(160),(px(80)*ratio).roundToInt()) else px(120))
        measure()
        params.x=edgeX(onLeft)
        params.y=if (placed) (fraction*h).roundToInt() else h-params.height-px(64)
        move()
        chrome()
    }

    private fun restoreAnchor(anchor: String) {
        if (anchor.isEmpty() || anchor.length>=80) return
        val parts=anchor.split(',')
        if (parts.size!=2) return
        val y=parts[1].toDoubleOrNull()?.takeIf { it.isFinite() && it in 0.0..1.0 } ?: return
        val (w,h)=available
        val side=parts[0]
        if (side=="left" || side=="right") {
            docked=true
            left=side=="left"
            measure()
            params.x=edgeX(left)
        } else {
            val x=side.toDoubleOrNull()?.takeIf { it.isFinite() && it in 0.0..1.0 } ?: return
            params.x=(w*x).roundToInt()
        }
        params.y=(h*y).roundToInt()
        move()
        chrome()
    }

    private fun measure() {
        val (w,h)=available
        if (docked) {
            params.width=min(w,px(56))
            params.height=min(h,px(60))
        } else {
            params.width=(unit*scale).roundToInt().coerceIn(minWidth,maxWidth)
            params.height=(params.width/ratio).roundToInt().coerceIn(1,h)
            val stacked=params.width<px(160) && params.height>=px(120)
            val orientation=if (stacked) LinearLayout.VERTICAL else LinearLayout.HORIZONTAL
            val barHeight=px(if (stacked) 80 else 40)
            val barParams=bar.layoutParams as FrameLayout.LayoutParams
            if (bar.orientation!=orientation || barParams.height!=barHeight) {
                bar.orientation=orientation
                barParams.height=barHeight
                bar.layoutParams=barParams
                for (index in 0 until bar.childCount) {
                    bar.getChildAt(index).layoutParams=if (stacked)
                        LinearLayout.LayoutParams(-1,0,1f) else LinearLayout.LayoutParams(0,-1,1f)
                }
            }
        }
    }

    private fun edgeX(onLeft: Boolean): Int {
        val free=max(0,available.first-params.width)
        val margin=if (docked) 0 else min(free/2,px(16))
        return if (onLeft) margin else free-margin
    }

    private fun move() {
        val (w,h)=available
        params.x=params.x.coerceIn(0,max(0,w-params.width))
        params.y=params.y.coerceIn(0,max(0,h-params.height))
        if (placed) {
            try { manager.updateViewLayout(root,params) }
            catch (_: RuntimeException) { dismissed() }
        }
    }

    private fun chrome() {
        tab.visibility=if (docked) View.VISIBLE else View.GONE
        tab.rotation=if (!left) 180f else 0f
        video.alpha=if (docked) 0f else 1f
        comments.visiblePlayback(!docked && playback)
        if (docked) {
            bar.visibility=View.GONE
            grip.visibility=View.GONE
        } else {
            val start=params.x+params.width/2<available.first/2
            val specs=grip.layoutParams as FrameLayout.LayoutParams
            specs.gravity=Gravity.TOP or (if (start) Gravity.RIGHT else Gravity.LEFT)
            grip.layoutParams=specs
            grip.scaleX=if (start) 1f else -1f
            fitVideo()
            reveal()
        }
        exclusions()
    }

    private fun exclusions() {
        if (Build.VERSION.SDK_INT<29 || !placed) return
        // Only the visible handle/grip owns the back-gesture strip.
        val handle=if (docked) tab else grip
        for (item in listOf(tab,grip)) {
            item.systemGestureExclusionRects=if (item===handle && item.visibility==View.VISIBLE) {
                listOf(android.graphics.Rect(0,0,min(params.width,px(if (docked) 56 else 36)),
                    min(params.height,px(if (docked) 60 else 36))))
            } else emptyList()
        }
    }

    private fun remember(target: Int=params.x) {
        if (!placed) return
        val (w,h)=available
        val x=if (!docked) (target.toDouble()/w).toString() else if (left) "left" else "right"
        placement(ratioKey,x+","+(params.y.toDouble()/h),scale.toDouble())
    }

    private fun fold(value: Boolean,side: Boolean=params.x+params.width/2<available.first/2) {
        interruptGesture()
        left=side
        docked=value
        measure()
        params.x=edgeX(left)
        move()
        chrome()
        remember()
    }

    private fun settle() {
        val destination=edgeX(params.x+params.width/2<available.first/2)
        remember(destination)
        chrome()
        if (!placed || params.x==destination || !android.animation.ValueAnimator.areAnimatorsEnabled()) {
            params.x=destination
            move()
            return
        }
        snapping=android.animation.ValueAnimator.ofInt(params.x,destination).apply {
            duration=180
            interpolator=android.view.animation.DecelerateInterpolator()
            addUpdateListener { animation ->
                if (placed) {
                    params.x=animation.animatedValue as Int
                    move()
                }
            }
            start()
        }
    }

    private fun interruptGesture() {
        snapping?.cancel()
        snapping=null
        for (touch in touches) touch.disposeGesture()
        root.removeCallbacks(hide)
    }

    private fun stepSize() {
        interruptGesture()
        val start=params.x+params.width/2<available.first/2
        val right=params.x+params.width
        val bigger=max(unit*scale,params.width.toFloat())*1.25f
        val next=if (params.width>=maxWidth-1 || scale>=3.99f) minWidth.toFloat() else bigger
        scale=(next.coerceIn(minWidth.toFloat(),maxWidth.toFloat())/unit).coerceIn(.25f,4f)
        measure()
        if (!start) params.x=right-params.width
        move()
        settle()
    }

    private fun wire(view: View) {
        var x=0
        var y=0
        var w=0
        var h=0
        var initial=1f
        var onLeft=false
        touches.add(OverlayMotion(view,view!==tab,start={
            snapping?.cancel()
            snapping=null
            root.removeCallbacks(hide)
            x=params.x
            y=params.y
            w=params.width
            h=params.height
            initial=scale
            onLeft=x+w/2<available.first/2
        },update={ dx,dy,pinch ->
            if (docked) {
                params.y=y+dy.roundToInt()
            } else if (pinch!=null || view===grip) {
                val across=if (onLeft) dx else -dx
                val down=dy*ratio
                val delta=if (kotlin.math.abs(across)>kotlin.math.abs(down)) across else down
                val width=if (pinch!=null) w*pinch else w+delta
                scale=(width.coerceIn(minWidth.toFloat(),maxWidth.toFloat())/unit).coerceIn(.25f,4f)
                measure()
                if (pinch!=null) {
                    params.x=x+(w-params.width)/2
                    params.y=y+(h-params.height)/2
                } else {
                    params.x=if (onLeft) x else x+w-params.width
                }
            } else {
                params.x=x+dx.roundToInt()
                params.y=y+dy.roundToInt()
            }
            move()
        },finish={ cancelled,velocity ->
            if (cancelled) {
                params.x=x
                params.y=y
                scale=initial
                measure()
                move()
                chrome()
            } else if (docked) {
                remember()
            } else {
                val projected=params.x+params.width/2+velocity*.18f
                if (view===root && kotlin.math.abs(velocity)>px(740) &&
                    (projected<0f || projected>available.first)) fold(true,projected<0f)
                else settle()
            }
        }))
    }

    fun close() {
        root.removeCallbacks(hide)
        interruptGesture()
        comments.visiblePlayback(false)
        val callback=release
        release=null
        runCatching { callback?.invoke() }
        if (placed) {
            placed=false
            runCatching { manager.removeViewImmediate(root) }
        }
    }
}
